// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Windows: finds Discord's message box through UI Automation and types with
//! SendInput. When Discord shows another conversation, opens the right one
//! through its quick switcher (Ctrl+K) first. The checks themselves live in
//! `discord_reply.rs`.

use super::{
    Matched, Placement, Settling, Target, holds_query, is_blank, match_target, switcher_plan,
    switcher_query, switcher_result_server, target, window_names_server,
};
use std::{
    mem::size_of,
    thread,
    time::{Duration, Instant},
};
use windows::Win32::Foundation::HWND;
use windows::Win32::System::Com::{CLSCTX_INPROC_SERVER, CoCreateInstance};
use windows::Win32::UI::Accessibility::{
    CUIAutomation8, IUIAutomation, IUIAutomationElement, IUIAutomationExpandCollapsePattern,
    IUIAutomationTextPattern, IUIAutomationValuePattern, TreeScope_Descendants,
    UIA_ButtonControlTypeId, UIA_ComboBoxControlTypeId, UIA_ControlTypePropertyId,
    UIA_EditControlTypeId, UIA_ExpandCollapsePatternId, UIA_HyperlinkControlTypeId,
    UIA_ListControlTypeId, UIA_ListItemControlTypeId, UIA_TextControlTypeId, UIA_TextPatternId,
    UIA_ValuePatternId,
};
use windows::Win32::UI::Input::KeyboardAndMouse::{
    INPUT, INPUT_0, INPUT_KEYBOARD, KEYBDINPUT, KEYEVENTF_KEYUP, KEYEVENTF_UNICODE, SendInput,
    VIRTUAL_KEY, VK_CONTROL, VK_DOWN, VK_ESCAPE, VK_RETURN, VK_SHIFT,
};
use windows::Win32::UI::WindowsAndMessaging::{
    GetForegroundWindow, GetWindowTextW, GetWindowThreadProcessId,
};

const VK_K: VIRTUAL_KEY = VIRTUAL_KEY(0x4B);
/// Quick switcher results Openbar opens one after another before giving up.
const MAX_CANDIDATES: usize = 6;

/// What the editor holds now, through ValuePattern or else TextPattern.
fn editor_text(editor: &IUIAutomationElement) -> Option<String> {
    unsafe {
        if let Ok(pattern) =
            editor.GetCurrentPatternAs::<IUIAutomationValuePattern>(UIA_ValuePatternId)
            && let Ok(value) = pattern.CurrentValue()
        {
            return Some(value.to_string());
        }
        let pattern = editor
            .GetCurrentPatternAs::<IUIAutomationTextPattern>(UIA_TextPatternId)
            .ok()?;
        Some(pattern.DocumentRange().ok()?.GetText(-1).ok()?.to_string())
    }
}

fn key(vk: VIRTUAL_KEY, up: bool) -> INPUT {
    INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 {
            ki: KEYBDINPUT {
                wVk: vk,
                wScan: 0,
                dwFlags: if up {
                    KEYEVENTF_KEYUP
                } else {
                    Default::default()
                },
                time: 0,
                dwExtraInfo: 0,
            },
        },
    }
}

fn unicode(unit: u16, up: bool) -> INPUT {
    INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 {
            ki: KEYBDINPUT {
                wVk: VIRTUAL_KEY(0),
                wScan: unit,
                dwFlags: if up {
                    KEYEVENTF_UNICODE | KEYEVENTF_KEYUP
                } else {
                    KEYEVENTF_UNICODE
                },
                time: 0,
                dwExtraInfo: 0,
            },
        },
    }
}

fn inject(inputs: &[INPUT]) -> Result<(), String> {
    let sent = unsafe { SendInput(inputs, size_of::<INPUT>() as i32) } as usize;
    (sent == inputs.len())
        .then_some(())
        .ok_or_else(|| "inputRefused".into())
}

/// Presses keys only while Discord has the foreground.
fn press(window: HWND, inputs: &[INPUT]) -> Result<(), String> {
    if unsafe { GetForegroundWindow() } != window {
        return Err("focusLost".into());
    }
    inject(inputs)
}

fn tap(vk: VIRTUAL_KEY) -> [INPUT; 2] {
    [key(vk, false), key(vk, true)]
}

/// Types in chunks and checks before each one that Discord still has the
/// foreground, so a switch to another app mid-reply stops the rest going there.
fn type_text(window: HWND, text: &str) -> Result<(), String> {
    let mut typed = false;
    let mut flush = |inputs: &mut Vec<INPUT>| -> Result<(), String> {
        if unsafe { GetForegroundWindow() } != window {
            return Err(if typed {
                "typingInterrupted"
            } else {
                "focusLost"
            }
            .into());
        }
        inject(inputs)?;
        typed = true;
        inputs.clear();
        Ok(())
    };
    let mut inputs = Vec::with_capacity(128);
    for ch in text.chars() {
        if ch == '\n' {
            inputs.extend([
                key(VK_SHIFT, false),
                key(VK_RETURN, false),
                key(VK_RETURN, true),
                key(VK_SHIFT, true),
            ]);
        } else {
            for unit in ch.encode_utf16(&mut [0; 2]).iter().copied() {
                inputs.extend([unicode(unit, false), unicode(unit, true)]);
            }
        }
        if inputs.len() >= 128 {
            flush(&mut inputs)?;
        }
    }
    if !inputs.is_empty() {
        flush(&mut inputs)?;
    }
    Ok(())
}

fn of_type(
    automation: &IUIAutomation,
    root: &IUIAutomationElement,
    control: i32,
) -> Vec<IUIAutomationElement> {
    unsafe {
        let Ok(condition) =
            automation.CreatePropertyCondition(UIA_ControlTypePropertyId, &control.into())
        else {
            return Vec::new();
        };
        let Ok(elements) = root.FindAll(TreeScope_Descendants, &condition) else {
            return Vec::new();
        };
        (0..elements.Length().unwrap_or(0))
            .filter_map(|index| elements.GetElement(index).ok())
            .collect()
    }
}

fn class_name(element: &IUIAutomationElement) -> String {
    unsafe { element.CurrentClassName() }
        .map(|s| s.to_string())
        .unwrap_or_default()
}

fn name(element: &IUIAutomationElement) -> String {
    unsafe { element.CurrentName() }
        .map(|s| s.to_string())
        .unwrap_or_default()
}

fn composer(automation: &IUIAutomation, window: HWND) -> Option<IUIAutomationElement> {
    let root = unsafe { automation.ElementFromHandle(window) }.ok()?;
    of_type(automation, &root, UIA_EditControlTypeId.0)
        .into_iter()
        .find(|element| class_name(element).contains("slateTextArea"))
}

fn window_title(window: HWND) -> String {
    let mut wide = [0u16; 512];
    let len = unsafe { GetWindowTextW(window, &mut wide) }.max(0) as usize;
    String::from_utf16_lossy(&wide[..len])
}

/// A name in the channel list without the kind Discord appends for screen
/// readers: `general (text channel)` reads `general`.
fn without_kind(label: &str) -> String {
    let label = label.trim();
    match label.rsplit_once(" (") {
        Some((head, _)) if label.ends_with(')') => head.trim().to_string(),
        _ => label.to_string(),
    }
}

/// Reads where the selected conversation sits in the channel list: the category
/// above it, and the channel above it when it is a thread. The list is read in
/// order. A category header is the one collapsible button (ExpandCollapse)
/// followed by its name, a text channel the one link, and the selected row
/// carries Discord's `selected_` class, which holds in any language.
fn placement(automation: &IUIAutomation, window: HWND) -> Placement {
    let mut found = Placement::default();
    let Ok(root) = (unsafe { automation.ElementFromHandle(window) }) else {
        return found;
    };
    let Some(selected) = of_type(automation, &root, UIA_ListItemControlTypeId.0)
        .into_iter()
        .find(|item| {
            class_name(item)
                .split_whitespace()
                .any(|class| class.starts_with("selected_"))
        })
    else {
        return found;
    };
    let Some(list) = (|| unsafe {
        let walker = automation.ControlViewWalker().ok()?;
        let mut node = walker.GetParentElement(&selected).ok()?;
        while node.CurrentControlType().ok()? != UIA_ListControlTypeId {
            node = walker.GetParentElement(&node).ok()?;
        }
        Some(node)
    })() else {
        return found;
    };
    let Ok(everything) = (unsafe {
        automation
            .CreateTrueCondition()
            .and_then(|all| list.FindAll(TreeScope_Descendants, &all))
    }) else {
        return found;
    };
    let mut header_open = false;
    let mut channel = None;
    let mut selected_seen = false;
    let mut selected_is_channel = false;
    for index in 0..unsafe { everything.Length() }.unwrap_or(0) {
        let Ok(element) = (unsafe { everything.GetElement(index) }) else {
            continue;
        };
        let Ok(control) = (unsafe { element.CurrentControlType() }) else {
            continue;
        };
        if selected_seen {
            // The selected row's own children: a link makes it a channel.
            if control == UIA_ListItemControlTypeId {
                break;
            }
            if control == UIA_HyperlinkControlTypeId {
                selected_is_channel = true;
                break;
            }
            continue;
        }
        if unsafe { automation.CompareElements(&element, &selected) }
            .is_ok_and(|same| same.as_bool())
        {
            selected_seen = true;
            continue;
        }
        if control == UIA_ButtonControlTypeId
            && unsafe {
                element.GetCurrentPatternAs::<IUIAutomationExpandCollapsePattern>(
                    UIA_ExpandCollapsePatternId,
                )
            }
            .is_ok()
        {
            header_open = true;
        } else if control == UIA_TextControlTypeId && header_open {
            let text = name(&element);
            if !text.trim().is_empty() {
                found.category = Some(text.trim().to_string());
                channel = None;
                header_open = false;
            }
        } else if control == UIA_HyperlinkControlTypeId {
            channel = Some(without_kind(&name(&element)));
        }
    }
    if selected_seen && !selected_is_channel {
        found.parent_channel = channel;
    }
    found
}

/// The conversation Discord shows: its message box, the box's label, and how
/// it passed the checks.
type Shown = (IUIAutomationElement, String, Matched);

/// Whether Discord shows the conversation now; the message box when it does.
fn shown(automation: &IUIAutomation, window: HWND, target: &Target) -> Option<Shown> {
    let editor = composer(automation, window)?;
    let label = name(&editor);
    let placement = match target {
        Target::Channel { .. } => placement(automation, window),
        Target::DirectMessage(_) => Placement::default(),
    };
    let how = match_target(target, &label, &window_title(window), &placement)?;
    Some((editor, label, how))
}

fn focused(automation: &IUIAutomation) -> Option<IUIAutomationElement> {
    unsafe { automation.GetFocusedElement() }.ok()
}

fn automation_id(element: &IUIAutomationElement) -> String {
    unsafe { element.CurrentAutomationId() }
        .map(|s| s.to_string())
        .unwrap_or_default()
}

/// Opens the quick switcher, waits for its search field to take the keyboard,
/// and returns the field.
fn open_switcher(automation: &IUIAutomation, window: HWND) -> Result<IUIAutomationElement, String> {
    for _ in 0..4 {
        press(
            window,
            &[
                key(VK_CONTROL, false),
                key(VK_K, false),
                key(VK_K, true),
                key(VK_CONTROL, true),
            ],
        )?;
        for _ in 0..12 {
            thread::sleep(Duration::from_millis(50));
            if let Some(field) = focused(automation)
                && unsafe { field.CurrentControlType() } == Ok(UIA_ComboBoxControlTypeId)
            {
                return Ok(field);
            }
        }
    }
    Err("wrongChat".into())
}

/// What the switcher lists now: (automation id, label).
fn switcher_results(automation: &IUIAutomation, window: HWND) -> Vec<(String, String)> {
    let Ok(root) = (unsafe { automation.ElementFromHandle(window) }) else {
        return Vec::new();
    };
    of_type(automation, &root, UIA_ListItemControlTypeId.0)
        .into_iter()
        .filter_map(|item| {
            let id = automation_id(&item);
            (id.starts_with("quick-switcher-") && id.contains("-item-")).then(|| (id, name(&item)))
        })
        .collect()
}

/// Opens the switcher, types the query and returns the results it lists.
fn search(
    automation: &IUIAutomation,
    window: HWND,
    target: &Target,
) -> Result<Vec<(String, String)>, String> {
    let query = switcher_query(target);
    let field = open_switcher(automation, window)?;
    // Its recent conversations, listed a moment after the field is there.
    let mut opened = Vec::new();
    for _ in 0..6 {
        opened = switcher_results(automation, window);
        if !opened.is_empty() {
            break;
        }
        thread::sleep(Duration::from_millis(80));
    }
    type_text(window, &query)?;
    let started = Instant::now();
    let mut settling = Settling::new(opened);
    loop {
        thread::sleep(Duration::from_millis(150));
        let typed = editor_text(&field).is_none_or(|text| holds_query(&text, &query));
        let listed = switcher_results(automation, window);
        if let Some(results) = settling.read(target, typed, listed, started.elapsed()) {
            return Ok(results);
        }
    }
}

/// Walks the switcher's highlight to the result with this label, reading it
/// before Enter, and opens it.
fn pick(
    automation: &IUIAutomation,
    window: HWND,
    results: &[(String, String)],
    label: &str,
) -> Result<(), String> {
    let Some((wanted, _)) = results.iter().find(|(_, found)| found == label) else {
        let _ = press(window, &tap(VK_ESCAPE));
        return Err("wrongChat".into());
    };
    for _ in 0..=results.len() {
        if focused(automation).is_some_and(|element| automation_id(&element) == *wanted) {
            return press(window, &tap(VK_RETURN));
        }
        press(window, &tap(VK_DOWN))?;
        thread::sleep(Duration::from_millis(60));
    }
    let _ = press(window, &tap(VK_ESCAPE));
    Err("wrongChat".into())
}

/// Waits for Discord to show the picked result. A server result counts only
/// once the window title names its server, and the checks must pass twice in a
/// row, so a channel list Discord has not redrawn yet is not read as the new one.
fn wait_shown(
    automation: &IUIAutomation,
    window: HWND,
    target: &Target,
    label: &str,
) -> Option<Shown> {
    let server = match target {
        Target::Channel { .. } => Some(switcher_result_server(label)),
        Target::DirectMessage(_) => None,
    };
    let deadline = Instant::now() + Duration::from_millis(3000);
    let mut passed_once = false;
    while Instant::now() < deadline {
        thread::sleep(Duration::from_millis(150));
        let arrived = server
            .as_deref()
            .is_none_or(|server| window_names_server(&window_title(window), server));
        match shown(automation, window, target).filter(|_| arrived) {
            Some(found) if passed_once => return Some(found),
            Some(_) => passed_once = true,
            None => passed_once = false,
        }
    }
    None
}

/// Opens the conversation through the quick switcher: types `#name` or `@name`
/// and opens the results that name it (`switcher_plan`). With a result on the
/// notification's server, the first one that passes by the server wins. When the
/// notification named only a category or parent channel, which another server
/// can share, every result is opened and Openbar goes on only when exactly one
/// passes; it then opens that one again.
fn open_conversation(
    automation: &IUIAutomation,
    window: HWND,
    target: &Target,
) -> Result<(IUIAutomationElement, String), String> {
    let first = search(automation, window, target)?;
    let labels: Vec<String> = first.iter().map(|(_, label)| label.clone()).collect();
    let Some(plan) = switcher_plan(target, &labels, MAX_CANDIDATES) else {
        let _ = press(window, &tap(VK_ESCAPE));
        return Err("wrongChat".into());
    };
    let mut results = Some(first);
    let mut passed: Option<(usize, Option<Shown>)> = None;
    for (at, label) in plan.labels.iter().enumerate() {
        let listed = match results.take() {
            Some(listed) => listed,
            None => search(automation, window, target)?,
        };
        pick(automation, window, &listed, label)?;
        let found = wait_shown(automation, window, target, label)
            .filter(|(_, _, how)| !plan.by_server || *how == Matched::Server);
        let Some(found) = found else {
            // The one that passed is no longer what Discord shows.
            if let Some((_, shown)) = passed.as_mut() {
                *shown = None;
            }
            continue;
        };
        if !plan.exhaustive {
            return Ok((found.0, found.1));
        }
        if passed.is_some() {
            // Two conversations pass the same checks: send to neither.
            return Err("wrongChat".into());
        }
        passed = Some((at, Some(found)));
    }
    match passed {
        Some((_, Some(found))) => Ok((found.0, found.1)),
        Some((at, None)) => {
            let label = &plan.labels[at];
            let listed = search(automation, window, target)?;
            pick(automation, window, &listed, label)?;
            wait_shown(automation, window, target, label)
                .map(|(editor, name, _)| (editor, name))
                .ok_or_else(|| "wrongChat".into())
        }
        None => Err("wrongChat".into()),
    }
}

/// Discord's main window once it has the foreground.
fn discord_window() -> Option<HWND> {
    for _ in 0..16 {
        let window = unsafe { GetForegroundWindow() };
        let mut pid = 0;
        unsafe { GetWindowThreadProcessId(window, Some(&mut pid)) };
        let is_discord = crate::shell::process_path(pid).is_some_and(|path| {
            std::path::Path::new(&path)
                .file_name()
                .is_some_and(|name| name.to_string_lossy().eq_ignore_ascii_case("Discord.exe"))
        });
        if is_discord {
            return Some(window);
        }
        thread::sleep(Duration::from_millis(200));
    }
    None
}

pub fn send(_app_id: &str, title: &str, text: &str) -> Result<(), String> {
    let target = target(title).ok_or("noChat")?;
    let text = text.trim();
    if text.is_empty() || text.chars().count() > super::LIMIT {
        return Err("tooLong".into());
    }
    if !crate::notifications::notifications_open("com.squirrel.Discord.Discord".into()) {
        return Err("openFailed".into());
    }
    let _apartment = crate::com::Apartment::mta().map_err(|_| "inspectFailed")?;
    let automation: IUIAutomation =
        unsafe { CoCreateInstance(&CUIAutomation8, None, CLSCTX_INPROC_SERVER) }
            .map_err(|_| "inspectFailed")?;
    let window = discord_window().ok_or("wrongChat")?;

    // A window restored from the tray builds its message box a moment later.
    let mut current = None;
    for _ in 0..5 {
        if composer(&automation, window).is_some() {
            current = shown(&automation, window, &target);
            break;
        }
        thread::sleep(Duration::from_millis(200));
    }
    // Only a title that names the server settles it in place; a category or
    // parent channel another server shares goes through the switcher.
    let (editor, editor_name) = match current {
        Some((editor, label, Matched::Server)) => (editor, label),
        _ => open_conversation(&automation, window, &target)?,
    };

    // Enter would send a half-written message there together with the reply.
    let existing = editor_text(&editor).ok_or("inspectFailed")?;
    if !is_blank(&existing, &editor_name) {
        return Err("draftInDiscord".into());
    }
    unsafe { editor.SetFocus() }.map_err(|_| "focusLost")?;
    thread::sleep(Duration::from_millis(80));
    let focused = focused(&automation).ok_or("focusLost")?;
    if !unsafe { automation.CompareElements(&editor, &focused) }.is_ok_and(|same| same.as_bool())
        || unsafe { GetForegroundWindow() } != window
    {
        return Err("focusLost".into());
    }
    type_text(window, text)?;
    thread::sleep(Duration::from_millis(120));
    if unsafe { GetForegroundWindow() } != window {
        return Err("typingInterrupted".into());
    }
    inject(&tap(VK_RETURN))?;
    Ok(())
}

/// Drives the person's own Discord, so it runs only on request:
/// `OPENBAR_DISCORD_LIVE_TITLE="…" OPENBAR_DISCORD_LIVE_TEXT="…" cargo test
/// discord_reply_live -- --ignored`. Without a text it opens the conversation
/// and sends nothing.
#[cfg(test)]
mod live {
    #[test]
    #[ignore = "drives the running Discord"]
    fn discord_reply_live() {
        let title = std::env::var("OPENBAR_DISCORD_LIVE_TITLE").expect("title");
        let target = super::target(&title).expect("target");
        match std::env::var("OPENBAR_DISCORD_LIVE_TEXT") {
            Ok(text) => super::send("com.squirrel.Discord.Discord", &title, &text).unwrap(),
            Err(_) => {
                assert!(crate::notifications::notifications_open(
                    "com.squirrel.Discord.Discord".into()
                ));
                let _apartment = crate::com::Apartment::mta().unwrap();
                let automation: super::IUIAutomation = unsafe {
                    super::CoCreateInstance(
                        &super::CUIAutomation8,
                        None,
                        super::CLSCTX_INPROC_SERVER,
                    )
                }
                .unwrap();
                let window = super::discord_window().expect("Discord in front");
                if !matches!(
                    super::shown(&automation, window, &target),
                    Some((_, _, super::Matched::Server))
                ) {
                    super::open_conversation(&automation, window, &target).unwrap();
                }
            }
        }
    }
}
