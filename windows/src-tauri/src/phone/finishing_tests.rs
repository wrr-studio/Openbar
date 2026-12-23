// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

// The steps of finishing a session's work on the phone (#618). Included in
// bridge.rs's tests, whose stand-in Telegram and host they use.

use super::*;
use crate::sessions::finish::{CheckState, File, Host as Remote, Look, Pr, Problem, Status, Step};

fn work(step: Step) -> Status {
    Status {
        step,
        branch: Some("feat/x".into()),
        needs_branch: false,
        branch_idea: None,
        head: "a".into(),
        files: vec![File::sample("a.txt", true), File::sample("b.txt", false)],
        file_count: 2,
        left_out: 0,
        ahead: 1,
        unpushed: 1,
        host: Remote::Github,
        follows: true,
        has_page: true,
        merging: false,
        limited: false,
        worktree: true,
        pr: None,
    }
}

fn open(checks: &[(&str, CheckState)]) -> Status {
    Status {
        files: Vec::new(),
        file_count: 0,
        unpushed: 0,
        pr: Some(Pr::sample(checks)),
        ..work(Step::Open)
    }
}

fn merged() -> Status {
    Status {
        step: Step::Merged,
        ..open(&[])
    }
}

/// Waits for what a step's own thread does, sending what it leaves to send.
fn until(bridge: &Bridge, what: &str, done: impl Fn() -> bool) {
    for _ in 0..400 {
        flush(bridge);
        if done() {
            return;
        }
        thread::sleep(Duration::from_millis(10));
    }
    panic!("never happened: {what}");
}

fn texts(transport: &FakeTransport) -> Vec<String> {
    sent_messages(transport)
        .iter()
        .map(|m| m["text"].as_str().unwrap_or("").to_owned())
        .collect()
}

fn titles(transport: &FakeTransport) -> Vec<String> {
    let last = sent_messages(transport).pop().unwrap();
    last["reply_markup"]["inline_keyboard"]
        .as_array()
        .unwrap()
        .iter()
        .flat_map(|row| row.as_array().unwrap().clone())
        .map(|b| b["text"].as_str().unwrap().to_owned())
        .collect()
}

fn says(bridge: &Bridge, transport: &FakeTransport, words: &str) {
    until(bridge, words, || {
        texts(transport).last().is_some_and(|t| t.contains(words))
    });
}

/// A session whose turn just ended with its work at `status`, told on the phone.
fn ended(status: Status, first: &str) -> (Arc<Bridge>, Arc<FakeTransport>, Arc<FakeHost>, Session) {
    let (bridge, transport, host) = threaded(false);
    *host.work.lock().unwrap() = Some(status);
    let mut s = working("s1", "Dark mode");
    bridge.publish(&[s.clone()]);
    bridge.sync();
    s.phase = crate::sessions::models::SessionPhase::Finished;
    s.turn_ended_at = Some(1000.0);
    s.turn_completed = true;
    bridge.publish(&[s.clone()]);
    bridge.sync();
    says(&bridge, &transport, first);
    (bridge, transport, host, s)
}

/// The buttons went from this many messages.
fn bared(transport: &FakeTransport) -> usize {
    calls(transport, "editMessageReplyMarkup")
        .iter()
        .filter(|c| c["reply_markup"]["inline_keyboard"] == json!([]))
        .count()
}

#[test]
fn a_commit_shows_its_message_and_files_first_and_opens_the_draft() {
    let (bridge, transport, host, _) = ended(work(Step::Commit), "are not committed");
    assert_eq!(
        titles(&transport),
        ["See changes", "Commit", "Commit and open PR"]
    );
    tap(&bridge, 555, "Commit and open PR", &transport);
    says(&bridge, &transport, "Commit 1 file with this message?");
    let asked = texts(&transport).pop().unwrap();
    assert!(asked.contains("<pre>Dark mode</pre>") && asked.contains("• a.txt"));
    assert!(!asked.contains("b.txt") && asked.contains("1 file the session didn’t change"));
    assert!(host.taken.lock().unwrap().is_empty(), "nothing yet");
    host.next_work.lock().unwrap().extend([
        Ok(Some(work(Step::OpenPr))),
        Ok(Some(open(&[("Tests", CheckState::Running)]))),
    ]);
    tap(&bridge, 555, "Commit and open PR", &transport);
    says(&bridge, &transport, "is open. Checks are running.");
    assert_eq!(
        *host.taken.lock().unwrap(),
        [r#"commit a ["a.txt"] Dark mode None"#, "open b"]
    );
    assert!(texts(&transport).iter().any(|t| t == "Committed 1 file."));
    until(&bridge, "both used buttons go", || bared(&transport) == 2);
}

#[test]
fn a_button_works_once_and_only_for_the_linked_person() {
    let (bridge, transport, host, _) = ended(merged(), "is merged. Remove the worktree");
    tap(&bridge, 777, "Keep", &transport);
    thread::sleep(Duration::from_millis(60));
    assert!(host.taken.lock().unwrap().is_empty());
    // The last message changes to the answer, so the buttons are read before.
    let asked = sent_messages(&transport).pop().unwrap();
    let buttons = asked["reply_markup"]["inline_keyboard"][0].clone();
    let press = |at: usize| {
        bridge.handle(
            &json!({"update_id": 1, "callback_query": {"id": "q", "from": {"id": 555},
            "message": {"message_id": 101, "chat": {"id": 555, "type": "private"}},
            "data": buttons[at]["callback_data"]}}),
        );
    };
    assert_eq!(titles(&transport), ["Keep", "Clean up"]);
    press(0);
    press(1);
    press(0);
    says(&bridge, &transport, "Kept.");
    thread::sleep(Duration::from_millis(60));
    assert_eq!(*host.taken.lock().unwrap(), ["keep a"]);
}

#[test]
fn running_checks_are_followed_and_a_failure_goes_to_the_agent() {
    let (bridge, transport, host, _) = ended(
        open(&[("Tests", CheckState::Running)]),
        "Checks are running.",
    );
    let looks = || host.looks.lock().unwrap().len();
    let before = looks();
    bridge.sync();
    thread::sleep(Duration::from_millis(60));
    assert_eq!(looks(), before, "not before 30 seconds passed");
    *host.later.lock().unwrap() = 32.0;
    bridge.sync();
    until(&bridge, "it looks again", || looks() == before + 1);
    thread::sleep(Duration::from_millis(60));
    *host.work.lock().unwrap() = Some(open(&[("Tests", CheckState::Failed)]));
    *host.later.lock().unwrap() = 64.0;
    bridge.sync();
    says(&bridge, &transport, "Tests failed on");
    let agent = messages::agent_name(Provider::Claude);
    let fix = format!("Let {agent} fix it");
    assert_eq!(titles(&transport), ["Show log".to_owned(), fix.clone()]);
    tap(&bridge, 555, &fix, &transport);
    says(&bridge, &transport, "Send this to the agent?");
    let shown = texts(&transport).pop().unwrap();
    assert!(shown.contains("ThemeTests: 1 &lt;of&gt; 48"));
    assert!(host.replied.lock().unwrap().is_empty(), "shown first");
    tap(&bridge, 555, "Send", &transport);
    until(&bridge, "it goes", || {
        !host.replied.lock().unwrap().is_empty()
    });
    let replied = host.replied.lock().unwrap().clone();
    assert!(replied[0].1.contains("The check “Tests” failed"));
    assert!(replied[0].1.ends_with("ThemeTests: 1 <of> 48"));
}

#[test]
fn code_stays_home_when_it_should() {
    let (bridge, transport, host, _) =
        ended(open(&[("Tests", CheckState::Failed)]), "Tests failed on");
    bridge.state.lock().unwrap().settings.hide_code = true;
    tap(&bridge, 555, "Show log", &transport);
    says(&bridge, &transport, super::super::super::diff::HIDDEN);
    assert!(!texts(&transport).iter().any(|t| t.contains("ThemeTests")));
    assert!(host.taken.lock().unwrap().is_empty(), "not even read");
    let hidden = |status: &Status| {
        let (text, rows) =
            super::super::finishing::step_message(status, "Claude", true, true).unwrap();
        let titles: Vec<String> = rows.into_iter().flatten().map(|b| b.title).collect();
        (text, titles)
    };
    let (text, buttons) = hidden(&work(Step::Commit));
    assert!(!text.contains("a.txt"));
    assert_eq!(buttons, ["Commit", "Commit and open PR"]);
    assert_eq!(
        hidden(&open(&[("Tests", CheckState::Failed)])).1,
        ["Let Claude fix it"]
    );
}

#[test]
fn clean_up_asks_and_says_when_it_is_too_early() {
    let (bridge, transport, host, _) =
        ended(open(&[("Tests", CheckState::Passed)]), "All checks passed");
    assert_eq!(titles(&transport), ["Clean up"]);
    tap(&bridge, 555, "Clean up", &transport);
    says(&bridge, &transport, "isn’t merged yet");
    assert_eq!(host.looks.lock().unwrap().last(), Some(&Look::Fresh));
    *host.work.lock().unwrap() = Some(merged());
    tap(&bridge, 555, "Clean up", &transport);
    says(&bridge, &transport, "Remove the worktree and its branch?");
    assert!(host.taken.lock().unwrap().is_empty(), "it asks first");
    host.next_work
        .lock()
        .unwrap()
        .push_back(Err(Problem::Unsaved));
    tap(&bridge, 555, "Clean up", &transport);
    says(&bridge, &transport, "unsaved changes. Remove it anyway?");
    tap(&bridge, 555, "Remove anyway", &transport);
    says(&bridge, &transport, "All done.");
    assert_eq!(
        *host.taken.lock().unwrap(),
        ["clean a false", "clean a true"]
    );
}

#[test]
fn a_step_taken_on_the_computer_takes_the_buttons_away() {
    let (bridge, transport, host, mut s) = ended(work(Step::Commit), "are not committed");
    let count = sent_messages(&transport).len();
    // The same step still: nothing changes.
    bridge.finish_changed();
    thread::sleep(Duration::from_millis(60));
    flush(&bridge);
    assert_eq!(bared(&transport), 0);
    *host.work.lock().unwrap() = Some(work(Step::OpenPr));
    bridge.finish_changed();
    until(&bridge, "the buttons go", || bared(&transport) == 1);
    assert_eq!(
        sent_messages(&transport).len(),
        count,
        "and nothing is said"
    );
    tap(&bridge, 555, "Commit", &transport);
    thread::sleep(Duration::from_millis(60));
    assert!(host.taken.lock().unwrap().is_empty());

    // Nor do they stay once the agent works again.
    *host.work.lock().unwrap() = Some(work(Step::Commit));
    s.turn_started = Some(1001.0);
    s.turn_ended_at = Some(1002.0);
    bridge.publish(&[s.clone()]);
    bridge.sync();
    until(&bridge, "the next end asks again", || {
        sent_messages(&transport).len() > count + 1
    });
    s.phase = crate::sessions::models::SessionPhase::Generating;
    bridge.publish(&[s]);
    bridge.sync();
    until(&bridge, "gone with the next turn", || {
        bared(&transport) == 2
    });
}

#[test]
fn what_went_wrong_is_told_in_the_thread() {
    let (bridge, transport, host, _) = ended(work(Step::OpenPr), "is not in a PR");
    host.next_work
        .lock()
        .unwrap()
        .push_back(Err(Problem::Rejected));
    tap(&bridge, 555, "Open draft PR", &transport);
    says(&bridge, &transport, "is not in a PR");
    until(&bridge, "why it failed", || {
        texts(&transport).iter().any(|t| t.contains("rejected"))
    });
    until(&bridge, "and the step is offered again", || {
        titles(&transport) == ["Open draft PR"]
    });
}

/// The computer asks for the branch's name; the phone makes one, so it says so.
#[test]
fn a_new_branch_is_told_before_it_is_made() {
    let on_main = Status {
        branch: Some("main".into()),
        needs_branch: true,
        branch_idea: Some("dark-mode".into()),
        ..work(Step::OpenPr)
    };
    let (_, transport, _, _) = ended(on_main, "not in a PR");
    let told = texts(&transport).pop().unwrap();
    assert!(told.contains("dark-mode"), "{told}");
}
