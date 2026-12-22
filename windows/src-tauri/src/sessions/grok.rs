// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

//! What Grok CLI's hooks tell of its own tools (#602): the questions it asks,
//! answered with the keys of its question card, its to-do list and whether
//! it runs without asking. Checked against grok 1.0.116.

use std::collections::BTreeMap;

use serde_json::{Map, Value};

use super::hook_message::Decision;
use super::models::{Permission, Question, TaskProgress};
use super::qwen::Step;
use crate::hosts::Key;

pub const QUESTION_TOOL: &str = "ask_user_question";
pub const TODO_TOOL: &str = "todo_write";

/// Whether a hook's `permissionMode` is Grok's always-approve. Its auto mode
/// is not: that one asks when its reviewer holds back.
pub fn is_auto(mode: Option<&str>) -> bool {
    mode == Some("bypassPermissions")
}

/// The whole list after a `todo_write`, from the result its `PostToolUse`
/// carries: the call itself may name only what changed.
pub fn tasks(result: Option<&Value>, previews: bool) -> Option<TaskProgress> {
    let updated = result?.get("TodosUpdated")?.as_object()?;
    super::transcript::todo_list(updated, previews)
}

/// The keys that answer Grok's question card. A choice's number picks it:
/// alone it moves on to the next question, or sends the answers after the
/// last one; of a multiple choice it ticks it, and Return moves on. `z`
/// starts a typed answer, which Return sends. `X` skips the card, and Grok
/// goes on without an answer.
pub fn question_keys(decision: &Decision, questions: &[Question]) -> Option<Vec<Step>> {
    match decision {
        Decision::Deny => Some(vec![Step::Key(Key::Letter('X'))]),
        Decision::Answer(answers) => answer_keys(answers, questions),
        _ => None,
    }
}

fn answer_keys(
    answers: &BTreeMap<String, Vec<String>>,
    questions: &[Question],
) -> Option<Vec<Step>> {
    if questions.is_empty() {
        return None;
    }
    let mut steps = Vec::new();
    for (index, question) in questions.iter().enumerate() {
        if index > 0 {
            // The card opens the next question.
            steps.push(Step::Wait(300));
        }
        let given = answers.get(&question.question).or_else(|| {
            (questions.len() == 1 && answers.len() == 1)
                .then(|| answers.values().next())
                .flatten()
        })?;
        let picked: Vec<&String> = given.iter().filter(|a| !a.trim().is_empty()).collect();
        let number = |label: &str| {
            question
                .options
                .iter()
                .position(|o| o.label == label)
                .filter(|i| *i < 9)
                .map(|i| Key::Digit(i as u8 + 1))
        };
        // What the person wrote, on the row under the choices.
        let typed = |text: &str| {
            [
                Step::Key(Key::Letter('z')),
                Step::Wait(200),
                Step::Text(text.to_owned()),
            ]
        };
        // A tenth choice has no number.
        let listed = |label: &str| question.options.iter().any(|o| o.label == label);
        if question.multi_select {
            let (picks, own): (Vec<&String>, Vec<&String>) =
                picked.into_iter().partition(|label| listed(label));
            let mut ticks: Vec<u8> = Vec::new();
            for label in picks {
                let Some(Key::Digit(n)) = number(label) else {
                    return None;
                };
                if !ticks.contains(&n) {
                    ticks.push(n);
                }
            }
            ticks.sort_unstable();
            let ticked = !ticks.is_empty();
            steps.extend(ticks.into_iter().map(|n| Step::Key(Key::Digit(n))));
            match own[..] {
                [] if ticked => steps.push(Step::Key(Key::Enter)),
                // Beside the ticks, if any; its return sends both.
                [text] => steps.extend(typed(text)),
                _ => return None,
            }
        } else {
            let [label] = picked[..] else { return None };
            if let Some(key) = number(label) {
                steps.push(Step::Key(key));
            } else if listed(label) {
                return None;
            } else {
                steps.extend(typed(label));
            }
        }
    }
    Some(steps)
}

/// The card for a question its `PreToolUse` names; None when one can't be
/// read, so it is answered in Grok.
pub fn question(call: &str, input: &Map<String, Value>, at: f64) -> Option<Permission> {
    super::kimi::question(call, input, at)
}

/// Whether a command ended badly: Grok says a tool failed only when it could
/// not run it, so a command's own exit code tells the rest.
pub fn command_failed(result: Option<&Value>) -> bool {
    let Some(result) = result else {
        return false;
    };
    result
        .get("exit_code")
        .and_then(Value::as_i64)
        .is_some_and(|code| code != 0)
        || result.get("timed_out").and_then(Value::as_bool) == Some(true)
        || result.get("signal").is_some_and(|signal| !signal.is_null())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn asked(input: Value) -> Permission {
        question("call_1", input.as_object().unwrap(), 0.0).unwrap()
    }

    fn two() -> Vec<Question> {
        asked(json!({ "questions": [
            { "question": "Which rounding?", "options": [
                { "label": "Per line", "description": "a" }, { "label": "Per cart" }] },
            { "question": "Which tests?", "multiSelect": true, "options": [
                { "label": "Unit" }, { "label": "E2E" }, { "label": "Lint" }] },
        ] }))
        .questions
    }

    fn answer(pairs: &[(&str, &[&str])]) -> Decision {
        Decision::Answer(
            pairs
                .iter()
                .map(|(q, a)| ((*q).to_owned(), a.iter().map(|x| (*x).to_owned()).collect()))
                .collect(),
        )
    }

    #[test]
    fn a_question_takes_its_numbers() {
        let questions = two();
        assert!(!questions[0].multi_select && questions[1].multi_select);
        let keys = |d: Decision| question_keys(&d, &questions);
        assert_eq!(
            keys(answer(&[
                ("Which rounding?", &["Per cart"]),
                ("Which tests?", &["Lint", "Unit", "Lint"]),
            ])),
            Some(vec![
                Step::Key(Key::Digit(2)),
                Step::Wait(300),
                Step::Key(Key::Digit(1)),
                Step::Key(Key::Digit(3)),
                Step::Key(Key::Enter),
            ])
        );
        assert_eq!(
            keys(Decision::Deny),
            Some(vec![Step::Key(Key::Letter('X'))])
        );
        assert_eq!(keys(Decision::Allow), None, "a question is never allowed");
        // One left unanswered, or two answers to a single choice.
        assert_eq!(keys(answer(&[("Which rounding?", &["Per cart"])])), None);
        assert_eq!(
            keys(answer(&[
                ("Which rounding?", &["Per cart", "Per line"]),
                ("Which tests?", &["Unit"]),
            ])),
            None
        );
    }

    #[test]
    fn a_typed_answer_goes_on_the_free_text_row() {
        let questions = &two()[..1];
        assert_eq!(
            question_keys(&answer(&[("Which rounding?", &["Half up"])]), questions),
            Some(vec![
                Step::Key(Key::Letter('z')),
                Step::Wait(200),
                Step::Text("Half up".into()),
            ])
        );
        // A multiple choice takes one too, alone or beside its ticks.
        let tests = &two()[1..];
        let typed = [
            Step::Key(Key::Letter('z')),
            Step::Wait(200),
            Step::Text("Smoke".into()),
        ];
        assert_eq!(
            question_keys(&answer(&[("Which tests?", &["Smoke"])]), tests),
            Some(typed.to_vec())
        );
        let mut both = vec![Step::Key(Key::Digit(1)), Step::Key(Key::Digit(3))];
        both.extend(typed);
        assert_eq!(
            question_keys(
                &answer(&[("Which tests?", &["Unit", "Lint", "Smoke"])]),
                tests
            ),
            Some(both)
        );
        for none in [&["Smoke", "Load"][..], &[" "], &[]] {
            assert_eq!(
                question_keys(&answer(&[("Which tests?", none)]), tests),
                None
            );
        }
        let many: Vec<Value> = (1..=10)
            .map(|n| json!({ "label": format!("Choice {n}") }))
            .collect();
        let many = asked(json!({ "questions": [{ "question": "Which?", "options": many }] }));
        assert_eq!(
            question_keys(&answer(&[("Which?", &["Choice 10"])]), &many.questions),
            None
        );
        assert!(question_keys(&answer(&[("Which?", &["Choice 9"])]), &many.questions).is_some());
    }

    #[test]
    fn the_to_do_list_is_the_one_the_result_carries() {
        let result = json!({ "type": "Todo", "TodosUpdated": { "todos": [
            { "content": "Read the cart", "status": "completed", "priority": "medium" },
            { "content": "Round per line", "status": "in_progress" },
            { "content": "Run the tests", "status": "pending" },
        ] } });
        let shown = tasks(Some(&result), true).unwrap();
        assert_eq!((shown.done, shown.total), (1, 3));
        assert_eq!(shown.current.as_deref(), Some("Round per line"));
        assert!(tasks(Some(&result), false).unwrap().current.is_none());
        assert_eq!(
            tasks(Some(&json!({ "TodosUpdated": { "todos": [] } })), true)
                .unwrap()
                .total,
            0,
            "an emptied list clears the one before"
        );
        assert!(tasks(Some(&json!("truncated")), true).is_none() && tasks(None, true).is_none());
    }

    #[test]
    fn only_always_approve_runs_without_asking() {
        assert!(is_auto(Some("bypassPermissions")));
        for mode in [None, Some("auto"), Some("default"), Some("plan")] {
            assert!(!is_auto(mode), "{mode:?}");
        }
    }

    #[test]
    fn a_command_that_exits_badly_has_failed() {
        let ended = |code: Value, timed_out: bool, signal: Value| {
            command_failed(Some(&json!({
                "type": "Bash", "exit_code": code, "timed_out": timed_out, "signal": signal,
            })))
        };
        assert!(!ended(json!(0), false, Value::Null));
        assert!(ended(json!(1), false, Value::Null));
        assert!(ended(Value::Null, true, Value::Null));
        assert!(ended(Value::Null, false, json!("SIGKILL")));
        assert!(!ended(Value::Null, false, Value::Null));
        assert!(!command_failed(Some(&json!({ "type": "Read" }))));
        assert!(!command_failed(None));
    }
}
