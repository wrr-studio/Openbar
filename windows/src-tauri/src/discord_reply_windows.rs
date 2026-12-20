// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! Windows: finds Discord's message box through UI Automation and types with
//! SendInput. When Discord shows another conversation, opens the right one
//! through its quick switcher (Ctrl+K) first. The checks themselves live in
//! `discord_reply.rs`.

use super::{
    Placement, Target, is_blank, matches_target, switcher_query, switcher_result_matches, target,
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

/// Whether Discord shows the conversation now; the message box when it does.
fn shown(
    automation: &IUIAutomation,
    window: HWND,
    target: &Target,
) -> Option<(IUIAutomationElement, String)> {
    let editor = composer(automation, window)?;
    let label = name(&editor);
    let placement = match target {
        Target::Channel { .. } => placement(automation, window),
        Target::DirectMessage(_) => Placement::default(),
    };
    matches_target(target, &label, &window_title(window), &placement).then_some((editor, label))
}

fn focused(automation: &IUIAutomation) -> Option<IUIAutomationElement> {
    unsafe { automation.GetFocusedElement() }.ok()
}

fn automation_id(element: &IUIAutomationElement) -> String {
    unsafe { element.CurrentAutomationId() }
        .map(|s| s.to_string())
        .unwrap_or_default()
}

/// Opens the quick switcher and waits for its search field to take the keyboard.
fn open_switcher(automation: &IUIAutomation, window: HWND) -> Result<(), String> {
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
            if focused(automation).and_then(|element| unsafe { element.CurrentControlType() }.ok())
                == Some(UIA_ComboBoxControlTypeId)
            {
                return Ok(());
            }
        }
    }
    Err("wrongChat".into())
}

/// The switcher's results once they stop changing: (automation id, label).
fn switcher_results(automation: &IUIAutomation, window: HWND) -> Vec<(String, String)> {
    let Ok(root) = (unsafe { automation.ElementFromHandle(window) }) else {
        return Vec::new();
    };
    let read = || {
        of_type(automation, &root, UIA_ListItemControlTypeId.0)
            .into_iter()
            .filter_map(|item| {
                let id = automation_id(&item);
                (id.starts_with("quick-switcher-") && id.contains("-item-"))
                    .then(|| (id, name(&item)))
            })
            .collect::<Vec<_>>()
    };
    let deadline = Instant::now() + Duration::from_millis(2500);
    let mut last = Vec::new();
    while Instant::now() < deadline {
        thread::sleep(Duration::from_millis(200));
        let now = read();
        if !now.is_empty() && now == last {
            return now;
        }
        last = now;
    }
    last
}

/// Opens the conversation through the quick switcher: types `#name` or `@name`,
/// then tries each result that names it, the one on the notification's server
/// first, until Discord shows a conversation that passes `matches_target`.
fn open_conversation(
    automation: &IUIAutomation,
    window: HWND,
    target: &Target,
) -> Result<(IUIAutomationElement, String), String> {
    let query = switcher_query(target);
    let mut tried = Vec::new();
    for _ in 0..MAX_CANDIDATES {
        open_switcher(automation, window)?;
        type_text(window, &query)?;
        let results = switcher_results(automation, window);
        let mut candidates: Vec<_> = results
            .iter()
            .filter(|(id, _)| !tried.contains(id))
            .filter_map(|(id, label)| {
                switcher_result_matches(target, label).map(|same_server| (!same_server, id))
            })
            .collect();
        candidates.sort_by_key(|(other_server, _)| *other_server);
        let Some((_, wanted)) = candidates.first() else {
            let _ = press(window, &tap(VK_ESCAPE));
            return Err("wrongChat".into());
        };
        let wanted = (*wanted).clone();
        tried.push(wanted.clone());
        // Walk the highlight down to the result, reading it before Enter.
        let mut reached = false;
        for _ in 0..=results.len() {
            if focused(automation).is_some_and(|element| automation_id(&element) == wanted) {
                reached = true;
                break;
            }
            press(window, &tap(VK_DOWN))?;
            thread::sleep(Duration::from_millis(60));
        }
        if !reached {
            let _ = press(window, &tap(VK_ESCAPE));
            return Err("wrongChat".into());
        }
        press(window, &tap(VK_RETURN))?;
        let deadline = Instant::now() + Duration::from_millis(3000);
        while Instant::now() < deadline {
            thread::sleep(Duration::from_millis(150));
            if let Some(found) = shown(automation, window, target) {
                return Ok(found);
            }
        }
    }
    Err("wrongChat".into())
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
    let (editor, editor_name) = match current {
        Some(found) => found,
        None => open_conversation(&automation, window, &target)?,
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
                if super::shown(&automation, window, &target).is_none() {
                    super::open_conversation(&automation, window, &target).unwrap();
                }
            }
        }
    }
}
