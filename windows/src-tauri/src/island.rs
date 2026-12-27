// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! The island's window: a transparent, always-on-top layer over the top of a
//! display. The page draws the island inside it; everywhere else the window
//! lets the pointer through to whatever is underneath. The page reports the
//! island's shape every frame, and a pointer watcher turns mouse input on
//! only while the pointer is over that shape.
//!
//! With "All displays" every other display gets a small mirror window showing
//! the closed island (NotchMirrorView; spec 01-shell §6.1). The island's page
//! sends what to draw; a click on a mirror brings the island there, open.

use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::thread;
use std::time::{Duration, Instant};

use serde::{Deserialize, Serialize};
use tauri::{
    AppHandle, Emitter, Manager, PhysicalPosition, PhysicalSize, Runtime, WebviewUrl,
    WebviewWindow, WebviewWindowBuilder,
};

pub const LABEL: &str = "island";
const MIRROR_LABEL: &str = "island-mirror-";
/// A display change comes as a burst of messages (spec 01-shell §6.1).
const DISPLAY_SETTLE: Duration = Duration::from_millis(100);

/// How often the pointer watcher looks at the pointer. Fast enough that
/// hovering the closed island feels immediate.
const POINTER_POLL: Duration = Duration::from_millis(16);

/// How close to the island the pointer brushes the lights that hang from it,
/// in CSS pixels.
const BRUSHES_WITHIN: f64 = 26.0;

/// Room kept around what the page draws, in CSS pixels, where the window is
/// cut down to a rectangle (Windows): the shadows drawn outside a shape.
#[cfg_attr(not(windows), allow(dead_code))]
const FIT_MARGIN: f64 = 40.0;

/// How much more or less room than `FIT_MARGIN` a window already there may
/// keep, in CSS pixels. The closed island swells by 3% under the pointer and
/// its counts widen it a little; a window that followed that would move the
/// island in it every time (`platform::move_edges`).
#[cfg_attr(not(windows), allow(dead_code))]
const FIT_SLACK: f64 = 28.0;

/// A rectangle in the island page's CSS pixels, from the window's top-left,
/// with its top and bottom corners rounded by their own radii.
#[derive(Clone, Copy, Debug, Default, Deserialize, Serialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct HitRect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
    #[serde(default)]
    pub top_radius: f64,
    #[serde(default)]
    pub bottom_radius: f64,
}

impl HitRect {
    /// Within `reach` of the rectangle, or on it.
    fn near(&self, px: f64, py: f64, reach: f64) -> bool {
        px >= self.x - reach
            && py >= self.y - reach
            && px <= self.x + self.width + reach
            && py <= self.y + self.height + reach
    }

    pub fn contains(&self, px: f64, py: f64) -> bool {
        if px < self.x || py < self.y || px > self.x + self.width || py > self.y + self.height {
            return false;
        }
        let limit = (self.width / 2.0).min(self.height / 2.0);
        let top = self.top_radius.min(limit).max(0.0);
        let bottom = self.bottom_radius.min(limit).max(0.0);
        let (r, cy) = if py < self.y + top {
            (top, self.y + top)
        } else if py > self.y + self.height - bottom {
            (bottom, self.y + self.height - bottom)
        } else {
            return true;
        };
        // Only the corner squares can miss.
        let cx = if px < self.x + r {
            self.x + r
        } else if px > self.x + self.width - r {
            self.x + self.width - r
        } else {
            return true;
        };
        (px - cx).powi(2) + (py - cy).powi(2) <= r * r
    }
}

/// What a mirror draws: the closed island's markup, the page's styles, and
/// its shape in CSS pixels from the frame's left and the window's top.
#[derive(Clone, Debug, Default, Deserialize, Serialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct MirrorFrame {
    pub html: String,
    pub styles: Vec<String>,
    pub css: String,
    pub width: f64,
    #[serde(default)]
    pub height: f64,
    #[serde(default)]
    pub edge_gap: f64,
    #[serde(default)]
    pub position: Option<MirrorPosition>,
    pub hit: HitRect,
    #[serde(default)]
    pub taskbar: bool,
    #[serde(default)]
    pub taskbar_side: Option<String>,
    #[serde(default)]
    pub taskbar_align: Option<String>,
    #[serde(default)]
    pub taskbar_offset: Option<f64>,
}

#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq)]
pub struct MirrorPosition {
    pub x: f64,
    pub y: f64,
}

/// A display in physical pixels.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Display {
    x: i32,
    y: i32,
    width: u32,
    height: u32,
    scale: f64,
    work_x: i32,
    work_y: i32,
    work_width: u32,
    work_height: u32,
}

impl From<&tauri::Monitor> for Display {
    fn from(monitor: &tauri::Monitor) -> Self {
        let work = monitor.work_area();
        Display {
            x: monitor.position().x,
            y: monitor.position().y,
            width: monitor.size().width,
            height: monitor.size().height,
            scale: monitor.scale_factor(),
            work_x: work.position.x,
            work_y: work.position.y,
            work_width: work.size.width,
            work_height: work.size.height,
        }
    }
}

impl Display {
    fn at(&self) -> (i32, i32) {
        (self.x, self.y)
    }

    /// Whether a screen point in physical pixels is on the frame centred at this display's top.
    fn over(&self, frame: &MirrorFrame, px: f64, py: f64) -> bool {
        let x = (px - self.x as f64) / self.scale;
        let y = (py - self.y as f64) / self.scale;
        let (left, top) = self.frame_origin(frame);
        frame.hit.contains(x - left, y - top)
    }

    fn frame_origin(&self, frame: &MirrorFrame) -> (f64, f64) {
        let mut work_left = (self.work_x - self.x) as f64 / self.scale;
        let mut work_top = (self.work_y - self.y) as f64 / self.scale;
        let mut work_right = work_left + self.work_width as f64 / self.scale;
        let mut work_bottom = work_top + self.work_height as f64 / self.scale;
        let position = frame.position.unwrap_or(MirrorPosition { x: 0.5, y: 0.0 });
        let x = if position.x.is_finite() {
            position.x.clamp(0.0, 1.0)
        } else {
            0.5
        };
        let y = if position.y.is_finite() {
            position.y.clamp(0.0, 1.0)
        } else {
            0.0
        };
        let gap = if frame.edge_gap.is_finite() {
            frame.edge_gap.max(0.0)
        } else {
            0.0
        };
        if x == 0.0 {
            work_left += gap.min(work_right - work_left);
        } else if x == 1.0 {
            work_right -= gap.min(work_right - work_left);
        } else if y == 0.0 {
            work_top += gap.min(work_bottom - work_top);
        } else if y == 1.0 {
            work_bottom -= gap.min(work_bottom - work_top);
        }
        let left = (work_left + x * (work_right - work_left - frame.width).max(0.0))
            .clamp(work_left, (work_right - frame.width).max(work_left));
        let top = (work_top + y * (work_bottom - work_top - frame.height).max(0.0))
            .clamp(work_top, (work_bottom - frame.height).max(work_top));
        (left, top)
    }
}

#[derive(Clone, Debug)]
struct Mirror {
    label: String,
    display: Display,
    shown: bool,
    fresh: bool,
    taskbar_hit: Option<HitRect>,
}

/// The displays that get a mirror: with "All displays", all but the island's.
fn mirrored(
    choice: DisplayChoice,
    displays: &[Display],
    island: Option<(i32, i32)>,
) -> Vec<Display> {
    if choice != DisplayChoice::All {
        return Vec::new();
    }
    displays
        .iter()
        .filter(|d| Some(d.at()) != island)
        .copied()
        .collect()
}

/// The part of a canvas `width` × `height` physical pixels, at `scale`, that
/// a window cut to a rectangle keeps: around every shape with `margin` CSS
/// pixels of room, all of it while `whole`, and one pixel when nothing is
/// drawn. Physical pixels from the canvas's top-left, as (x, y, width, height).
///
/// A transparent window still counts where nothing is drawn: Snipping Tool's
/// window mode, for one, takes a display-sized canvas for the window under
/// the pointer anywhere on the display (#529).
#[cfg_attr(not(windows), allow(dead_code))]
fn fitted(
    width: u32,
    height: u32,
    scale: f64,
    shapes: &[HitRect],
    margin: f64,
    whole: bool,
) -> (i32, i32, i32, i32) {
    let (width, height) = (width as i32, height as i32);
    if whole {
        return (0, 0, width, height);
    }
    let mut bounds: Option<(f64, f64, f64, f64)> = None;
    for s in shapes {
        if !(s.width > 0.0 && s.height > 0.0 && s.x.is_finite() && s.y.is_finite()) {
            continue;
        }
        let (l, t, r, b) = (s.x, s.y, s.x + s.width, s.y + s.height);
        bounds = Some(match bounds {
            None => (l, t, r, b),
            Some((bl, bt, br, bb)) => (bl.min(l), bt.min(t), br.max(r), bb.max(b)),
        });
    }
    let Some((l, t, r, b)) = bounds else {
        return (0, 0, 1.min(width), 1.min(height));
    };
    let scale = if scale.is_finite() && scale > 0.0 {
        scale
    } else {
        1.0
    };
    let px = |v: f64| v * scale;
    let left = (px(l - margin).floor() as i32).clamp(0, width);
    let top = (px(t - margin).floor() as i32).clamp(0, height);
    let right = (px(r + margin).ceil() as i32).clamp(0, width);
    let bottom = (px(b + margin).ceil() as i32).clamp(0, height);
    if right <= left || bottom <= top {
        return (0, 0, 1.min(width), 1.min(height));
    }
    (left, top, right - left, bottom - top)
}

/// A window's rectangle on screen, in physical pixels.
#[derive(Clone, Copy, Debug, PartialEq)]
#[cfg_attr(not(windows), allow(dead_code))]
struct Bounds {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
}

#[cfg_attr(not(windows), allow(dead_code))]
impl Bounds {
    fn holds(&self, other: &Bounds) -> bool {
        self.left <= other.left
            && self.top <= other.top
            && self.right >= other.right
            && self.bottom >= other.bottom
    }

    /// Whether a window that is at `self` can stay there: it holds `least`
    /// and nothing past `most`.
    fn suits(&self, least: &Bounds, most: &Bounds) -> bool {
        self.holds(least) && most.holds(self)
    }

    /// Where a window that is at `self` goes at once on its way to `wanted`:
    /// it only gets larger, and gives room back later, when the island rests
    /// (`platform::fit`). A window that is not on `canvas` has nothing to keep.
    fn grown(&self, wanted: Bounds, canvas: Bounds) -> Bounds {
        if !canvas.holds(self) {
            return wanted;
        }
        Bounds {
            left: self.left.min(wanted.left),
            top: self.top.min(wanted.top),
            right: self.right.max(wanted.right),
            bottom: self.bottom.max(wanted.bottom),
        }
    }
}

/// Waits for a burst of display messages to end before acting once on it.
#[derive(Default)]
struct DisplaySettle {
    seen: u32,
    since: Option<Instant>,
}

impl DisplaySettle {
    fn poll(&mut self, count: u32, now: Instant) -> bool {
        if count != self.seen {
            self.seen = count;
            self.since = Some(now);
            return false;
        }
        if self
            .since
            .is_some_and(|since| now.duration_since(since) >= DISPLAY_SETTLE)
        {
            self.since = None;
            return true;
        }
        false
    }
}

#[derive(Default)]
pub struct IslandState {
    taskbar_mode: AtomicBool,
    taskbar_all: AtomicBool,
    rects: Mutex<Vec<HitRect>>,
    /// What is on screen now (Linux), see `linux/island.rs`.
    #[cfg(target_os = "linux")]
    drawn: Mutex<Option<Vec<platform::Drawn>>>,
    /// What is on screen now (Windows): the window is cut down to it and `rects`.
    #[cfg(windows)]
    drawn: Mutex<Vec<HitRect>>,
    /// The display the page lays itself out on, as large as that display.
    /// On Windows the window is only the part of it with something drawn
    /// (`fitted`), and the page stays put inside it.
    canvas: Mutex<Option<Display>>,
    /// While the page holds the pointer (a drag, a slider, an open menu) the
    /// window keeps mouse input even outside the shape.
    capture: Mutex<bool>,
    /// Settings › Behavior › Show on, and the display the window is on now.
    display: Mutex<DisplayChoice>,
    placed_on: Mutex<Option<(i32, i32)>>,
    /// Counts the window's moves, so the pointer watcher asks where it is again.
    moves: AtomicU32,
    /// The page hears of a pointer that only passes close by.
    brushed: AtomicBool,
    /// Changed only by the pointer watcher, and never held across a window call.
    mirrors: Mutex<Vec<Mirror>>,
    mirror_frame: Mutex<Option<MirrorFrame>>,
    /// Whether the page should send frames: some display has a mirror.
    mirroring: AtomicBool,
    /// Left out of captures now: what `captures` comes to.
    hidden_from_captures: AtomicBool,
    captures: Mutex<CaptureHold>,
    next_mirror: AtomicU32,
    /// The window that had the keyboard before the island took it.
    #[cfg(any(windows, target_os = "linux"))]
    previous_foreground: Mutex<isize>,
    /// The closed island's height in CSS pixels while maximized windows keep
    /// below it (Settings › Behavior), see `linux/room.rs`.
    #[cfg(target_os = "linux")]
    room: Mutex<Option<f64>>,
}

impl IslandState {
    pub fn set_taskbar_mode(&self, enabled: bool) {
        self.taskbar_mode.store(enabled, Ordering::Relaxed);
    }

    pub fn taskbar_mode(&self) -> bool {
        self.taskbar_mode.load(Ordering::Relaxed)
    }

    pub fn set_taskbar_all(&self, enabled: bool) {
        self.taskbar_all.store(enabled, Ordering::Relaxed);
    }
    /// Whether a point in the window's CSS pixels is on the island's shape.
    #[cfg_attr(not(windows), allow(dead_code))]
    pub fn contains(&self, x: f64, y: f64) -> bool {
        self.rects
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .iter()
            .any(|r| r.contains(x, y))
    }

    /// Whether a point on screen, in physical pixels, is on the island's shape.
    #[cfg(windows)]
    pub fn contains_on_screen(&self, x: i32, y: i32) -> bool {
        let Some(canvas) = *self.canvas.lock().unwrap() else {
            return false;
        };
        self.contains(
            f64::from(x - canvas.x) / canvas.scale,
            f64::from(y - canvas.y) / canvas.scale,
        )
    }
}

#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Eq, Default)]
#[serde(rename_all = "camelCase")]
pub enum DisplayChoice {
    #[default]
    Primary,
    Cursor,
    /// Every display shows the closed island; the real one follows the pointer.
    All,
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct PointerEvent {
    inside: bool,
    x: f64,
    y: f64,
}

pub fn create<R: Runtime>(app: &AppHandle<R>) -> tauri::Result<WebviewWindow<R>> {
    let window = WebviewWindowBuilder::new(app, LABEL, WebviewUrl::App("island.html".into()));
    #[cfg(target_os = "linux")]
    let window = window.initialization_script(format!(
        "window.__openbarKeepsPixels = {};",
        crate::linux::keeps_old_pixels()
    ));
    let window = window
        .title("Openbar Island")
        .inner_size(1000.0, 760.0)
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .resizable(false)
        .maximizable(false)
        .minimizable(false)
        .always_on_top(true)
        .visible_on_all_workspaces(true)
        .skip_taskbar(true)
        .focused(false)
        .visible(false)
        // The Files shelf registers its own drop target, which also takes
        // text and links (files::drop_target; spec 05 §6.4).
        .disable_drag_drop_handler()
        .build()?;
    #[cfg(windows)]
    platform::keep_canvas(&window);
    place(&window, DisplayChoice::Primary)?;
    set_click_through(&window, true)?;
    platform::style(&window);
    platform::watch_displays(&window);
    window.show()?;
    watch_pointer(app.clone());
    Ok(window)
}

/// Spans the chosen display, from its top
/// edge: room for the largest page, the floating buttons beside and below
/// it, and the island's swing. Transparent and click-through outside the
/// island, so its size costs nothing the person can notice, and the page never
/// lays out again during a motion (spec 01-shell §6.2). On Windows the native
/// window is then cut down to what is drawn (`fitted`) once that rests; the
/// page keeps the canvas.
pub fn place<R: Runtime>(window: &WebviewWindow<R>, choice: DisplayChoice) -> tauri::Result<()> {
    #[cfg(target_os = "linux")]
    let choice = platform::usable(choice);
    if let Some(state) = window.try_state::<IslandState>() {
        *state.display.lock().unwrap() = choice;
    }
    let monitor = match choice {
        DisplayChoice::Primary => window.primary_monitor()?,
        DisplayChoice::Cursor | DisplayChoice::All => {
            let p = window.cursor_position()?;
            window.monitor_from_point(p.x, p.y)?
        }
    };
    let Some(monitor) = monitor.or(window.current_monitor()?) else {
        return Ok(());
    };
    move_to(window, &monitor)?;
    // The choice decides which displays keep a strip for the island.
    #[cfg(target_os = "linux")]
    if let Some(state) = window.try_state::<IslandState>() {
        platform::set_room(window, &state);
    }
    Ok(())
}

/// Sizes and moves the window onto `monitor`; never changes the choice.
fn move_to<R: Runtime>(window: &WebviewWindow<R>, monitor: &tauri::Monitor) -> tauri::Result<()> {
    // Physical sizes, position first: a logical size would be converted at
    // the scale of the display the window is leaving. Keep one stable
    // transparent canvas: opening a popup must not resize the native window
    // or trigger fullscreen transitions in the shell. On Windows the window
    // is then cut down to what is drawn, the page staying where it is.
    #[cfg(windows)]
    platform::unfit(window);
    window.set_position(PhysicalPosition::new(
        monitor.position().x,
        monitor.position().y,
    ))?;
    window.set_size(PhysicalSize::new(
        monitor.size().width,
        monitor.size().height,
    ))?;
    if let Some(state) = window.try_state::<IslandState>() {
        state.moves.fetch_add(1, Ordering::Relaxed);
        *state.placed_on.lock().unwrap() = Some((monitor.position().x, monitor.position().y));
        *state.canvas.lock().unwrap() = Some(Display::from(monitor));
        #[cfg(windows)]
        refit(window, &state);
    }
    #[cfg(target_os = "linux")]
    platform::moved_to(window, monitor);
    Ok(())
}

/// Cuts the island's window down to what the page draws (Windows).
#[cfg(windows)]
fn refit<R: Runtime>(window: &WebviewWindow<R>, state: &IslandState) {
    let Some(canvas) = *state.canvas.lock().unwrap() else {
        return;
    };
    let mut shapes = state.rects.lock().unwrap().clone();
    shapes.extend(state.drawn.lock().unwrap().iter().copied());
    // Held, the page may draw anywhere (a drag, a slider, an open menu).
    let whole = *state.capture.lock().unwrap();
    platform::fit(window, &canvas, &shapes, whole);
}

/// Follow pointer: the island moves to the display the pointer is on, but
/// never while the person is using it.
fn follow_pointer<R: Runtime>(window: &WebviewWindow<R>, state: &IslandState) {
    let following = || {
        matches!(
            *state.display.lock().unwrap(),
            DisplayChoice::Cursor | DisplayChoice::All
        )
    };
    if !following() {
        return;
    }
    // Only a closed island moves: an open one (taller than any strip or
    // notice) stays put until it closes.
    if state.rects.lock().unwrap().iter().any(|r| r.height > 80.0) {
        return;
    }
    let Ok(p) = window.cursor_position() else {
        return;
    };
    let Ok(Some(monitor)) = window.monitor_from_point(p.x, p.y) else {
        return;
    };
    let at = (monitor.position().x, monitor.position().y);
    // The choice may have changed while those calls waited on the event loop.
    if *state.placed_on.lock().unwrap() != Some(at) && following() {
        let _ = move_to(window, &monitor);
    }
}

/// Places the window again after a display change, on the same choice.
fn resync<R: Runtime>(window: &WebviewWindow<R>, state: &IslandState) {
    let choice = *state.display.lock().unwrap();
    let _ = place(window, choice);
    let _ = window.emit_to(LABEL, "island://display-changed", ());
}

/// Brings the mirror windows in line with the displays: one per display but
/// the island's, kept hidden rather than closed while the island is there.
fn sync_mirrors<R: Runtime>(app: &AppHandle<R>, window: &WebviewWindow<R>, state: &IslandState) {
    let choice = if state.taskbar_mode() {
        if state.taskbar_all.load(Ordering::Relaxed) {
            DisplayChoice::All
        } else {
            DisplayChoice::Primary
        }
    } else {
        *state.display.lock().unwrap()
    };
    let displays: Vec<Display> = if choice == DisplayChoice::All {
        window
            .available_monitors()
            .unwrap_or_default()
            .iter()
            .map(Display::from)
            .collect()
    } else {
        Vec::new()
    };
    let before = state.mirrors.lock().unwrap().clone();
    if before.is_empty() && displays.len() < 2 {
        set_mirroring(app, state, false);
        return;
    }
    let island = *state.placed_on.lock().unwrap();
    let wanted = mirrored(choice, &displays, island);
    let has_frame = state.mirror_frame.lock().unwrap().is_some();
    let mut after = Vec::with_capacity(displays.len());
    // A display's mirror stays, hidden, while the island visits that display.
    for mirror in before {
        if displays.iter().any(|d| d.at() == mirror.display.at()) {
            after.push(mirror);
        } else if let Some(gone) = app.get_webview_window(&mirror.label) {
            let _ = gone.destroy();
        }
    }
    for display in &displays {
        let index = after.iter().position(|m| m.display.at() == display.at());
        let index = match index {
            Some(index) => index,
            None if wanted.contains(display) => match open_mirror(app, state, display) {
                Ok(mirror) => {
                    after.push(mirror);
                    after.len() - 1
                }
                Err(_) => continue,
            },
            None => continue,
        };
        let mirror = &mut after[index];
        let Some(handle) = app.get_webview_window(&mirror.label) else {
            continue;
        };
        if mirror.fresh || mirror.display != *display {
            let _ = position_mirror(&handle, display);
            mirror.display = *display;
            mirror.fresh = false;
        }
        let show = has_frame
            && wanted.iter().any(|d| d.at() == display.at())
            && !crate::fullscreen::hides_on(&handle);
        if show != mirror.shown {
            mirror.shown = show;
            let _ = if show { handle.show() } else { handle.hide() };
        }
    }
    let any = !after.is_empty();
    #[cfg(target_os = "linux")]
    platform::shape_mirrors(app, state, &after);
    #[cfg(windows)]
    fit_mirrors(app, state, &after);
    *state.mirrors.lock().unwrap() = after;
    set_mirroring(app, state, any);
}

fn set_mirroring<R: Runtime>(app: &AppHandle<R>, state: &IslandState, on: bool) {
    if state.mirroring.swap(on, Ordering::Relaxed) != on {
        let _ = app.emit_to(LABEL, "island://mirroring", on);
    }
}

fn position_mirror<R: Runtime>(window: &WebviewWindow<R>, display: &Display) -> tauri::Result<()> {
    #[cfg(windows)]
    platform::unfit(window);
    window.set_position(PhysicalPosition::new(display.x, display.y))?;
    window.set_size(PhysicalSize::new(display.width, display.height))
}

/// What a mirror draws, on its display's canvas: the closed island where
/// the frame puts it, or the taskbar widget the mirror page reports.
#[cfg(windows)]
fn mirror_shape(frame: &MirrorFrame, mirror: &Mirror) -> Option<HitRect> {
    if frame.taskbar {
        return mirror.taskbar_hit;
    }
    let (left, top) = mirror.display.frame_origin(frame);
    Some(HitRect {
        x: frame.hit.x + left,
        y: frame.hit.y + top,
        ..frame.hit
    })
}

/// Cuts each mirror's window down to what it draws, as the island's (Windows).
#[cfg(windows)]
fn fit_mirrors<R: Runtime>(app: &AppHandle<R>, state: &IslandState, mirrors: &[Mirror]) {
    let frame = state.mirror_frame.lock().unwrap().clone();
    for mirror in mirrors {
        let Some(window) = app.get_webview_window(&mirror.label) else {
            continue;
        };
        let shapes: Vec<HitRect> = frame
            .iter()
            .filter_map(|frame| mirror_shape(frame, mirror))
            .collect();
        platform::fit(&window, &mirror.display, &shapes, false);
    }
}

fn open_mirror<R: Runtime>(
    app: &AppHandle<R>,
    state: &IslandState,
    display: &Display,
) -> tauri::Result<Mirror> {
    let label = format!(
        "{MIRROR_LABEL}{}",
        state.next_mirror.fetch_add(1, Ordering::Relaxed)
    );
    let window = WebviewWindowBuilder::new(app, &label, WebviewUrl::App("mirror.html".into()))
        .title("Openbar Island")
        .inner_size(
            display.width as f64 / display.scale,
            display.height as f64 / display.scale,
        )
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .resizable(false)
        .maximizable(false)
        .minimizable(false)
        .always_on_top(true)
        .visible_on_all_workspaces(true)
        .skip_taskbar(true)
        .focused(false)
        .visible(false)
        .disable_drag_drop_handler()
        .build()?;
    set_click_through(&window, true)?;
    platform::style(&window);
    #[cfg(windows)]
    platform::keep_canvas(&window);
    platform::show_in_captures(&window, !state.hidden_from_captures.load(Ordering::Relaxed));
    Ok(Mirror {
        label,
        display: *display,
        shown: false,
        fresh: true,
        taskbar_hit: None,
    })
}

/// The mirror under the pointer, which takes its click.
fn mirror_under_pointer<R: Runtime>(
    window: &WebviewWindow<R>,
    state: &IslandState,
    look: Option<Look>,
) -> Option<String> {
    let frame = state.mirror_frame.lock().unwrap().clone()?;
    let mirrors = state.mirrors.lock().unwrap().clone();
    if !mirrors.iter().any(|m| m.shown) {
        return None;
    }
    let pointer = match look {
        Some(look) => PhysicalPosition::new(look.x, look.y),
        None => window.cursor_position().ok()?,
    };
    mirrors
        .iter()
        .find(|m| {
            m.shown
                && if frame.taskbar {
                    m.taskbar_hit.is_some_and(|hit| {
                        hit.contains(
                            (pointer.x - m.display.x as f64) / m.display.scale,
                            (pointer.y - m.display.y as f64) / m.display.scale,
                        )
                    })
                } else {
                    m.display.over(&frame, pointer.x, pointer.y)
                }
        })
        .map(|m| m.label.clone())
}

/// The taskbar mirror page reports only the safe visible widget rectangle.
#[tauri::command]
pub fn island_mirror_taskbar_hit<R: Runtime>(
    window: WebviewWindow<R>,
    state: tauri::State<'_, IslandState>,
    hit: Option<HitRect>,
) {
    if !window.label().starts_with(MIRROR_LABEL) {
        return;
    }
    if let Some(mirror) = state
        .mirrors
        .lock()
        .unwrap()
        .iter_mut()
        .find(|m| m.label == window.label())
    {
        mirror.taskbar_hit = hit;
    }
    #[cfg(target_os = "linux")]
    platform::shape_mirrors(
        window.app_handle(),
        &state,
        &state.mirrors.lock().unwrap().clone(),
    );
    #[cfg(windows)]
    fit_mirrors(
        window.app_handle(),
        &state,
        &state.mirrors.lock().unwrap().clone(),
    );
}

/// Watches the pointer: lets the island window take mouse input only while
/// the pointer is over the island, tells the page when the pointer crosses
/// the island's edge, and when a button goes down anywhere else.
fn watch_pointer<R: Runtime>(app: AppHandle<R>) {
    thread::spawn(move || {
        let mut taking_input = false;
        let mut was_inside = false;
        let mut brushing: Option<(f64, f64)> = None;
        let mut buttons_down = false;
        let mut ticks: u32 = 0;
        let mut settle = DisplaySettle::default();
        let mut taking_mirror: Option<String> = None;
        let mut placement = Placement::default();
        // The last move the watcher saw, and the tick it saw it on.
        let mut seen_moves = 0;
        let mut moved_at: u32 = 0;
        loop {
            ticks = ticks.wrapping_add(1);
            thread::sleep(POINTER_POLL);
            let Some(window) = app.get_webview_window(LABEL) else {
                break;
            };
            let state = app.state::<IslandState>();
            let display_changed = settle.poll(platform::display_changes(), Instant::now());
            if display_changed {
                resync(&window, &state);
            }
            let moves = state.moves.load(Ordering::Relaxed);
            if moves != seen_moves {
                seen_moves = moves;
                moved_at = ticks;
            }
            if ask_placement_again(cfg!(target_os = "linux"), display_changed, ticks, moved_at) {
                placement = Placement::default();
            }
            let look = platform::look();
            let Some((x, y)) = pointer_in_window(&window, look, &mut placement) else {
                continue;
            };
            // A screen selection covers the display: the island stays out of it.
            let selecting = app.get_webview_window(crate::capture::LABEL).is_some();
            let inside = !selecting && state.rects.lock().unwrap().iter().any(|r| r.contains(x, y));
            let wants_input = inside || *state.capture.lock().unwrap();
            if wants_input != taking_input {
                taking_input = wants_input;
                let _ = set_click_through(&window, !wants_input);
            }
            if inside != was_inside {
                was_inside = inside;
                let _ = window.emit_to(LABEL, "island://pointer", PointerEvent { inside, x, y });
            }
            let brushes = state.brushed.load(Ordering::Relaxed)
                && !inside
                && !selecting
                && state
                    .rects
                    .lock()
                    .unwrap()
                    .iter()
                    .any(|r| r.near(x, y, BRUSHES_WITHIN));
            let brush = brushes.then_some((x, y));
            if brush != brushing {
                brushing = brush;
                let _ = window.emit_to(LABEL, "island://brushed", brush);
            }
            let down = look.map_or_else(platform::mouse_buttons_down, |look| look.down);
            if down && !buttons_down && !wants_input {
                let _ = window.emit_to(LABEL, "island://outside-click", ());
            }
            buttons_down = down;
            // About four times a second, only while the island is left alone.
            if ticks.is_multiple_of(16) && !wants_input && !down {
                follow_pointer(&window, &state);
            }
            if display_changed || ticks.is_multiple_of(16) {
                sync_mirrors(&app, &window, &state);
            }
            let over_mirror = if selecting {
                None
            } else {
                mirror_under_pointer(&window, &state, look)
            };
            if over_mirror != taking_mirror {
                for (label, ignore) in [(&taking_mirror, true), (&over_mirror, false)] {
                    if let Some(mirror) = label.as_ref().and_then(|l| app.get_webview_window(l)) {
                        let _ = set_click_through(&mirror, ignore);
                    }
                }
                taking_mirror = over_mirror;
            }
        }
    });
}

/// Mouse input passes through the window, or not. Linux does it in `linux/island.rs`.
#[cfg(not(target_os = "linux"))]
fn set_click_through<R: Runtime>(window: &WebviewWindow<R>, ignore: bool) -> tauri::Result<()> {
    window.set_ignore_cursor_events(ignore)
}
#[cfg(target_os = "linux")]
use platform::set_click_through;

/// The pointer on the screen in physical pixels and whether a mouse button is
/// down, read by the watcher's own thread (X11).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Look {
    pub x: f64,
    pub y: f64,
    pub down: bool,
}

/// The window's top-left in physical pixels and its scale, as last asked.
/// Tauri answers both on the thread that draws the island, so on Linux they
/// are asked a few times a second rather than on every look at the pointer.
#[derive(Clone, Copy, Debug, Default)]
struct Placement {
    known: Option<((f64, f64), f64)>,
}

/// Whether the watcher asks for the window's place again on this tick: on
/// every one outside Linux, as before; on Linux every 16th (the window
/// manager may move it), after a display change, and on each of the 16 after
/// the island moves, as the window reports its new place only once it is
/// there.
fn ask_placement_again(linux: bool, display_changed: bool, ticks: u32, moved_at: u32) -> bool {
    !linux || display_changed || ticks.is_multiple_of(16) || ticks.wrapping_sub(moved_at) < 16
}

impl Placement {
    fn get<R: Runtime>(&mut self, window: &WebviewWindow<R>) -> Option<((f64, f64), f64)> {
        if self.known.is_none() {
            let origin = window.inner_position().ok()?;
            let scale = window.scale_factor().ok()?;
            self.known = Some(((f64::from(origin.x), f64::from(origin.y)), scale));
        }
        self.known
    }
}

/// The pointer in the window's CSS pixels.
fn pointer_in_window<R: Runtime>(
    window: &WebviewWindow<R>,
    look: Option<Look>,
    placement: &mut Placement,
) -> Option<(f64, f64)> {
    #[cfg(target_os = "linux")]
    if let Some(own) = platform::own_pointer(window) {
        return own;
    }
    let pointer = match look {
        Some(look) => PhysicalPosition::new(look.x, look.y),
        None => window.cursor_position().ok()?,
    };
    // The page is laid out on the canvas, which the window may only be part of.
    #[cfg(windows)]
    if let Some(canvas) = window
        .try_state::<IslandState>()
        .and_then(|state| *state.canvas.lock().unwrap())
    {
        return Some((
            (pointer.x - canvas.x as f64) / canvas.scale,
            (pointer.y - canvas.y as f64) / canvas.scale,
        ));
    }
    let ((left, top), scale) = placement.get(window)?;
    Some(((pointer.x - left) / scale, (pointer.y - top) / scale))
}

#[cfg(not(any(windows, target_os = "linux")))]
#[tauri::command]
pub fn island_set_hit_rects(state: tauri::State<'_, IslandState>, rects: Vec<HitRect>) {
    *state.rects.lock().unwrap() = rects;
}

/// Where the pointer is answered, and what is drawn: the window keeps both.
#[cfg(windows)]
#[tauri::command]
pub fn island_set_hit_rects<R: Runtime>(
    window: WebviewWindow<R>,
    state: tauri::State<'_, IslandState>,
    rects: Vec<HitRect>,
    drawn: Option<Vec<HitRect>>,
) {
    *state.rects.lock().unwrap() = rects;
    *state.drawn.lock().unwrap() = drawn.unwrap_or_default();
    if window.label() == LABEL {
        refit(&window, &state);
    }
}

#[cfg(target_os = "linux")]
#[tauri::command]
pub fn island_set_hit_rects<R: Runtime>(
    app: AppHandle<R>,
    state: tauri::State<'_, IslandState>,
    rects: Vec<HitRect>,
    drawn: Option<Vec<platform::Drawn>>,
) {
    platform::set_hit_rects(&app, &state, rects, drawn)
}

#[cfg(not(any(windows, target_os = "linux")))]
#[tauri::command]
pub fn island_set_capture(state: tauri::State<'_, IslandState>, capture: bool) {
    *state.capture.lock().unwrap() = capture;
}

#[cfg(windows)]
#[tauri::command]
pub fn island_set_capture<R: Runtime>(
    app: AppHandle<R>,
    state: tauri::State<'_, IslandState>,
    capture: bool,
) {
    *state.capture.lock().unwrap() = capture;
    if let Some(window) = app.get_webview_window(LABEL) {
        refit(&window, &state);
    }
}

#[cfg(target_os = "linux")]
#[tauri::command]
pub fn island_set_capture<R: Runtime>(
    app: AppHandle<R>,
    state: tauri::State<'_, IslandState>,
    capture: bool,
) {
    platform::set_capture(&app, &state, capture)
}

/// Whether the page hears of a pointer that passes close by the island, for
/// its holiday lights.
#[tauri::command]
pub fn island_set_brushed(state: tauri::State<'_, IslandState>, brushed: bool) {
    state.brushed.store(brushed, Ordering::Relaxed);
}

/// Settings › Behavior › Keep windows below the island: the closed island's
/// height in CSS pixels, or None to give the strip back. Linux only so far.
#[tauri::command]
pub fn island_set_room<R: Runtime>(
    app: AppHandle<R>,
    state: tauri::State<'_, IslandState>,
    height: Option<f64>,
) {
    #[cfg(target_os = "linux")]
    {
        let changed = std::mem::replace(&mut *state.room.lock().unwrap(), height) != height;
        if let (true, Some(window)) = (changed, app.get_webview_window(LABEL)) {
            platform::set_room(&window, &state);
        }
    }
    #[cfg(not(target_os = "linux"))]
    let _ = (app, state, height);
}

/// What the mirrors draw; None draws nothing (the island is off or hidden).
#[tauri::command]
pub fn island_mirror_update<R: Runtime>(
    app: AppHandle<R>,
    state: tauri::State<'_, IslandState>,
    frame: Option<MirrorFrame>,
) {
    *state.mirror_frame.lock().unwrap() = frame.clone();
    let labels: Vec<String> = state
        .mirrors
        .lock()
        .unwrap()
        .iter()
        .map(|m| m.label.clone())
        .collect();
    for label in labels {
        let _ = app.emit_to(&label, "island://mirror-frame", &frame);
    }
    #[cfg(target_os = "linux")]
    platform::shape_mirrors(&app, &state, &state.mirrors.lock().unwrap().clone());
    #[cfg(windows)]
    fit_mirrors(&app, &state, &state.mirrors.lock().unwrap().clone());
}

/// A mirror page that just loaded asks for the current frame.
#[tauri::command]
pub fn island_mirror_frame(state: tauri::State<'_, IslandState>) -> Option<MirrorFrame> {
    state.mirror_frame.lock().unwrap().clone()
}

#[tauri::command]
pub fn island_mirroring(state: tauri::State<'_, IslandState>) -> bool {
    state.mirroring.load(Ordering::Relaxed)
}

/// A click on a mirror: the island moves to that display and answers as if
/// it had been clicked there.
#[tauri::command]
pub async fn island_mirror_open<R: Runtime>(
    app: AppHandle<R>,
    window: WebviewWindow<R>,
) -> Result<(), String> {
    let main = app.get_webview_window(LABEL).ok_or("no island window")?;
    let monitor = window
        .current_monitor()
        .map_err(|e| e.to_string())?
        .ok_or("no display")?;
    move_to(&main, &monitor).map_err(|e| e.to_string())?;
    main.emit_to(LABEL, "island://open-here", ())
        .map_err(|e| e.to_string())
}

/// While open the island may take the keyboard (Esc, shortcuts, the reply
/// field); closed, it never does, and the app that had it gets it back.
#[tauri::command]
pub fn island_set_focusable<R: Runtime>(
    app: AppHandle<R>,
    state: tauri::State<'_, IslandState>,
    focusable: bool,
    take: bool,
) -> Result<(), String> {
    let window = app.get_webview_window(LABEL).ok_or("no island window")?;
    platform::set_focusable(&window, &state, focusable, take);
    Ok(())
}

/// The window that had the keyboard before the island took it (0 for none),
/// where the clipboard pastes an entry.
#[cfg(any(windows, target_os = "linux"))]
pub fn previous_foreground<R: Runtime>(app: &AppHandle<R>) -> isize {
    app.try_state::<IslandState>()
        .map_or(0, |state| *state.previous_foreground.lock().unwrap())
}

/// Who keeps the island out of captures: Settings › Behavior › Show in
/// screenshots with Watch reading the display (`hidden`), and the pictures
/// the phone's /screen takes meanwhile (`holds`). Out while either says so.
#[derive(Debug, Default)]
struct CaptureHold {
    hidden: bool,
    holds: u32,
}

impl CaptureHold {
    fn out(&self) -> bool {
        self.hidden || self.holds > 0
    }
    #[cfg_attr(not(any(windows, target_os = "linux")), allow(dead_code))]
    fn hold(&mut self, hold: bool) {
        self.holds = if hold {
            self.holds + 1
        } else {
            self.holds.saturating_sub(1)
        };
    }
}

/// Settings › Behavior › Show in screenshots, and Watch while it reads the display.
pub fn show_in_captures<R: Runtime>(app: &AppHandle<R>, show: bool) {
    change_captures(app, |hold| hold.hidden = !show);
}

/// Keeps the island out of captures while the phone's /screen takes its
/// picture; let go, the island is as Settings and Watch want it then, even
/// when they changed it meanwhile.
#[cfg(any(windows, target_os = "linux"))]
pub fn hold_out_of_captures<R: Runtime>(app: &AppHandle<R>, hold: bool) {
    change_captures(app, |captures| captures.hold(hold));
}

fn change_captures<R: Runtime>(app: &AppHandle<R>, change: impl FnOnce(&mut CaptureHold)) {
    let Some(state) = app.try_state::<IslandState>() else {
        // Before the island's state there is only the window to set.
        let mut hold = CaptureHold::default();
        change(&mut hold);
        if let Some(window) = app.get_webview_window(LABEL) {
            platform::show_in_captures(&window, !hold.out());
        }
        return;
    };
    change(&mut state.captures.lock().unwrap());
    // The windows are set with the lock let go: on Windows a window call off
    // the main thread waits for it, and the main thread may be waiting for
    // the lock (Watch's commands). A change that came meanwhile is set after,
    // so the windows end as the last change wants.
    let mut out = captures_out(&state);
    loop {
        if let Some(window) = app.get_webview_window(LABEL) {
            platform::show_in_captures(&window, !out);
        }
        let mirrors = state.mirrors.lock().unwrap().clone();
        for mirror in mirrors {
            if let Some(window) = app.get_webview_window(&mirror.label) {
                platform::show_in_captures(&window, !out);
            }
        }
        let now = captures_out(&state);
        if now == out {
            break;
        }
        out = now;
    }
}

/// Whether the island is out of captures now, as the lock says; kept for
/// the mirrors made next.
fn captures_out(state: &IslandState) -> bool {
    let captures = state.captures.lock().unwrap();
    let out = captures.out();
    state.hidden_from_captures.store(out, Ordering::Relaxed);
    out
}

#[cfg(windows)]
mod platform {
    use super::{Bounds, Display, FIT_MARGIN, FIT_SLACK, HitRect, IslandState, fitted};
    use std::cell::RefCell;
    use std::collections::HashMap;
    use std::sync::Mutex;
    use std::sync::atomic::{AtomicU32, Ordering};
    use tauri::{Runtime, WebviewWindow};
    use webview2_com::Microsoft::Web::WebView2::Win32::ICoreWebView2Controller;
    use windows::Win32::Foundation::{HANDLE, HWND, LPARAM, LRESULT, RECT, WPARAM};
    use windows::Win32::Graphics::Dwm::DwmFlush;
    use windows::Win32::Graphics::Gdi::{HMONITOR, MONITOR_DEFAULTTONEAREST, MonitorFromRect};
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        GetAsyncKeyState, VK_LBUTTON, VK_MBUTTON, VK_RBUTTON,
    };
    use windows::Win32::UI::Shell::{DefSubclassProc, SetWindowSubclass};
    use windows::Win32::UI::WindowsAndMessaging::{
        GWL_EXSTYLE, GetClientRect, GetForegroundWindow, GetWindowLongPtrW, GetWindowRect,
        IsWindow, KillTimer, RemovePropW, SET_WINDOW_POS_FLAGS, SPI_SETWORKAREA, STYLESTRUCT,
        SWP_NOACTIVATE, SWP_NOCOPYBITS, SWP_NOMOVE, SWP_NOOWNERZORDER, SWP_NOREDRAW,
        SWP_NOSENDCHANGING, SWP_NOSIZE, SWP_NOZORDER, SetForegroundWindow, SetPropW, SetTimer,
        SetWindowDisplayAffinity, SetWindowLongPtrW, SetWindowPos, WDA_EXCLUDEFROMCAPTURE,
        WDA_NONE, WM_DISPLAYCHANGE, WM_DPICHANGED, WM_NCDESTROY, WM_SETTINGCHANGE, WM_SIZE,
        WM_STYLECHANGING, WM_TIMER, WM_WINDOWPOSCHANGED, WS_EX_APPWINDOW, WS_EX_NOACTIVATE,
        WS_EX_TOOLWINDOW,
    };
    use windows::core::{PCWSTR, w};

    static DISPLAY_CHANGES: AtomicU32 = AtomicU32::new(0);

    pub fn display_changes() -> u32 {
        DISPLAY_CHANGES.load(Ordering::Relaxed)
    }

    /// A monitor plugged in or out, a new resolution or scale, or a taskbar
    /// that moved: the island's own window hears them all.
    unsafe extern "system" fn notice_display_change(
        hwnd: HWND,
        message: u32,
        wparam: WPARAM,
        lparam: LPARAM,
        _id: usize,
        _data: usize,
    ) -> LRESULT {
        if message == WM_DISPLAYCHANGE
            || message == WM_DPICHANGED
            || (message == WM_SETTINGCHANGE && wparam.0 as u32 == SPI_SETWORKAREA.0)
        {
            DISPLAY_CHANGES.fetch_add(1, Ordering::Relaxed);
        }
        unsafe { DefSubclassProc(hwnd, message, wparam, lparam) }
    }

    pub fn watch_displays<R: Runtime>(window: &WebviewWindow<R>) {
        let Ok(hwnd) = window.hwnd() else { return };
        unsafe {
            let _ = SetWindowSubclass(hwnd, Some(notice_display_change), 4, 0);
        }
    }

    pub(super) fn overlay_style(style: u32) -> u32 {
        (style | WS_EX_TOOLWINDOW.0) & !WS_EX_APPWINDOW.0
    }

    /// The shell's opt-out from fullscreen detection, named in the remarks of
    /// `ITaskbarList2::MarkFullscreenWindow`.
    const NON_RUDE: PCWSTR = w!("NonRudeHWND");

    /// The island and its mirrors are topmost canvases as large as the
    /// display. Unmarked, the shell takes one for a fullscreen app and keeps an
    /// auto-hidden taskbar from coming up.
    fn mark_non_rude(hwnd: HWND) {
        unsafe {
            let _ = SetPropW(
                hwnd,
                NON_RUDE,
                Some(HANDLE(std::ptr::without_provenance_mut(1))),
            );
        }
    }

    /// Tao rebuilds extended styles when mouse hit testing changes. Preserve
    /// the tool-window flag *before* those styles reach Windows: otherwise an
    /// interactive, display-sized canvas looks opaque to browser occlusion
    /// tracking and video underneath can stop rendering.
    unsafe extern "system" fn preserve_overlay_style(
        hwnd: HWND,
        message: u32,
        wparam: WPARAM,
        lparam: LPARAM,
        _id: usize,
        _data: usize,
    ) -> LRESULT {
        if message == WM_STYLECHANGING && wparam.0 as i32 == GWL_EXSTYLE.0 {
            let styles = lparam.0 as *mut STYLESTRUCT;
            if !styles.is_null() {
                unsafe {
                    (*styles).styleNew = overlay_style((*styles).styleNew);
                }
            }
        }
        if message == WM_NCDESTROY {
            let _ = unsafe { RemovePropW(hwnd, NON_RUDE) };
        }
        unsafe { DefSubclassProc(hwnd, message, wparam, lparam) }
    }

    /// Left out of screenshots and recordings when the person asks.
    pub fn show_in_captures<R: Runtime>(window: &WebviewWindow<R>, show: bool) {
        let Ok(hwnd) = window.hwnd() else { return };
        unsafe {
            let _ = SetWindowDisplayAffinity(
                hwnd,
                if show {
                    WDA_NONE
                } else {
                    WDA_EXCLUDEFROMCAPTURE
                },
            );
        }
    }

    /// No taskbar button, no Alt+Tab entry, and clicking the closed island
    /// does not take focus from the app the person is working in.
    pub fn style<R: Runtime>(window: &WebviewWindow<R>) {
        if let Ok(hwnd) = window.hwnd() {
            style_handle(hwnd);
        }
    }

    pub(super) fn style_handle(hwnd: HWND) {
        mark_non_rude(hwnd);
        unsafe {
            let _ = SetWindowSubclass(hwnd, Some(preserve_overlay_style), 3, 0);
            let ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
            SetWindowLongPtrW(
                hwnd,
                GWL_EXSTYLE,
                overlay_style(ex as u32) as isize | WS_EX_NOACTIVATE.0 as isize,
            );
        }
    }

    pub fn set_focusable<R: Runtime>(
        window: &WebviewWindow<R>,
        state: &IslandState,
        focusable: bool,
        take: bool,
    ) {
        let Ok(hwnd) = window.hwnd() else { return };
        unsafe {
            let ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
            let ex = if focusable {
                ex & !(WS_EX_NOACTIVATE.0 as isize)
            } else {
                ex | WS_EX_NOACTIVATE.0 as isize
            };
            SetWindowLongPtrW(hwnd, GWL_EXSTYLE, ex);
            let foreground = GetForegroundWindow();
            if focusable && take {
                if foreground != hwnd {
                    *state.previous_foreground.lock().unwrap() = foreground.0 as isize;
                }
                let _ = SetForegroundWindow(hwnd);
                let _ = window.set_focus();
            } else if !focusable {
                let previous = HWND(std::mem::replace(
                    &mut *state.previous_foreground.lock().unwrap(),
                    0,
                ) as _);
                if foreground == hwnd && !previous.0.is_null() && IsWindow(Some(previous)).as_bool()
                {
                    let _ = SetForegroundWindow(previous);
                }
            }
        }
    }

    pub fn mouse_buttons_down() -> bool {
        unsafe {
            [VK_LBUTTON, VK_RBUTTON, VK_MBUTTON]
                .iter()
                .any(|k| (GetAsyncKeyState(k.0 as i32) as u16 & 0x8000) != 0)
        }
    }

    /// The watcher asks Tauri for the pointer here.
    pub fn look() -> Option<super::Look> {
        None
    }

    /// How long what is drawn stays the same before the window gives back the
    /// room it no longer needs, in milliseconds.
    const REST_MS: u32 = 300;
    const REST_TIMER: usize = 5;

    /// A window cut down to part of its canvas, both in screen pixels.
    #[derive(Clone, Copy, Debug, PartialEq)]
    struct Cut {
        canvas: Bounds,
        /// What it is cut to once the island rests.
        wanted: Bounds,
        /// It still has more room than that, and `REST_TIMER` runs.
        waiting: bool,
    }

    /// The cut-down windows, by handle.
    static CUTS: Mutex<Vec<(isize, Cut)>> = Mutex::new(Vec::new());

    /// The webview of a window that keeps its canvas, and the child window it
    /// is in, asked for once: every call to the webview takes time.
    struct Page {
        controller: ICoreWebView2Controller,
        container: HWND,
    }

    thread_local! {
        /// By window handle. Main thread only, where the window's messages
        /// and `run_on_main_thread` run.
        static PAGES: RefCell<HashMap<isize, Page>> = RefCell::new(HashMap::new());
    }

    fn cut(hwnd: HWND) -> Option<Cut> {
        let key = hwnd.0 as isize;
        CUTS.lock()
            .unwrap()
            .iter()
            .find(|(k, _)| *k == key)
            .map(|(_, c)| *c)
    }

    fn set_cut(hwnd: HWND, cut: Option<Cut>) {
        let key = hwnd.0 as isize;
        let mut cuts = CUTS.lock().unwrap();
        cuts.retain(|(k, _)| *k != key);
        cuts.extend(cut.map(|c| (key, c)));
    }

    fn bounds(hwnd: HWND) -> Option<Bounds> {
        let mut r = RECT::default();
        unsafe { GetWindowRect(hwnd, &mut r) }.ok()?;
        Some(Bounds {
            left: r.left,
            top: r.top,
            right: r.right,
            bottom: r.bottom,
        })
    }

    /// Lays the webview over the whole window, as wry has it: a window that is
    /// not cut down is its canvas.
    fn fill(hwnd: HWND) {
        let mut client = RECT::default();
        if unsafe { GetClientRect(hwnd, &mut client) }.is_err() {
            return;
        }
        PAGES.with(|pages| {
            let pages = pages.borrow();
            let Some(page) = pages.get(&(hwnd.0 as isize)) else {
                return;
            };
            unsafe {
                let _ = SetWindowPos(
                    page.container,
                    None,
                    0,
                    0,
                    client.right,
                    client.bottom,
                    SWP_NOACTIVATE | SWP_NOZORDER | SWP_NOOWNERZORDER,
                );
                let _ = page.controller.SetBounds(client);
                let _ = page.controller.NotifyParentWindowPositionChanged();
            }
        });
    }

    /// Puts the webview back over the canvas after its window moved. The page
    /// never sees the window change: nothing is laid out again.
    fn hold_canvas(hwnd: HWND, canvas: &Bounds) {
        let Some(now) = bounds(hwnd) else { return };
        PAGES.with(|pages| {
            if let Some(page) = pages.borrow().get(&(hwnd.0 as isize)) {
                let _ = unsafe {
                    SetWindowPos(
                        page.container,
                        None,
                        canvas.left - now.left,
                        canvas.top - now.top,
                        0,
                        0,
                        SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOZORDER | SWP_NOOWNERZORDER,
                    )
                };
            }
        });
    }

    /// The display Windows counts a window at `at` to: the one most of it is on.
    fn display_of(at: Bounds) -> HMONITOR {
        let rect = RECT {
            left: at.left,
            top: at.top,
            right: at.right,
            bottom: at.bottom,
        };
        unsafe { MonitorFromRect(&rect, MONITOR_DEFAULTTONEAREST) }
    }

    /// Moves a cut-down window's edges. Windows moves the window and the
    /// webview in it one after the other, and a frame shown between the two
    /// has the island beside its place. So the size, which takes the longest
    /// and moves nothing in the window, changes on its own, while the window
    /// is the larger of the two; its place changes right after a frame.
    fn move_edges(hwnd: HWND, from: Bounds, to: Bounds) {
        const STAY: SET_WINDOW_POS_FLAGS =
            SET_WINDOW_POS_FLAGS(SWP_NOACTIVATE.0 | SWP_NOZORDER.0 | SWP_NOOWNERZORDER.0);
        let (width, height) = (to.right - to.left, to.bottom - to.top);
        let resize = || {
            if (width, height) != (from.right - from.left, from.bottom - from.top) {
                let _ = unsafe { SetWindowPos(hwnd, None, 0, 0, width, height, STAY | SWP_NOMOVE) };
            }
        };
        // The webview follows in `keep_canvas_proc`, before anything else hears of it.
        let quiet = STAY | SWP_NOCOPYBITS | SWP_NOREDRAW | SWP_NOSENDCHANGING;
        let shift = || {
            if (to.left, to.top) != (from.left, from.top) {
                unsafe {
                    let _ = DwmFlush();
                    let _ = SetWindowPos(hwnd, None, to.left, to.top, 0, 0, quiet | SWP_NOSIZE);
                }
            }
        };
        let grows = to.holds(&from);
        // Between the two the window has the larger size at the smaller one's
        // place. At the right or bottom edge that can lie mostly on the next
        // display, and one with another scale has the window resized to it.
        let (large, small) = if grows { (to, from) } else { (from, to) };
        let between = Bounds {
            right: small.left + large.right - large.left,
            bottom: small.top + large.bottom - large.top,
            ..small
        };
        if display_of(between) != display_of(to) {
            unsafe {
                let _ = DwmFlush();
                let _ = SetWindowPos(hwnd, None, to.left, to.top, width, height, quiet);
            }
        } else if grows {
            resize();
            shift();
        } else {
            shift();
            resize();
        }
        PAGES.with(|pages| {
            if let Some(page) = pages.borrow().get(&(hwnd.0 as isize)) {
                let _ = unsafe { page.controller.NotifyParentWindowPositionChanged() };
            }
        });
    }

    /// wry fits the webview to the window on every resize. A cut-down window
    /// keeps that from it: even for a moment the page would see a narrower
    /// display, centre the island on it, and the window would follow the
    /// island there and back, over and over.
    unsafe extern "system" fn keep_canvas_proc(
        hwnd: HWND,
        message: u32,
        wparam: WPARAM,
        lparam: LPARAM,
        _id: usize,
        _data: usize,
    ) -> LRESULT {
        if message == WM_TIMER && wparam.0 == REST_TIMER {
            let _ = unsafe { KillTimer(Some(hwnd), REST_TIMER) };
            if let Some(cut) = cut(hwnd) {
                set_cut(
                    hwnd,
                    Some(Cut {
                        waiting: false,
                        ..cut
                    }),
                );
                if let Some(now) = bounds(hwnd) {
                    move_edges(hwnd, now, cut.wanted);
                }
            }
            return LRESULT(0);
        }
        if message == WM_WINDOWPOSCHANGED
            && let Some(cut) = cut(hwnd)
        {
            hold_canvas(hwnd, &cut.canvas);
        }
        if message == WM_SIZE && cut(hwnd).is_some() {
            return LRESULT(0);
        }
        let result = unsafe { DefSubclassProc(hwnd, message, wparam, lparam) };
        if message == WM_SIZE {
            fill(hwnd);
        }
        if message == WM_NCDESTROY {
            set_cut(hwnd, None);
            PAGES.with(|p| p.borrow_mut().remove(&(hwnd.0 as isize)));
        }
        result
    }

    /// Lets `fit` cut the window down while its page keeps the whole canvas.
    pub fn keep_canvas<R: Runtime>(window: &WebviewWindow<R>) {
        let Ok(hwnd) = window.hwnd() else { return };
        let key = hwnd.0 as isize;
        let _ = window.with_webview(move |webview| {
            let hwnd = HWND(key as _);
            let controller = webview.controller();
            let mut container = HWND::default();
            if unsafe { controller.ParentWindow(&mut container) }.is_err() || container.is_invalid()
            {
                return;
            }
            let page = Page {
                controller,
                container,
            };
            PAGES.with(|p| p.borrow_mut().insert(key, page));
            unsafe {
                let _ = SetWindowSubclass(hwnd, Some(keep_canvas_proc), 5, 0);
            }
            fill(hwnd);
        });
    }

    /// The window back to the whole canvas, before it is placed on a display.
    /// The webview is left as it is: fitted to the still cut-down window, the
    /// page would see a display a few hundred pixels wide for a moment. The
    /// display-sized `set_size` that follows fits it on its WM_SIZE.
    pub fn unfit<R: Runtime>(window: &WebviewWindow<R>) {
        let Ok(hwnd) = window.hwnd() else { return };
        let key = hwnd.0 as isize;
        let _ = window.run_on_main_thread(move || {
            let hwnd = HWND(key as _);
            let _ = unsafe { KillTimer(Some(hwnd), REST_TIMER) };
            set_cut(hwnd, None);
        });
    }

    /// Cuts the window down to the part of `canvas` with `shapes` on it (all
    /// of it while `whole`); the page stays where it is on the canvas. A
    /// window with about the right room stays as it is (`FIT_SLACK`).
    /// Otherwise what is missing is there at once, and what is too much goes
    /// once the shapes rest: a window cut in every frame of a motion shakes
    /// the island in it (`move_edges`).
    pub fn fit<R: Runtime>(
        window: &WebviewWindow<R>,
        canvas: &Display,
        shapes: &[HitRect],
        whole: bool,
    ) {
        let Ok(hwnd) = window.hwnd() else { return };
        let around = |margin: f64| {
            let (x, y, width, height) = fitted(
                canvas.width,
                canvas.height,
                canvas.scale,
                shapes,
                margin,
                whole,
            );
            Bounds {
                left: canvas.x + x,
                top: canvas.y + y,
                right: canvas.x + x + width,
                bottom: canvas.y + y + height,
            }
        };
        let exact = around(FIT_MARGIN);
        let (least, most) = (
            around(FIT_MARGIN - FIT_SLACK),
            around(FIT_MARGIN + FIT_SLACK),
        );
        let canvas = Bounds {
            left: canvas.x,
            top: canvas.y,
            right: canvas.x + canvas.width as i32,
            bottom: canvas.y + canvas.height as i32,
        };
        let key = hwnd.0 as isize;
        let _ = window.run_on_main_thread(move || {
            let hwnd = HWND(key as _);
            // Without its webview nothing would hold the page in place.
            if !PAGES.with(|p| p.borrow().contains_key(&key)) {
                return;
            }
            let Some(now) = bounds(hwnd) else { return };
            let wanted = if now.suits(&least, &most) { now } else { exact };
            // The same again, and the window already waits to be cut to it.
            if cut(hwnd).is_some_and(|c| c.waiting && c.wanted == wanted && c.canvas == canvas) {
                return;
            }
            let next = now.grown(wanted, canvas);
            let waiting = next != wanted;
            set_cut(
                hwnd,
                Some(Cut {
                    canvas,
                    wanted,
                    waiting,
                }),
            );
            if next != now {
                move_edges(hwnd, now, next);
            }
            unsafe {
                if waiting {
                    // Starts over while it runs: the shapes still move.
                    SetTimer(Some(hwnd), REST_TIMER, REST_MS, None);
                } else {
                    let _ = KillTimer(Some(hwnd), REST_TIMER);
                }
            }
        });
    }
}

#[cfg(target_os = "linux")]
#[path = "linux/island.rs"]
mod platform;

#[cfg(not(any(windows, target_os = "linux")))]
mod platform {
    use super::IslandState;
    use tauri::{Runtime, WebviewWindow};

    pub fn style<R: Runtime>(_window: &WebviewWindow<R>) {}

    pub fn watch_displays<R: Runtime>(_window: &WebviewWindow<R>) {}

    pub fn display_changes() -> u32 {
        0
    }

    pub fn show_in_captures<R: Runtime>(window: &WebviewWindow<R>, show: bool) {
        let _ = window.set_content_protected(!show);
    }

    pub fn set_focusable<R: Runtime>(
        window: &WebviewWindow<R>,
        _state: &IslandState,
        focusable: bool,
        take: bool,
    ) {
        if focusable && take {
            let _ = window.set_focus();
        }
    }

    /// The Mac build is only for designing; outside clicks come from the page there.
    pub fn mouse_buttons_down() -> bool {
        false
    }

    pub fn look() -> Option<super::Look> {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::{
        Bounds, CaptureHold, Display, DisplayChoice, DisplaySettle, FIT_MARGIN, FIT_SLACK, HitRect,
        MirrorFrame, MirrorPosition, ask_placement_again, fitted, mirrored,
    };

    #[test]
    fn the_watcher_asks_where_the_window_is_after_a_move_until_it_has_moved() {
        // Linux keeps the answer between the 16th ticks...
        assert!(!ask_placement_again(true, false, 33, 0));
        assert!(ask_placement_again(true, false, 32, 0));
        // ...after a display change, and for 16 ticks after a move.
        assert!(ask_placement_again(true, true, 33, 0));
        for tick in 40..56 {
            assert!(ask_placement_again(true, false, tick, 40), "tick {tick}");
        }
        assert!(!ask_placement_again(true, false, 57, 40));
        // Across the wrap of the tick count too.
        assert!(ask_placement_again(true, false, 3, u32::MAX - 2));
        // Elsewhere on every tick, as before.
        assert!(ask_placement_again(false, false, 33, 0));
    }

    fn shape(x: f64, y: f64, width: f64, height: f64) -> HitRect {
        HitRect {
            x,
            y,
            width,
            height,
            ..HitRect::default()
        }
    }

    #[test]
    fn the_pointer_brushes_the_lights_under_the_island() {
        let island = shape(900.0, 0.0, 200.0, 32.0);
        assert!(island.near(1000.0, 40.0, 26.0) && !island.contains(1000.0, 40.0));
        assert!(island.near(880.0, 50.0, 26.0));
        assert!(!island.near(1000.0, 60.0, 26.0));
        assert!(!island.near(870.0, 20.0, 26.0));
    }

    #[test]
    fn the_window_keeps_only_what_is_drawn_with_room_for_shadows() {
        // A 2560×1440 display at 125%: a closed island at the top centre.
        let island = shape(924.0, 0.0, 200.0, 36.0);
        assert_eq!(
            fitted(2560, 1440, 1.25, &[island], 40.0, false),
            (1105, 0, 350, 95),
            "no display-sized window for Snipping Tool to take (#529)"
        );
    }

    #[test]
    fn the_window_spans_every_shape_and_stays_on_its_display() {
        let island = shape(400.0, 0.0, 200.0, 36.0);
        let button = shape(1880.0, 1050.0, 40.0, 40.0);
        assert_eq!(
            fitted(1920, 1080, 1.0, &[island, button], 40.0, false),
            (360, 0, 1560, 1080)
        );
    }

    #[test]
    fn a_held_page_keeps_the_whole_canvas() {
        let island = shape(924.0, 0.0, 200.0, 36.0);
        assert_eq!(
            fitted(2560, 1440, 1.25, &[island], 40.0, true),
            (0, 0, 2560, 1440)
        );
    }

    #[test]
    fn a_window_gets_larger_at_once_and_smaller_only_later() {
        let at = |left, top, right, bottom| Bounds {
            left,
            top,
            right,
            bottom,
        };
        let canvas = at(0, 0, 2560, 1440);
        let closed = at(1118, 1300, 1442, 1430);
        let picker = at(900, 1200, 1660, 1430);
        assert_eq!(closed.grown(picker, canvas), picker, "opening");
        assert_eq!(picker.grown(closed, canvas), picker, "closing");
        let beside = at(1300, 1250, 1800, 1430);
        assert_eq!(
            closed.grown(beside, canvas),
            at(1118, 1250, 1800, 1430),
            "moving"
        );
        let other_display = at(2560, 234, 2900, 300);
        assert_eq!(
            other_display.grown(closed, canvas),
            closed,
            "a window left on another display never spans both"
        );
    }

    #[test]
    fn a_window_stays_where_it_is_while_the_island_swells_under_the_pointer() {
        let around = |shape: HitRect, margin| {
            let (x, y, width, height) = fitted(1920, 1080, 1.0, &[shape], margin, false);
            Bounds {
                left: x,
                top: y,
                right: x + width,
                bottom: y + height,
            }
        };
        let suits = |now: Bounds, shape: HitRect| {
            now.suits(
                &around(shape, FIT_MARGIN - FIT_SLACK),
                &around(shape, FIT_MARGIN + FIT_SLACK),
            )
        };
        // At the bottom edge, as wide as the widest counts make it, and 3% larger.
        let closed = shape(560.0, 1056.0, 800.0, 24.0);
        let swollen = shape(548.0, 1055.28, 824.0, 24.72);
        let now = around(closed, FIT_MARGIN);
        assert!(suits(now, swollen), "the pointer comes");
        assert!(suits(now, closed), "and goes");
        // In a corner all of it goes to one side.
        assert!(suits(
            around(shape(0.0, 1056.0, 800.0, 24.0), FIT_MARGIN),
            shape(0.0, 1055.28, 824.0, 24.72),
        ));
        let open = shape(680.0, 700.0, 560.0, 380.0);
        assert!(!suits(now, open), "opening needs a larger window");
        assert!(
            !suits(around(open, FIT_MARGIN), shape(860.0, 1056.0, 200.0, 24.0)),
            "and closing gives it back"
        );
    }

    #[test]
    fn nothing_drawn_leaves_a_pixel() {
        let empty = shape(10.0, 10.0, 0.0, 0.0);
        let broken = shape(f64::NAN, 0.0, 10.0, 10.0);
        assert_eq!(fitted(1920, 1080, 1.0, &[], 40.0, false), (0, 0, 1, 1));
        assert_eq!(
            fitted(1920, 1080, 1.0, &[empty, broken], 40.0, false),
            (0, 0, 1, 1)
        );
    }

    #[test]
    fn a_picture_for_the_phone_lets_go_of_the_island_as_others_want_it_then() {
        // Shown; /screen holds it out, and the person turns Show in screenshots off meanwhile.
        let mut captures = CaptureHold::default();
        captures.hold(true);
        assert!(captures.out());
        captures.hidden = true;
        captures.hold(false);
        assert!(captures.out(), "out, as the person wants now");
        // Watch reads the display; it stops while the picture is taken.
        let mut captures = CaptureHold {
            hidden: true,
            holds: 0,
        };
        captures.hold(true);
        captures.hidden = false;
        assert!(captures.out(), "still out for the picture");
        captures.hold(false);
        assert!(!captures.out(), "shown again once the picture is taken");
        // Two pictures at once: out until both are taken.
        let mut captures = CaptureHold::default();
        captures.hold(true);
        captures.hold(true);
        captures.hold(false);
        assert!(captures.out());
        captures.hold(false);
        assert!(!captures.out());
        captures.hold(false);
        assert!(!captures.out(), "letting go twice holds nothing");
    }
    use std::time::{Duration, Instant};

    fn display(x: i32, width: u32, scale: f64) -> Display {
        Display {
            x,
            y: 0,
            width,
            height: 1080,
            scale,
            work_x: x,
            work_y: 0,
            work_width: width,
            work_height: 1080,
        }
    }

    #[test]
    fn only_all_displays_has_mirrors_and_never_on_the_islands_display() {
        let displays = [
            display(0, 1920, 1.0),
            display(1920, 2560, 1.5),
            display(-1280, 1280, 1.0),
        ];
        assert!(mirrored(DisplayChoice::Primary, &displays, Some((0, 0))).is_empty());
        assert!(mirrored(DisplayChoice::Cursor, &displays, Some((0, 0))).is_empty());
        assert_eq!(
            mirrored(DisplayChoice::All, &displays, Some((1920, 0))),
            [displays[0], displays[2]]
        );
        assert!(mirrored(DisplayChoice::All, &displays[..1], Some((0, 0))).is_empty());
        // The island's display just went away: every display left has a mirror
        // until the island lands on one.
        assert_eq!(
            mirrored(DisplayChoice::All, &displays[..1], Some((1920, 0))).len(),
            1
        );
    }

    #[test]
    fn a_mirror_answers_on_its_own_display_at_that_displays_scale() {
        let frame = MirrorFrame {
            width: 200.0,
            hit: HitRect {
                x: 0.0,
                y: 0.0,
                width: 200.0,
                height: 30.0,
                top_radius: 0.0,
                bottom_radius: 0.0,
            },
            ..Default::default()
        };
        // 2560 physical at 150 % is 1706.67 CSS wide, its frame centred there.
        let right = display(1920, 2560, 1.5);
        let centre = 1920.0 + 1280.0;
        assert!(right.over(&frame, centre, 10.0));
        assert!(right.over(&frame, centre + 149.0, 44.0));
        assert!(!right.over(&frame, centre + 151.0, 10.0));
        assert!(!right.over(&frame, centre, 46.0));
        assert!(
            !right.over(&frame, 960.0, 10.0),
            "another display's pointer"
        );
        let left = display(-1280, 1280, 1.0);
        assert!(left.over(&frame, -640.0, 10.0));
    }

    #[test]
    fn a_mirror_answers_at_the_saved_position_near_the_bottom() {
        let frame = MirrorFrame {
            width: 200.0,
            height: 30.0,
            position: Some(MirrorPosition { x: 0.9, y: 0.95 }),
            hit: HitRect {
                width: 200.0,
                height: 30.0,
                ..Default::default()
            },
            ..Default::default()
        };
        let display = display(-1920, 1920, 1.0);
        let (left, top) = display.frame_origin(&frame);
        assert_eq!((left, top), (1548.0, 997.5));
        assert!(display.over(&frame, -1920.0 + left + 100.0, top + 15.0));
        assert!(!display.over(&frame, -1920.0 + 960.0, 15.0));
    }

    #[test]
    fn a_mirror_applies_capsule_gap_from_its_current_edge() {
        let display = display(0, 1920, 1.0);
        let mut frame = MirrorFrame {
            width: 200.0,
            height: 30.0,
            edge_gap: 15.0,
            ..Default::default()
        };
        for (position, expected) in [
            (MirrorPosition { x: 0.5, y: 0.0 }, (860.0, 15.0)),
            (MirrorPosition { x: 0.5, y: 1.0 }, (860.0, 1035.0)),
            (MirrorPosition { x: 0.0, y: 0.5 }, (15.0, 525.0)),
            (MirrorPosition { x: 1.0, y: 0.5 }, (1705.0, 525.0)),
        ] {
            frame.position = Some(position);
            assert_eq!(display.frame_origin(&frame), expected);
        }
    }

    #[test]
    fn a_burst_of_display_messages_acts_once_after_it_ends() {
        let mut settle = DisplaySettle::default();
        let start = Instant::now();
        let at = |ms| start + Duration::from_millis(ms);
        assert!(!settle.poll(0, at(0)), "nothing happened yet");
        assert!(!settle.poll(1, at(0)));
        assert!(!settle.poll(1, at(50)));
        assert!(!settle.poll(3, at(60)), "still arriving");
        assert!(!settle.poll(3, at(159)));
        assert!(settle.poll(3, at(160)));
        assert!(!settle.poll(3, at(500)), "only once");
    }

    #[cfg(windows)]
    #[test]
    fn mouse_and_focus_style_updates_keep_the_video_overlay_non_occluding() {
        use windows::Win32::UI::WindowsAndMessaging::{
            WS_EX_APPWINDOW, WS_EX_LAYERED, WS_EX_NOACTIVATE, WS_EX_NOREDIRECTIONBITMAP,
            WS_EX_TOOLWINDOW, WS_EX_TOPMOST, WS_EX_TRANSPARENT,
        };
        let base = WS_EX_TOPMOST.0 | WS_EX_NOREDIRECTIONBITMAP.0;
        // Closing, hovering, clicking, focusing an input and leaving the island
        // all rebuild this style in Tao; each must remain a tool window.
        for generated in [
            base | WS_EX_LAYERED.0 | WS_EX_TRANSPARENT.0 | WS_EX_NOACTIVATE.0,
            base,
            base | WS_EX_APPWINDOW.0,
            base | WS_EX_NOACTIVATE.0,
        ] {
            let actual = super::platform::overlay_style(generated);
            assert_ne!(actual & WS_EX_TOOLWINDOW.0, 0);
            assert_eq!(actual & WS_EX_APPWINDOW.0, 0);
            assert_eq!(
                actual & !(WS_EX_TOOLWINDOW.0 | WS_EX_APPWINDOW.0),
                generated & !(WS_EX_TOOLWINDOW.0 | WS_EX_APPWINDOW.0)
            );
        }
    }

    #[cfg(windows)]
    #[test]
    fn styling_the_display_sized_canvas_opts_it_out_of_fullscreen_detection() {
        use windows::Win32::UI::WindowsAndMessaging::{
            CreateWindowExW, DestroyWindow, GetPropW, WINDOW_EX_STYLE, WS_POPUP,
        };
        use windows::core::w;
        let hwnd = unsafe {
            CreateWindowExW(
                WINDOW_EX_STYLE(0),
                w!("STATIC"),
                w!(""),
                WS_POPUP,
                0,
                0,
                1,
                1,
                None,
                None,
                None,
                None,
            )
        }
        .unwrap();
        let marked = || !unsafe { GetPropW(hwnd, w!("NonRudeHWND")) }.is_invalid();
        assert!(!marked());
        super::platform::style_handle(hwnd);
        assert!(marked());
        unsafe { DestroyWindow(hwnd) }.unwrap();
    }

    fn rect(top: f64, bottom: f64) -> HitRect {
        HitRect {
            x: 0.0,
            y: 0.0,
            width: 100.0,
            height: 40.0,
            top_radius: top,
            bottom_radius: bottom,
        }
    }

    #[test]
    fn rounded_bottom_corners_let_the_pointer_through() {
        let r = rect(0.0, 20.0);
        assert!(r.contains(50.0, 20.0));
        assert!(
            r.contains(0.0, 0.0),
            "square top corner belongs to the island"
        );
        assert!(!r.contains(1.0, 39.0));
        assert!(!r.contains(99.0, 39.0));
        assert!(r.contains(50.0, 39.0));
        assert!(!r.contains(101.0, 20.0));
    }

    #[test]
    fn a_circle_is_a_rect_rounded_all_round() {
        let c = HitRect {
            x: 10.0,
            y: 10.0,
            width: 44.0,
            height: 44.0,
            top_radius: 22.0,
            bottom_radius: 22.0,
        };
        assert!(c.contains(32.0, 32.0));
        assert!(!c.contains(11.0, 11.0));
        assert!(!c.contains(53.0, 53.0));
        assert!(c.contains(32.0, 10.5));
    }

    #[test]
    fn deserializes_from_the_page() {
        let r: HitRect = serde_json::from_str(
            r#"{"x":1,"y":2,"width":3,"height":4,"topRadius":0,"bottomRadius":8}"#,
        )
        .unwrap();
        assert_eq!(r.bottom_radius, 8.0);
    }
}
