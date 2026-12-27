// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

//! The request for a last line (#658), for every agent but Claude Code and
//! Codex: which hook takes words for the model, in what form each agent reads
//! them, and whether a person sits at the agent. Copilot CLI and Cursor take
//! them only as a session starts. A plugin of the island's own asks for the
//! line itself, with a `line` event. Kept in step with
//! SessionSentenceAgents.swift; Tests/Fixtures/session-sentence-agents.json is
//! read by both.

use serde_json::{Map, Value, json};

use super::sentence::{REQUEST, takes_request};

/// How an agent takes words for its model from a hook.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Form {
    /// Claude Code's `hookSpecificOutput`, naming this hook.
    Claude(&'static str),
    /// Vibe's, the same in snake case.
    Vibe,
    /// What the hook prints, as it is.
    Plain,
    /// One field holding the words.
    Field(&'static str),
    /// A step of Google Antigravity's conversation.
    Step,
}

/// A prompt that takes the request, if a person sits at the agent.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Ask {
    form: Form,
    /// The agent's arguments as its plugin gave them, when it runs inside it.
    args: Option<Vec<String>>,
    /// The agent said itself that a person sits there: Hermes, whose terminal
    /// UI and app run their hooks in a gateway of their own.
    sits: bool,
    /// Codex's `-p` picks a profile.
    profiles: bool,
    /// The session's id as a plugin gives it, whose event is none of a
    /// session's own.
    pub session: Option<String>,
}

/// What an envelope asks the island for, when it is one that takes the request.
pub fn read(payload: &[u8]) -> Option<Ask> {
    let json: Value = serde_json::from_slice(payload).ok()?;
    let agent = json.get("openbar")?.as_str()?;
    let hook = json.get("hook").and_then(Value::as_str).unwrap_or("");
    let event = json.get("event")?.as_object()?;
    let text = |key: &str| event.get(key).and_then(Value::as_str);
    let mut sits = false;
    let (form, prompt) = match (agent, hook) {
        ("gemini", "BeforeAgent") => (Form::Claude("BeforeAgent"), text("prompt")),
        (
            "qwen" | "kimi" | "droid" | "devin" | "qoder" | "codebuddy" | "zcode" | "minimax"
            | "traecli" | "codex",
            "UserPromptSubmit",
        ) => (Form::Claude("UserPromptSubmit"), words(event.get("prompt"))),
        ("kiro", "UserPromptSubmit") => (Form::Plain, text("prompt")),
        ("vibe", "pre_agent") => (Form::Vibe, text("prompt")),
        ("hermes", "pre_llm_call") => {
            let extra = event.get("extra").and_then(Value::as_object);
            let field = |key: &str| extra.and_then(|e| e.get(key)).and_then(Value::as_str);
            match field("platform") {
                Some("tui" | "desktop") => sits = true,
                Some("cli") => {}
                // A chat it answers, an editor's session or a scheduled run.
                _ => return None,
            }
            (Form::Field("context"), field("user_message"))
        }
        // The first call of a turn: the rest go on with the same words.
        ("antigravity", "PreInvocation")
            if event.get("invocationNum").and_then(Value::as_i64) == Some(0) =>
        {
            (Form::Step, text("lastUserInput"))
        }
        ("copilot", "sessionStart") => (Form::Field("additionalContext"), text("initialPrompt")),
        ("cursor", "sessionStart")
            if event.get("is_background_agent").and_then(Value::as_bool) != Some(true) =>
        {
            (Form::Field("additional_context"), None)
        }
        (
            "pi" | "ohmypi" | "opencode" | "kilo" | "mimo" | "amp" | "openclaw" | "deepseek"
            | "commandcode",
            "",
        ) if text("kind") == Some("line") => (Form::Field("line"), text("text")),
        _ => return None,
    };
    // Only the main session's own reply is shown: Kimi names its agent, and a
    // Vibe subagent its session's.
    if text("agent_id").is_some_and(|id| !matches!(id, "" | "main"))
        || text("parent_session_id").is_some()
        || !prompt.is_none_or(takes_request)
    {
        return None;
    }
    Some(Ask {
        form,
        args: arguments(event),
        sits,
        profiles: agent == "codex",
        session: text("session").map(str::to_owned),
    })
}

/// A prompt's words: as they are, or the first of the parts Kimi gives.
fn words(prompt: Option<&Value>) -> Option<&str> {
    let prompt = prompt?;
    prompt.as_str().or_else(|| {
        let mut parts = prompt.as_array()?.iter();
        parts.find_map(|part| part.get("text")?.as_str())
    })
}

fn arguments(event: &Map<String, Value>) -> Option<Vec<String>> {
    Some(
        event
            .get("args")?
            .as_array()?
            .iter()
            .map(|a| a.as_str().unwrap_or("").to_owned())
            .collect(),
    )
}

impl Ask {
    /// What the hook prints, or the plugin gets back: the request in the
    /// agent's own form, unless a person may not sit there. `args` reads the
    /// agent process's arguments.
    pub fn answer(&self, args: impl FnOnce() -> Vec<String>) -> Option<Vec<u8>> {
        if !self.sits {
            let args = self.args.clone().unwrap_or_else(args);
            if headless(&args, self.profiles) {
                return None;
            }
        }
        let body = match self.form {
            Form::Plain => return Some(REQUEST.as_bytes().to_vec()),
            Form::Claude(hook) => {
                json!({ "hookSpecificOutput": { "hookEventName": hook, "additionalContext": REQUEST } })
            }
            Form::Vibe => json!({ "hook_specific_output": { "additional_context": REQUEST } }),
            Form::Field(name) => json!({ name: REQUEST }),
            Form::Step => {
                json!({ "injectSteps": [{ "systemMessage": { "systemMessage": REQUEST } }] })
            }
        };
        serde_json::to_vec(&body).ok()
    }
}

/// Whether an agent may run with nobody at it: told to answer one prompt and
/// quit, to serve a program, or by a command line that can't be read (a
/// program that renames itself leaves blanks where its arguments were, which
/// `running::command_line` leaves out at a terminal). An extra line would
/// break whatever reads its output, so a doubt counts.
pub fn headless(args: &[String], profiles: bool) -> bool {
    const FLAGS: [&str; 14] = [
        "--print",
        "--prompt",
        "--execute",
        "--query",
        "--oneshot",
        "--no-interactive",
        "--non-interactive",
        "--headless",
        "--output-format",
        "--input-format",
        "--stream-json",
        "--json",
        "--mode",
        "--acp",
    ];
    const COMMANDS: [&str; 11] = [
        "exec", "e", "run", "serve", "server", "acp", "sdk", "mcp", "review", "daemon", "headless",
    ];
    if args.is_empty() || args.iter().any(String::is_empty) {
        return true;
    }
    let flagged = args.iter().skip(1).any(|arg| {
        let name = arg.split('=').next().unwrap_or(arg);
        if FLAGS.contains(&name) {
            return true;
        }
        // `-p`, `-x`, `-q` and `-z`, alone or among other letters.
        let Some(letters) = arg.strip_prefix('-') else {
            return false;
        };
        (1..=3).contains(&letters.len())
            && letters.bytes().all(|b| b.is_ascii_alphabetic())
            && letters
                .bytes()
                .any(|b| matches!(b, b'p' | b'x' | b'q' | b'z') && !(profiles && b == b'p'))
    });
    // The command comes first, after the script an interpreter runs and
    // maybe one option's value.
    flagged
        || args
            .iter()
            .skip(1)
            .filter(|a| !a.starts_with('-'))
            .take(3)
            .any(|a| COMMANDS.contains(&a.as_str()))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fixture() -> Value {
        serde_json::from_str(include_str!(
            "../../../../Tests/Fixtures/session-sentence-agents.json"
        ))
        .unwrap()
    }

    fn args(value: &Value) -> Vec<String> {
        value
            .as_array()
            .into_iter()
            .flatten()
            .map(|a| a.as_str().unwrap().to_owned())
            .collect()
    }

    #[test]
    fn each_agent_gets_the_request_in_its_own_form() {
        let fixture = fixture();
        let cases = fixture["cases"].as_array().unwrap();
        assert!(cases.len() > 30);
        for case in cases {
            let name = case["name"].as_str().unwrap();
            let payload = serde_json::to_vec(&case["payload"]).unwrap();
            let answer = read(&payload).and_then(|ask| ask.answer(|| args(&case["args"])));
            match &case["answer"] {
                Value::Null => assert_eq!(answer, None, "{name}"),
                // Printed as it is.
                Value::String(_) => {
                    assert_eq!(answer.as_deref(), Some(REQUEST.as_bytes()), "{name}")
                }
                form => {
                    let wanted: Value =
                        serde_json::from_str(&form.to_string().replace("REQUEST", REQUEST))
                            .unwrap();
                    let got: Value = serde_json::from_slice(&answer.expect(name)).unwrap();
                    assert_eq!(got, wanted, "{name}");
                }
            }
        }
    }

    #[test]
    fn a_plugin_that_asks_tells_nothing_else() {
        // The prompt went ahead in an event of its own: this one adds no
        // second, and a hook's prompt is still heard.
        let policy = super::super::models::ContentPolicy { previews: true };
        for case in fixture()["cases"].as_array().unwrap() {
            if case["answer"].is_null() {
                continue;
            }
            let name = case["name"].as_str().unwrap();
            let payload = serde_json::to_vec(&case["payload"]).unwrap();
            let tagged = case["payload"]["openbar"] == "codex";
            let decoded = super::super::hook_agents::decode(&payload, 1.0, policy);
            // A Codex hook names its folder, which this one leaves out.
            assert_eq!(decoded.is_some(), !tagged, "{name}");
            if let Some(decoded) = decoded
                && case["payload"]["event"]["kind"] == "line"
            {
                assert!(decoded.events.is_empty(), "{name}");
                let ask = read(&payload).unwrap();
                assert_eq!(
                    ask.session.as_deref(),
                    case["payload"]["event"]["session"].as_str(),
                    "{name}"
                );
            }
        }
    }

    #[test]
    fn a_run_nobody_sits_at_is_told_by_its_command_line() {
        for case in fixture()["headless"].as_array().unwrap() {
            let args = args(&case["args"]);
            assert_eq!(
                headless(&args, case["codex"].as_bool().unwrap_or(false)),
                case["headless"].as_bool().unwrap(),
                "{args:?}"
            );
        }
    }

    #[test]
    fn nothing_else_is_answered() {
        assert_eq!(read(b"not json"), None);
        assert_eq!(
            read(br#"{"hook_event_name":"UserPromptSubmit","session_id":"s","prompt":"go"}"#),
            None,
            "Claude Code's own hook is answered from its registry"
        );
    }
}
