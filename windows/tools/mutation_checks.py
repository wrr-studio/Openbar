#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check that the Windows and Linux app's tests catch the session mistakes
that matter most.

Each mutation puts one such mistake into the Rust sources: an answer from the
island that tells the agent the opposite, a hooks installer that loses the
person's own settings, a socket that lets another user in. The named test must
then fail; a build error or a different failure doesn't count. Every file is
put back afterwards, also when the run stops halfway.

Run from anywhere, with the frontend built (`bun run build` in windows/):

    python3 windows/tools/mutation_checks.py

The Linux-only check is skipped on other systems. Tests/mutation_checks.py
--sessions is the same set for the Mac app.
"""
from pathlib import Path
import signal
import subprocess
import sys

CRATE = Path(__file__).resolve().parents[1] / "src-tauri"

# (what goes wrong, file, text, replacement, the test that must fail, Linux only)
MUTATIONS = [
    ("Deny from the island tells Claude Code to go ahead", "src/sessions/hook_message.rs",
     '            json!({"behavior": "deny", "message": message})',
     '            json!({"behavior": "allow", "message": message})',
     "sessions::hook_message::tests::messages", False),
    ("Install Hooks replaces the person's own hooks", "src/hooks/installer.rs",
     "        let mut list = groups(hooks, event);",
     "        let mut list: Vec<Value> = Vec::new();",
     "hooks::installer::tests::installs_every_event_beside_the_persons_own_hooks", False),
    ("Remove Hooks takes the person's own hooks too", "src/hooks/installer.rs",
     "                            .is_some_and(|c| c.contains(marker))",
     "                            .is_some()",
     "hooks::installer::tests::removing_takes_only_this_apps_entries_and_empty_groups", False),
    ("a settings file that isn't JSON is written over", "src/hooks/installer.rs",
     "        _ => Err(Failure::Unreadable),\n    }\n}\n\n/// Keys sorted",
     "        _ => Ok(json!({})),\n    }\n}\n\n/// Keys sorted",
     "hooks::installer::tests::a_broken_file_is_left_alone", False),
    ("a safe command chained to another runs unasked", "src/sessions/safe_commands.rs",
     "    if script.contains(JOINERS) {\n        return false;\n    }\n", "",
     "sessions::safe_commands::tests::shared_cases", False),
    ("sudo reads as a safe command", "src/sessions/risk.rs",
     '    "sudo",\n', "",
     "sessions::risk::tests::shared_cases", False),
    # openbar notify / ask (#410)
    ("a remote host's or a container's hook may notify or ask", "src/hooks/transport.rs",
     "        matches!(self.stream, HookStream::Local(_))", "        true",
     "hooks::transport::tests::only_a_local_connection_counts_as_local", False),
    ("a hidden folder's question shows in the island", "src/external/island.rs",
     "                if hidden {", "                if false {",
     "external::island::tests::hidden_and_muted_folders", False),
    ("a question takes an answer that isn't one of its choices", "src/external/island.rs",
     "!held.request.options.iter().any(|o| o == choice)", "false",
     "external::island::tests::a_question_waits_for_its_answer", False),
    ("a runaway loop floods the island", "src/external/protocol.rs",
     "        if times.len() >= RATE_LIMIT || total >= GLOBAL_RATE_LIMIT {", "        if false {",
     "external::protocol::tests::ten_requests_a_minute_per_source", False),
    # #497: a model the phone types into Claude Code is a plain word, never
    # anything a terminal would run.
    ("a typed model takes any text", "src/sessions/background.rs",
     '            .all(|c| c.is_ascii_alphanumeric() || "-._[]:@".contains(c))',
     "            .all(|_| true)",
     "sessions::background::tests::the_phone_types_claude_codes_own_model_commands", False),
    # #497: the hint about pictures goes with the phone's prompt once, never
    # with a later one the person typed at the computer.
    ("the hint about pictures goes with every matching prompt", "src/sessions/phone_hint.rs",
     "        self.notes.remove(index);\n        true\n", "        true\n",
     "sessions::phone_hint::tests::the_phones_prompt_gets_the_hint_once_within_a_minute", False),
    # #497: a file the agent links never goes from a hidden folder, and /diff
    # never touches the checkout's own index.
    ("a hidden file goes to the phone", "src/phone/files.rs",
     "    if parts.iter().any(|p| p.starts_with('.')) {", "    if false {",
     "phone::files::tests::rules_as_the_mac_has_them", False),
    ("/diff writes the checkout's own index", "src/phone/diff.rs",
     '            ("GIT_INDEX_FILE", copy.as_str()),\n            ("GIT_LITERAL_PATHSPECS", "1"),',
     '            ("GIT_LITERAL_PATHSPECS", "1"),',
     "phone::diff::tests::real_checkouts", False),
    ("/diff sends a new .env", "src/phone/diff.rs",
     ".filter(|p| !super::files::is_private(p))", ".filter(|_| true)",
     "phone::diff::tests::real_checkouts", False),
    ("the hook socket lets in another user's process", "src/linux/hooks.rs",
     "    peer.is_none_or(|uid| uid == own)", "    peer.is_none_or(|_| true)",
     "linux::hooks::tests::only_this_users_hooks_are_let_in", True),
]


def test(name=None):
    command = ["cargo", "test", "--locked", "--lib", "--quiet"]
    if name:
        command += ["--", "--exact", name]
    try:
        run = subprocess.run(command, cwd=CRATE, capture_output=True, text=True, timeout=900)
    except subprocess.TimeoutExpired:
        sys.exit(f"cargo test took over 15 minutes; this is not a detected regression ({name or 'baseline'})")
    return run.returncode, run.stdout + run.stderr


def in_checkout(text, source):
    """The fixture's text with the line endings of the file it goes into: a
    Windows checkout has CRLF, and a fixture spanning lines would never match."""
    return text.replace("\n", "\r\n") if "\r\n" in source else text


def main():
    # A job's timeout or a closed terminal ends the run like Ctrl-C does, so the
    # `finally` below still puts the mutated file back. Windows has no SIGHUP.
    for stop in (signal.SIGTERM, getattr(signal, "SIGHUP", None)):
        if stop is not None:
            signal.signal(stop, lambda number, frame: sys.exit(128 + number))
    selected = [m for m in MUTATIONS if not m[5] or sys.platform.startswith("linux")]
    for name, relative, before, after, _, _ in selected:
        source = (CRATE / relative).read_bytes().decode()
        if source.count(in_checkout(before, source)) != 1:
            sys.exit(f"Mutation fixture needs updating: {name}")
    print("Checking the unmodified baseline…", flush=True)
    status, output = test()
    if status != 0:
        sys.exit("Baseline failed:\n" + output[-12000:])
    for name, relative, before, after, expected, _ in selected:
        path = CRATE / relative
        # Bytes, so a checkout's line endings come back exactly as they were.
        original = path.read_bytes()
        print(f"Checking: {name}…", flush=True)
        try:
            source = original.decode()
            path.write_bytes(source.replace(in_checkout(before, source), in_checkout(after, source)).encode())
            status, output = test(expected)
        finally:
            path.write_bytes(original)
        if "error: could not compile" in output:
            sys.exit(f"Mutation doesn't build, so it proves nothing: {name}\n{output[-6000:]}")
        if status == 0 or f"{expected}" not in output or "FAILED" not in output:
            sys.exit(f"Not caught by {expected}: {name}\n{output[-6000:]}")
        print(f"DETECTED: {name}", flush=True)
    print(f"MUTATION CHECKS OK ({len(selected)} regressions detected)", flush=True)


if __name__ == "__main__":
    main()
