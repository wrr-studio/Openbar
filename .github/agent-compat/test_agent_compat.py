# SPDX-License-Identifier: GPL-3.0-or-later
"""Tests for the nightly agent check's scripts (#407).

    python3 -m unittest discover -s .github/agent-compat -p "test_*.py"

Stdlib only, no network: lookups get stand-in fetchers, and the mock model
and the stand-in island are run for real on loopback and a temp socket.
"""
from __future__ import annotations

import contextlib
import io
import json
import os
import socket
import sys
import tempfile
import threading
import unittest
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import check  # noqa: E402
import hook_listener  # noqa: E402
import issues  # noqa: E402
import mock_model  # noqa: E402
import plan  # noqa: E402
import versions  # noqa: E402

REGISTRY = json.loads((HERE.parents[1] / "docs" / "agent-compat.json").read_text(encoding="utf-8"))
AGENT = {"id": "gemini", "name": "Gemini CLI", "level": 2}


class Versions(unittest.TestCase):
    def test_compares_like_releases_do(self):
        self.assertTrue(versions.is_newer("0.70.0", "0.66.0"))
        self.assertTrue(versions.is_newer("1.10.0", "1.9.9"), "numbers, not text")
        self.assertFalse(versions.is_newer("0.66.0", "0.66.0"))
        self.assertFalse(versions.is_newer("v2.1.3", "2.1.3"), "a leading v is the same version")
        self.assertTrue(versions.is_newer("2.1", "2.0.9"))
        self.assertFalse(versions.is_newer("2.1", "2.1.0"))
        self.assertTrue(versions.is_newer("1.0.0", "1.0.0-beta.2"), "a release is past its pre-release")
        self.assertFalse(versions.is_newer("1.0.0-beta.2", "1.0.0"))
        self.assertTrue(versions.is_newer("0.0.1796169676", "0.0.1796000000"))
        self.assertTrue(versions.is_newer("3000.12.58", "3000.12.57"))

    def test_an_unknown_version_is_never_up_to_date(self):
        self.assertIsNone(versions.is_newer("1.0.0", None))
        self.assertIsNone(versions.is_newer("1.0.0", "unknown"))
        self.assertIsNone(versions.is_newer(None, "1.0.0"))

    def test_looks_up_each_kind_of_source(self):
        seen = []

        def get(url):
            seen.append(url)
            if "registry.npmjs.org" in url:
                return {"version": "1.2.3"}
            if "pypi.org" in url:
                return {"info": {"version": "0.86.2"}}
            if url.endswith("/releases/latest"):
                return {"tag_name": "rust-v0.174.0"}
            if "/releases?" in url:
                return [{"tag_name": "nightly", "prerelease": True}, {"tag_name": "v2.0.0", "draft": True},
                        {"tag_name": "cli-v1.4.0"}, {"tag_name": "v1.5.0"}]
            if "formulae.brew.sh/api/cask" in url:
                return {"version": "3.6.24,abc"}
            if "formulae.brew.sh" in url:
                return {"versions": {"stable": "1.9.0"}}
            raise AssertionError(url)

        self.assertEqual(versions.latest({"type": "npm", "package": "@scope/pkg"}, get), "1.2.3")
        self.assertIn("@scope%2Fpkg/latest", seen[-1], "a scoped name is escaped")
        self.assertEqual(versions.latest({"type": "pypi", "package": "aider-chat"}, get), "0.86.2")
        self.assertEqual(versions.latest({"type": "github", "repo": "openai/codex", "tagPrefix": "rust-v"}, get),
                         "0.174.0")
        self.assertEqual(versions.latest({"type": "github", "repo": "o/r", "tagPattern": "^cli-v",
                                          "tagPrefix": "cli-v"}, get), "1.4.0")
        self.assertEqual(versions.latest({"type": "homebrew", "cask": "trae"}, get), "3.6.24")
        self.assertEqual(versions.latest({"type": "homebrew", "formula": "goose"}, get), "1.9.0")
        page = 'Download <a href="/x">Version 4.12.2</a>'
        self.assertEqual(versions.latest({"type": "url", "url": "https://x", "regex": r"Version (\d+\.\d+\.\d+)"},
                                         get, text=lambda url: page), "4.12.2")
        self.assertEqual(versions.latest({"type": "url", "url": "https://x", "jsonPath": "data.0.version"}, get,
                                         text=lambda url: '{"data":[{"version":"v9.1"}]}'), "9.1")
        with self.assertRaises(LookupError):
            versions.latest({"type": "url", "url": "https://x", "regex": r"Version (\d+)"}, get, text=lambda u: "")
        with self.assertRaises(ValueError):
            versions.latest({"type": "ftp"}, get)

    def test_picks_the_changelog_lines_openbar_cares_about(self):
        lines = ["## 1.2.0", "- Hooks: renamed `BeforeTool` to `PreTool`", "- Faster startup",
                 "* Plugins can now listen to `session.idle`", "- Fixed a typo", "- New approval dialog",
                 "- New approval dialog"]
        self.assertEqual(versions.watched_lines(lines), [
            "Hooks: renamed `BeforeTool` to `PreTool`", "Plugins can now listen to `session.idle`",
            "New approval dialog"])
        self.assertEqual(len(versions.watched_lines(["hook %d" % i for i in range(99)])), versions.MAX_LINES)

    def test_a_changelog_line_keeps_its_bold_and_loses_whole_links_when_clipped(self):
        self.assertEqual(versions.watched_lines(["- **Hooks** can answer requests"]),
                         ["**Hooks** can answer requests"])
        self.assertEqual(versions.watched_lines(["**Plugins:** new API"]), ["**Plugins:** new API"])
        long = "- Plugins " + "word " * 50 + "([#1](https://github.com/o/r/pull/1), [#2](https://github.com/o/r/pull/2))"
        [line] = versions.watched_lines([long])
        self.assertLessEqual(len(line), versions.LINE_CHARS + 1)
        self.assertTrue(line.endswith("word…"), line)
        self.assertNotIn("](https", line)
        # No link group to drop: cut at the limit.
        [plain] = versions.watched_lines(["hook " + "x" * 400])
        self.assertEqual(len(plain), versions.LINE_CHARS + 1)
        [words] = versions.watched_lines(["hook " + "longword " * 60])
        self.assertTrue(words.endswith("longword…"), words)
        self.assertEqual(versions.watched_lines(["- hooks", "- hooks"]), ["hooks"])

    def test_reads_a_changelog_down_to_the_verified_version(self):
        markdown = "# Changelog\n## 2.1.330\n- hook payload gains `cwd`\n## 2.1.326\n- old hook line\n"
        self.assertEqual(versions.changelog_lines({"feed": {"type": "markdown", "url": "u"}}, "2.1.326", "2.1.330",
                                                  text=lambda u: markdown), ["hook payload gains `cwd`"])
        releases = [{"tag_name": "v0.71.0", "body": "- New hook event"}, {"tag_name": "v0.70.0", "body": "- permission fix"},
                    {"tag_name": "v0.66.0", "body": "- old hook"}, {"tag_name": "v0.72.0-nightly", "body": "- hook beta"}]
        self.assertEqual(versions.changelog_lines({"feed": {"type": "github-releases", "repo": "o/r"}}, "0.66.0",
                                                  "0.71.0", get=lambda url: releases),
                         ["New hook event", "permission fix"])
        self.assertEqual(versions.changelog_lines({}, "1", "2"), [], "no feed: the link alone")

    def test_a_failed_lookup_is_reported_not_raised(self):
        def get(url):
            raise OSError("down")
        result = versions.check({"id": "x", "name": "X", "source": {"type": "npm", "package": "x"}, "verified": "1"},
                                get)
        self.assertIn("down", result["error"])
        self.assertIsNone(result["newer"])


class Issues(unittest.TestCase):
    def failing(self, step="turn: Deny", version="0.70.0"):
        return {"id": "gemini", "version": version, "failed": {"step": step, "detail": "it ran", "log": "a\nb\n```"},
                "steps": []}

    def passing(self, version="0.70.0"):
        return {"id": "gemini", "version": version, "failed": None, "steps": []}

    def test_a_failure_opens_one_issue_with_the_step_and_log(self):
        actions = issues.plan(AGENT, None, self.failing(), None, "https://run")
        self.assertEqual([a["do"] for a in actions], ["open"])
        body = actions[0]["body"]
        self.assertEqual(actions[0]["title"], "Agent check: Gemini CLI")
        self.assertIn("<!-- agent-compat:gemini -->", body)
        self.assertIn("**turn: Deny**", body)
        self.assertIn("0.70.0", body)
        self.assertIn("https://run", body)
        self.assertNotIn("\n```\n```", body)
        self.assertEqual(issues.read_state(body), {"failing": "turn: Deny", "noted": []})

    def test_failing_again_comments_instead_of_a_second_issue(self):
        opened = issues.plan(AGENT, None, self.failing(), None)[0]
        issue = {"number": 7, "body": opened["body"]}
        actions = issues.plan(AGENT, None, self.failing(), issue)
        self.assertEqual([a["do"] for a in actions], ["comment"], "the state didn't change: no edit")
        self.assertIn("Still failing", actions[0]["body"])
        self.assertEqual(actions[0]["number"], 7)

    def test_passing_again_says_so_once(self):
        opened = issues.plan(AGENT, None, self.failing(), None)[0]
        issue = {"number": 7, "body": opened["body"]}
        actions = issues.plan(AGENT, None, self.passing(), issue)
        self.assertEqual([a["do"] for a in actions], ["comment", "state"])
        self.assertIn("Passing again", actions[0]["body"])
        issue["body"] = actions[1]["body"]
        self.assertIsNone(issues.read_state(issue["body"])["failing"])
        self.assertEqual(issues.plan(AGENT, None, self.passing(), issue), [], "nothing more to say")

    def test_passing_with_no_issue_says_nothing(self):
        self.assertEqual(issues.plan(AGENT, None, self.passing(), None), [])
        self.assertEqual(issues.plan(AGENT, {"latest": "1", "newer": False}, None, None), [])

    def test_a_new_release_is_noted_once(self):
        # Without a result of tonight's checks (a local dry run without them)
        # the release still goes to the agent's own issue.
        version = {"latest": "0.71.0", "verified": "0.66.0", "newer": True, "changelog": "https://c",
                   "lines": ["Hooks renamed"]}
        actions = issues.plan(AGENT, version, None, None)
        self.assertEqual([a["do"] for a in actions], ["open"])
        body = actions[0]["body"]
        self.assertIn("**New release:** Gemini CLI 0.71.0 (verified: 0.66.0)", body)
        self.assertIn("- Hooks renamed", body)
        self.assertIn("bump `verified`", body)
        self.assertNotIn("manual check", body, "the automatic checks run on it")
        issue = {"number": 3, "body": body}
        self.assertEqual(issues.plan(AGENT, version, None, issue), [], "the same version is not noted twice")
        newer = dict(version, latest="0.72.0")
        actions = issues.plan(AGENT, newer, None, issue)
        self.assertEqual([a["do"] for a in actions], ["comment", "state"])
        self.assertEqual(issues.read_state(actions[1]["body"])["noted"], ["0.71.0", "0.72.0"])

    def test_a_release_that_passed_opens_no_issue_of_its_own(self):
        version = {"latest": "0.71.0", "verified": "0.66.0", "newer": True, "lines": []}
        self.assertEqual(issues.plan(AGENT, version, self.passing("0.71.0"), None), [])
        self.assertEqual(issues.plan(AGENT, version, self.passing("v0.71.0"), None), [], "the same version")
        self.assertEqual(issues.plan(AGENT, version, self.passing(None), None), [], "no version to tell")
        # CI installed an older one than the lookup found: this release wasn't checked.
        self.assertEqual([a["do"] for a in issues.plan(AGENT, version, self.passing("0.70.0"), None)], ["open"])
        self.assertEqual(issues.plan_releases([(AGENT, version, self.passing("0.70.0"), [])], None), [])
        # A level 1 agent has no checks to pass: its release still needs a person.
        trae = {"id": "trae", "name": "Trae", "level": 1}
        self.assertEqual([a["do"] for a in issues.plan(trae, version, {"failed": None}, None)], ["open"])

    def test_releases_that_passed_go_to_one_issue_once(self):
        gemini = {"latest": "0.71.0", "verified": "0.66.0", "newer": True, "changelog": "https://c",
                  "lines": ["Hooks renamed"]}
        codex = {"latest": "0.175.0", "verified": "0.172.0", "newer": True, "lines": []}
        entries = [(AGENT, gemini, self.passing("0.71.0"), []),
                   ({"id": "codex", "name": "Codex", "level": 3}, codex, {"failed": None}, []),
                   ({"id": "kilo", "name": "Kilo", "level": 2}, dict(codex, newer=False), {"failed": None}, []),
                   ({"id": "droid", "name": "Droid", "level": 2}, codex, self.failing(), []),
                   ({"id": "trae", "name": "Trae", "level": 1}, codex, None, [])]
        actions = issues.plan_releases(entries, None, "https://run")
        self.assertEqual([a["do"] for a in actions], ["open", "comment"])
        self.assertEqual(actions[0]["title"], "Agent check: new releases")
        self.assertIn("<!-- agent-compat:releases -->", actions[0]["body"])
        self.assertIsNone(actions[1]["number"], "the note goes on the issue just opened")
        self.assertNotIn("Gemini", actions[0]["body"], "the body stays short; the note is a comment")
        body = actions[1]["body"]
        self.assertIn("### Gemini CLI 0.71.0 (verified: 0.66.0)", body)
        self.assertIn("- Hooks renamed", body)
        self.assertIn("### Codex 0.175.0", body)
        self.assertNotIn("Kilo", body, "not newer than verified")
        self.assertNotIn("Droid", body, "a failure goes to the agent's own issue")
        self.assertNotIn("Trae", body, "a manual check goes to the agent's own issue")
        self.assertIn("https://run", body)
        self.assertEqual(issues.read_releases_state(actions[0]["body"])["noted"],
                         {"codex": ["0.175.0"], "gemini": ["0.71.0"]})
        issue = {"number": 9, "body": actions[0]["body"]}
        self.assertEqual(issues.plan_releases(entries, issue), [], "the same releases are not listed twice")
        entries[0] = (AGENT, dict(gemini, latest="0.72.0"), self.passing("0.72.0"), [])
        actions = issues.plan_releases(entries, issue)
        self.assertEqual([a["do"] for a in actions], ["comment", "state"])
        self.assertIn("0.72.0", actions[0]["body"])
        self.assertNotIn("Codex", actions[0]["body"])
        self.assertEqual(issues.read_releases_state(actions[1]["body"])["noted"]["gemini"], ["0.71.0", "0.72.0"])

    def test_the_releases_note_fits_in_one_comment(self):
        long = {"latest": "2.0", "verified": "1.0", "newer": True, "changelog": "https://c",
                "lines": ["x" * 400] * issues.MAX_CHANGELOG_LINES}
        entries = [({"id": f"a{i}", "name": f"Agent {i}", "level": 2}, long, {"failed": None}, []) for i in range(40)]
        body = issues.plan_releases(entries, None, "https://run")[1]["body"]
        self.assertLess(len(body), 65536)
        self.assertIn("### Agent 39 2.0", body, "every agent is still listed")
        self.assertIn("https://run", body)
        few = issues.plan_releases(entries[:1], None)[1]["body"]
        self.assertEqual(few.count("- " + "x" * 400), issues.MAX_CHANGELOG_LINES, "one agent keeps all its lines")

    def test_no_agent_is_named_like_the_releases_issue(self):
        self.assertNotIn(issues.RELEASES, [a["id"] for a in REGISTRY["agents"]])

    def test_the_releases_issue_skips_what_was_already_said(self):
        version = {"latest": "0.71.0", "verified": "0.66.0", "newer": True, "lines": []}
        # Noted in the agent's own issue before this change, or in a closed releases issue.
        self.assertEqual(issues.plan_releases([(AGENT, version, self.passing(), ["0.71.0"])], None), [])
        closed = {"number": 4, "body": issues.plan_releases([(AGENT, version, self.passing("0.71.0"), [])], None)[0]["body"]}
        self.assertEqual(issues.plan_releases([(AGENT, version, self.passing("0.71.0"), [])], None, closed=closed), [])
        later = dict(version, latest="0.72.0")
        actions = issues.plan_releases([(AGENT, later, self.passing("0.72.0"), [])], None, closed=closed)
        self.assertEqual([(a["do"], a["number"]) for a in actions], [("comment", 4), ("state", 4)],
                         "a closed releases issue gets the next note; no new issue")
        self.assertEqual(issues.read_releases_state("<!-- agent-compat-releases {bad} -->"), {"noted": {}})
        self.assertEqual(issues.read_releases_state('<!-- agent-compat-releases {"noted": [1]} -->'),
                         {"noted": {}})
        self.assertEqual(issues.read_releases_state(None), {"noted": {}})

    def test_the_releases_state_stays_small(self):
        issue = {"number": 9, "body": issues.write_releases_state(issues.releases_body(), {"noted": {}})}
        for night in range(200):
            entries = [({"id": f"agent-{i}", "name": f"Agent {i}", "level": 2},
                        {"latest": f"1.{night}.0", "verified": "1.0.0", "newer": True, "lines": []},
                        {"failed": None}, []) for i in range(40)]
            actions = issues.plan_releases(entries, issue)
            issue["body"] = actions[-1]["body"]
        self.assertLess(len(issue["body"]), 65536)
        self.assertEqual(issues.read_releases_state(issue["body"])["noted"]["agent-0"],
                         ["1.197.0", "1.198.0", "1.199.0"])

    def test_an_agent_ci_cant_run_needs_a_manual_check(self):
        version = {"latest": "3.7.0", "verified": None, "newer": None, "changelog": None, "lines": []}
        actions = issues.plan({"id": "trae", "name": "Trae", "level": 1}, version, None, None)
        self.assertIn("needs a manual check", actions[0]["body"])
        self.assertIn("(verified: none on record)", actions[0]["body"])

    def test_a_failure_and_a_release_go_in_one_issue(self):
        version = {"latest": "0.70.0", "verified": "0.66.0", "newer": True, "lines": []}
        actions = issues.plan(AGENT, version, self.failing(), None)
        self.assertEqual(len(actions), 1)
        self.assertIn("failed", actions[0]["body"])
        self.assertIn("New release", actions[0]["body"])

    def test_the_state_line_survives_edits_and_garbage(self):
        body = issues.write_state("hello", {"failing": "x", "noted": ["1"]})
        self.assertEqual(issues.read_state(body + "\nmore words by a person"), {"failing": "x", "noted": ["1"]})
        rewritten = issues.write_state(body, {"failing": None, "noted": ["1", "2"]})
        self.assertEqual(rewritten.count("agent-compat-state"), 1)
        self.assertEqual(issues.read_state("<!-- agent-compat-state {not json} -->"), {"failing": None, "noted": []})
        self.assertEqual(issues.read_state(None), {"failing": None, "noted": []})

    def test_the_log_tail_is_short_and_cant_break_the_fence(self):
        log = "\n".join(f"line {i}" for i in range(200)) + "\n```"
        text = issues.tail(log)
        self.assertEqual(len(text.splitlines()), issues.LOG_LINES)
        self.assertNotIn("```", text)

    def test_the_log_tail_has_no_terminal_codes(self):
        log = "\x1b[0m\n> build \x1b[1m\u00b7\x1b[0m m\r\n\x1b]0;title\x07$ echo openbar-compat\x1b[K"
        self.assertEqual(issues.tail(log), "\n> build \u00b7 m\n$ echo openbar-compat")
        # A title left open stops at its line; charset and cursor codes go too.
        self.assertEqual(issues.tail("\x1b]0;t\nimportant line\x07rest"), "\nimportant line\x07rest")
        self.assertEqual(issues.tail("\x1b(B\x1b[mdone\x1b7\x1bc\x1b]2;t\x1b\\!"), "done!")

    def test_results_are_read_from_the_matrix_files(self):
        with tempfile.TemporaryDirectory() as folder:
            Path(folder, "a").mkdir()
            Path(folder, "a", "gemini.json").write_text(json.dumps(self.failing()))
            Path(folder, "junk.json").write_text("{not json")
            Path(folder, "other.json").write_text(json.dumps({"id": "x"}))
            self.assertEqual(list(issues.load_results(Path(folder))), ["gemini"])
        self.assertEqual(issues.load_results(None), {})
        self.assertEqual(issues.missing_result("kilo")["failed"]["step"], "job")

    def test_talks_to_github_as_the_api_wants(self):
        calls = []
        responses = {
            ("GET", "/labels/agent-compat"): None,
            ("GET", "/issues?labels=agent-compat&state=open&per_page=100&page=1"): [
                {"number": 5, "body": "<!-- agent-compat:gemini -->\nx"},
                {"number": 6, "body": "<!-- agent-compat:gemini -->\nolder duplicate"},
                {"number": 9, "body": "no marker"},
                {"number": 10, "pull_request": {}, "body": "<!-- agent-compat:kilo -->"}],
            ("POST", "/issues"): {"number": 11},
        }

        class Fake(issues.GitHub):
            def call(self, method, path, data=None):
                calls.append((method, path, data))
                return responses.get((method, path))

        github = Fake("o/r", "t")
        github.ensure_label()
        self.assertEqual(github.open_issues(), {"gemini": {"number": 5, "body": "<!-- agent-compat:gemini -->\nx"}})
        self.assertEqual(github.apply({"do": "open", "title": "T", "body": "B"}), 11)
        self.assertEqual(calls[-1][2]["labels"], ["agent-compat"])
        github.apply({"do": "comment", "number": 5, "body": "C"})
        self.assertEqual(calls[-1][:2], ("POST", "/issues/5/comments"))
        github.apply({"do": "state", "number": 5, "body": "S"})
        self.assertEqual(calls[-1][:2], ("PATCH", "/issues/5"))


class Plan(unittest.TestCase):
    def test_the_matrix_is_the_agents_ci_can_install(self):
        registry = {"agents": [{"id": "claude", "level": 3}, {"id": "trae", "level": 1}, {"id": "gemini", "level": 2}]}
        self.assertEqual(plan.plan(registry, ""), (["claude", "trae", "gemini"], ["claude", "gemini"]))
        self.assertEqual(plan.plan(registry, " trae "), (["trae"], []))
        with self.assertRaises(SystemExit):
            plan.plan(registry, "claude,nope")


class Registry(unittest.TestCase):
    """docs/agent-compat.json: every agent the app knows, each complete."""

    def test_lists_every_agent_of_the_app_once(self):
        source = (HERE.parents[1] / "Sources" / "Openbar" / "Services" / "ClaudeSessions" /
                  "ClaudeSessionModels.swift").read_text(encoding="utf-8")
        start = source.index("enum ClaudeSessionProvider")
        body = source[start:source.index("\n}\n", start)]
        cases = [line.split("case ")[1].strip() for line in body.splitlines() if line.strip().startswith("case ")]
        app = sorted(c for c in cases if c != "custom")
        ids = [a["id"] for a in REGISTRY["agents"]]
        self.assertEqual(len(ids), len(set(ids)), "an agent listed twice")
        self.assertEqual(sorted(i for i in ids if i in app), app, "every agent of the app is checked")
        # The Rust app's keys too, which `openbar --agent-compat` takes.
        models = (HERE.parents[1] / "windows" / "src-tauri" / "src" / "sessions" / "hook_agents.rs").read_text(
            encoding="utf-8")
        keys = set(__import__("re").findall(r'Provider::\w+ => "([a-z]+)",', models))
        self.assertEqual(sorted(keys - {"custom"}), app, "the Mac and Rust apps know the same agents")
        for agent in REGISTRY["agents"]:
            if agent.get("level", 1) >= 2 and agent.get("openbarInstalls", True):
                self.assertIn(agent.get("openbarAgent", agent["id"]), keys, agent["id"])

    def test_each_agent_says_where_it_is_released_and_how_far_it_goes(self):
        for agent in REGISTRY["agents"]:
            with self.subTest(agent=agent["id"]):
                for key in ("id", "name", "level", "kind", "source", "verified", "changelog", "linuxInstall",
                            "headless"):
                    self.assertIn(key, agent)
                self.assertIn(agent["source"]["type"], ("npm", "pypi", "github", "homebrew", "url"))
                self.assertIn(agent["level"], (1, 2, 3))
                self.assertTrue(agent["changelog"].get("url"), "a changelog link")
                if agent["verified"] is not None:
                    self.assertIsNotNone(versions.parse(agent["verified"]), agent["verified"])
                if agent["level"] >= 2:
                    self.assertIn("install", agent)
                    self.assertIn("bin", agent)
                if agent["level"] == 3:
                    self.assertIn(agent["id"], check.PROFILES, "a level 3 agent has a turn")
                if agent.get("plugin"):
                    self.assertTrue(agent["plugin"]["names"])

    def test_claude_code_and_codex_reach_level_3(self):
        levels = {a["id"]: a["level"] for a in REGISTRY["agents"]}
        self.assertEqual(levels["claude"], 3)
        self.assertEqual(levels["codex"], 3)

    def test_the_docs_table_matches_the_registry(self):
        doc = (HERE.parents[1] / "docs" / "agent-compat.md").read_text(encoding="utf-8")
        for agent in REGISTRY["agents"]:
            with self.subTest(agent=agent["id"]):
                row = next((line for line in doc.splitlines() if line.startswith(f"| {agent['name']} |")), None)
                self.assertIsNotNone(row, f"no row for {agent['name']}")
                cells = [c.strip() for c in row.strip("|").split("|")]
                self.assertEqual(cells[1:4], [agent["linuxInstall"], agent["headless"], str(agent["level"])])
                if agent["level"] >= 2 and agent["id"] in check.PROFILES and agent["level"] < 3:
                    self.assertIn("a turn reaches the island", cells[4])


class MockModel(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = mock_model.serve(0, None)
        cls.port = cls.server.server_address[1]
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def post(self, path, body):
        request = urllib.request.Request(f"http://127.0.0.1:{self.port}{path}", data=json.dumps(body).encode(),
                                         headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(request, timeout=5) as response:
            return response.read().decode()

    def test_anthropic_calls_bash_then_says_done(self):
        tools = [{"name": "Bash", "input_schema": {"properties": {"command": {"type": "string"},
                                                                  "description": {"type": "string"}}}}]
        first = json.loads(self.post("/v1/messages", {"tools": tools, "messages": [{"role": "user", "content": "x"}]}))
        self.assertEqual(first["stop_reason"], "tool_use")
        self.assertEqual(first["content"][0]["input"]["command"], mock_model.COMMAND)
        after = {"tools": tools, "messages": [{"role": "user", "content": [{"type": "tool_result", "content": "ok"}]}]}
        self.assertEqual(json.loads(self.post("/v1/messages", after))["content"][0]["text"], "done")
        streamed = self.post("/v1/messages?beta=true", dict(after, stream=True))
        self.assertIn("event: message_stop", streamed)
        self.assertEqual(json.loads(self.post("/v1/messages", {"messages": []}))["content"][0]["text"], "ok",
                         "a request with no shell tool, as a title, gets text")
        self.assertEqual(json.loads(self.post("/v1/messages/count_tokens", {}))["input_tokens"], 10)

    def test_responses_asks_codex_to_leave_its_sandbox(self):
        tools = [{"type": "function", "name": "exec_command", "parameters": {"properties": {
            "cmd": {"type": "string"}, "sandbox_permissions": {"type": "string"}, "justification": {}}}}]
        streamed = self.post("/v1/responses", {"tools": tools, "input": [{"type": "message", "role": "user"}]})
        done = [json.loads(line[6:]) for line in streamed.splitlines() if line.startswith("data: ")][-1]
        call = done["response"]["output"][0]
        self.assertEqual(call["name"], "exec_command")
        self.assertEqual(json.loads(call["arguments"]),
                         {"cmd": mock_model.COMMAND, "sandbox_permissions": "require_escalated",
                          "justification": "Write openbar-compat.txt"})
        after = {"tools": tools, "input": [{"type": "function_call_output", "output": "ok"}]}
        streamed = self.post("/v1/responses", after)
        self.assertIn('"text": "done"', streamed)

    def test_chat_completions_and_gemini_call_their_shell_tools(self):
        tools = [{"type": "function", "function": {"name": "bash", "parameters": {
            "properties": {"command": {"type": "string"}}}}}]
        whole = json.loads(self.post("/v1/chat/completions", {"tools": tools, "messages": [{"role": "user"}]}))
        self.assertEqual(whole["choices"][0]["finish_reason"], "tool_calls")
        streamed = self.post("/v1/chat/completions", {"tools": tools, "stream": True,
                                                       "messages": [{"role": "tool", "content": "ok"}]})
        self.assertTrue(streamed.rstrip().endswith("data: [DONE]"))
        decls = [{"functionDeclarations": [{"name": "run_shell_command", "parameters": {
            "properties": {"command": {"type": "string"}, "description": {}}}}]}]
        reply = json.loads(self.post("/v1beta/models/m:generateContent", {"tools": decls, "contents": []}))
        self.assertEqual(reply["candidates"][0]["content"]["parts"][0]["functionCall"]["name"], "run_shell_command")
        array = mock_model.shell_arguments({"properties": {"command": {"type": "array"}}})
        self.assertEqual(array["command"], ["bash", "-lc", mock_model.COMMAND])


class Listener(unittest.TestCase):
    def send(self, path, payload: bytes) -> bytes:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
            client.connect(path)
            client.sendall(payload)
            try:
                client.shutdown(socket.SHUT_WR)
            except OSError:
                pass  # the listener already read a whole message and hung up (macOS says so here)
            out = b""
            while chunk := client.recv(4096):
                out += chunk
            return out

    def test_records_events_and_answers_permissions_as_the_island(self):
        with tempfile.TemporaryDirectory(dir="/tmp") as folder:
            path = os.path.join(folder, ".openbar", "s.sock")
            with hook_listener.Listener(path, "deny") as listener:
                self.assertEqual(self.send(path, b'{"hook_event_name":"SessionStart"}'), b"")
                said = json.loads(self.send(path, b'{"hook_event_name":"PermissionRequest","tool_name":"Bash"}'))
                self.assertEqual(said["hookSpecificOutput"]["decision"]["behavior"], "deny")
                codex = b'{"openbar":"codex","hook":"PermissionRequest","pid":1,"event":{}}'
                self.assertEqual(json.loads(self.send(path, codex))["hookSpecificOutput"]["decision"]["behavior"],
                                 "deny")
                plugin = b'{"openbar":"kilo","hook":"plugin","event":{"kind":"created"}}'
                self.assertEqual(self.send(path, plugin), b"", "an agent without a stand-in answer gets none")
                self.assertEqual(self.send(path, b'{"half":'), b"", "half a message is dropped")
                self.assertEqual(listener.names(), ["SessionStart", "PermissionRequest", "PermissionRequest", "plugin"])
                self.assertEqual(oct(os.stat(path).st_mode & 0o777), "0o600")
            self.assertFalse(os.path.exists(path))

    def test_order_allows_events_between(self):
        names = ["SessionStart", "UserPromptSubmit", "Notification", "PreToolUse", "PermissionRequest",
                 "PostToolUse", "Stop"]
        self.assertIsNone(hook_listener.in_order(names, check.CLAUDE_EVENTS))
        self.assertEqual(hook_listener.in_order(["Stop", "SessionStart"], ["SessionStart", "Stop"]), "Stop")
        self.assertEqual(hook_listener.in_order([], ["SessionStart"]), "SessionStart")

    def test_a_group_may_come_in_any_order(self):
        # Pi 1.10's turn, as the island heard it in run 49789996188.
        heard = ["listen", "prompt", "model", "status", "created", "message", "tool", "tool", "message",
                 "status", "reply", "deleted"]
        self.assertIsNone(hook_listener.in_order(heard, check.PLUGIN_EVENTS))
        self.assertIsNone(hook_listener.in_order(["created", "prompt", "tool"], check.PLUGIN_EVENTS))
        # The whole group still comes before what follows it, and each of it must be heard.
        self.assertEqual(hook_listener.in_order(["prompt", "tool", "created"], check.PLUGIN_EVENTS), "tool")
        self.assertEqual(hook_listener.in_order(["prompt", "tool"], check.PLUGIN_EVENTS), "created")
        self.assertEqual(hook_listener.in_order(["created", "prompt"], check.PLUGIN_EVENTS), "tool")

    def test_a_prompt_gets_the_words_for_a_last_line(self):
        said = lambda payload: hook_listener.line_answer(payload)  # noqa: E731
        claude = json.loads(said({"hook_event_name": "UserPromptSubmit", "prompt": "go"}))
        self.assertEqual(claude["hookSpecificOutput"]["additionalContext"], hook_listener.REQUEST)
        plugin = {"openbar": "kilo", "event": {"kind": "line", "session": "s"}}
        self.assertEqual(json.loads(said(plugin)), {"line": hook_listener.REQUEST})
        self.assertEqual(said({"openbar": "kiro", "hook": "UserPromptSubmit"}), hook_listener.REQUEST.encode())
        self.assertIsNone(said({"openbar": "grok", "hook": "UserPromptSubmit"}))
        self.assertIsNone(said({"hook_event_name": "Stop"}))
        # Every agent whose turn must show the words has a way to be told them.
        told = {agent for agent, _ in hook_listener.LINES}
        self.assertLessEqual({name for name, profile in check.PROFILES.items() if profile.get("line")}, told)

    def test_the_words_must_be_in_what_the_model_got(self):
        with tempfile.TemporaryDirectory() as folder:
            run = check.Run({"id": "x", "name": "X"}, "/bin/true", Path(folder), 1, None)
            run.last_output = ""
            log = Path(folder) / "requests-allow.jsonl"
            log.write_text(json.dumps({"body": {"messages": ["go"]}}) + "\n", encoding="utf-8")
            with self.assertRaises(check.StepFailed):
                run.line_reaches()
            log.write_text(json.dumps({"body": {"messages": ["go", hook_listener.REQUEST]}}) + "\n", encoding="utf-8")
            self.assertEqual(run.line_reaches(), "in the model's request")

    def test_answers_are_the_islands_shape(self):
        self.assertEqual(json.loads(hook_listener.answer({"hook_event_name": "PermissionRequest"}, "allow")),
                         {"hookSpecificOutput": {"decision": {"behavior": "allow"},
                                                 "hookEventName": "PermissionRequest"}})
        self.assertIsNone(hook_listener.answer({"hook_event_name": "PermissionRequest"}, "none"))
        self.assertIsNone(hook_listener.answer({"hook_event_name": "Stop"}, "allow"))


class Check(unittest.TestCase):
    def test_finds_a_name_in_text_and_binary_files(self):
        with tempfile.TemporaryDirectory() as folder:
            Path(folder, "a.js").write_text("client.session.promptAsync()")
            Path(folder, "bin").write_bytes(b"\x00\x01permission.asked\x00")
            self.assertTrue(check.contains(Path(folder), "promptAsync"))
            self.assertTrue(check.contains(Path(folder), "permission.asked"))
            self.assertFalse(check.contains(Path(folder), "openbarCompatNameThatDoesNotExist"))
            self.assertTrue(check.contains(Path(folder, "a.js"), "client.session"))

    def test_a_step_that_fails_ends_the_check_with_its_log(self):
        with tempfile.TemporaryDirectory() as folder:
            agent = {"id": "x", "name": "X", "level": 2, "install": {"script": "echo installing; exit 3"}, "bin": "x"}
            result = check.run_checks(agent, "/bin/false", Path(folder), 0, None)
        self.assertEqual(result["failed"]["step"], "install")
        self.assertIn("exited with 3", result["failed"]["detail"])
        self.assertIn("installing", result["failed"]["log"])
        self.assertEqual([s["step"] for s in result["steps"]], ["install"])

    def test_the_throwaway_home_keeps_the_persons_own_out(self):
        with tempfile.TemporaryDirectory() as folder:
            run = check.Run({"id": "x", "name": "X"}, "/bin/true", Path(folder), 1, None)
        self.assertEqual(run.env["HOME"], str(Path(folder) / "home"))
        self.assertTrue(run.env["XDG_CONFIG_HOME"].startswith(run.env["HOME"]))
        for secret in ("GITHUB_TOKEN", "ANTHROPIC_API_KEY", "OPENAI_API_KEY"):
            self.assertNotIn(secret, run.env)



# MARK: More of the same, for the edges (correctness review)


def fake_openbar(folder: Path) -> Path:
    """A stand-in for `openbar --agent-compat`: `install` writes a hooks file
    with a permission event; every action prints the row's JSON line. The row
    reads what $HOME/kind says (installed when there's no such file)."""
    script = folder / "openbar"
    script.write_text(
        "#!/bin/sh\n"
        'f="$HOME/.agent/hooks.json"\n'
        'mkdir -p "$(dirname "$f")"\n'
        '[ "$2" = install ] && echo \'{"hooks":{"PermissionRequest":[]}}\' > "$f"\n'
        'kind=installed; [ -f "$HOME/kind" ] && kind=$(cat "$HOME/kind")\n'
        'echo "{\\"agent\\":\\"$3\\",\\"file\\":\\"$f\\",\\"state\\":{\\"kind\\":\\"$kind\\"},'
        '\\"endpoint\\":\\"$HOME/s.sock\\"}"\n')
    script.chmod(0o755)
    return script


def fake_agent(**extra) -> dict:
    """An agent whose install drops a `fake` that prints its version."""
    script = ('printf \'#!/bin/sh\\necho "fake 1.2.3"; [ -f "$HOME/complain" ] && echo "invalid hook config"; '
              'exit 0\\n\' > "$PREFIX/bin/fake"; chmod +x "$PREFIX/bin/fake"')
    return dict({"id": "fake", "name": "Fake", "level": 2, "bin": "fake", "install": {"script": script}}, **extra)


class VersionEdges(unittest.TestCase):
    def test_pre_releases_and_build_marks(self):
        self.assertTrue(versions.is_newer("1.0.0", "1.0.0rc1"), "PEP 440 rc without a dash")
        self.assertTrue(versions.is_newer("1.0.0-beta.2", "1.0.0-beta.1"))
        self.assertTrue(versions.is_newer("0.2.2", "0.2.2-rc.5"), "DeepSeek's verified rc")
        self.assertFalse(versions.is_newer("1.0.0+build.7", "1.0.0"), "build metadata is the same release")
        self.assertTrue(versions.is_newer("1.2.3.1", "1.2.3"), "a fourth number counts")
        self.assertIsNone(versions.parse(""))
        self.assertIsNone(versions.parse("nightly"))

    def test_github_releases_keep_only_the_ones_after_verified_up_to_latest(self):
        releases = [{"tag_name": "rust-v0.175.0-alpha.1", "body": "- hook alpha"},
                    {"tag_name": "rust-v0.174.0", "body": "- hooks: new event\n- faster"},
                    {"tag_name": "rust-v0.173.0", "draft": True, "body": "- draft hook"},
                    {"tag_name": "rust-v0.173.0", "body": "* Plugin API change"},
                    {"tag_name": "rust-v0.172.0", "body": "- verified hook line"}]
        feed = {"feed": {"type": "github-releases", "repo": "openai/codex", "tagPrefix": "rust-v"}}
        self.assertEqual(versions.changelog_lines(feed, "0.172.0", "0.174.0", get=lambda u: releases),
                         ["hooks: new event", "Plugin API change"])

    def test_markdown_slice_matches_whole_versions_only(self):
        markdown = "## 1.2.30\n- hook thirty\n## 1.2.3\n- hook three\n"
        self.assertEqual(versions.since_markdown(markdown, "1.2.3"), ["## 1.2.30", "- hook thirty"],
                         "1.2.3 is not 1.2.30's heading")
        self.assertEqual(versions.since_markdown("## [v2.0.0] - 2026-01-01\n- x\n## [v1.9.0]\n", "v1.9.0"),
                         ["## [v2.0.0] - 2026-01-01", "- x"])
        self.assertEqual(len(versions.since_markdown("\n".join(["x"] * 900), "9.9.9")), 400,
                         "no heading for verified: the top of the file")

    def test_a_current_agent_skips_the_changelog(self):
        calls = []

        def get(url):
            calls.append(url)
            return {"version": "1.0.0"}

        agent = {"id": "x", "name": "X", "verified": "1.0.0", "source": {"type": "npm", "package": "x"},
                 "changelog": {"url": "c", "feed": {"type": "github-releases", "repo": "o/r"}}}
        result = versions.check(agent, get)
        self.assertIs(result["newer"], False)
        self.assertEqual(len(calls), 1, "no changelog lookup for a version already verified")

    def test_a_changelog_that_fails_still_reports_the_version(self):
        def get(url):
            if "registry.npmjs.org" in url:
                return {"version": "2.0.0"}
            raise OSError("changelog down")

        agent = {"id": "x", "name": "X", "verified": "1.0.0", "source": {"type": "npm", "package": "x"},
                 "changelog": {"url": "c", "feed": {"type": "github-releases", "repo": "o/r"}}}
        result = versions.check(agent, get)
        self.assertEqual((result["latest"], result["newer"], result["lines"]), ("2.0.0", True, []))
        self.assertIn("changelog down", result["changelogError"])
        self.assertIsNone(result["error"])


class IssuesEdges(unittest.TestCase):
    def test_reads_every_page_of_open_issues(self):
        first = [{"number": n, "body": "x"} for n in range(100)]
        first[42] = {"number": 42, "body": "<!-- agent-compat:kilo -->"}
        pages = {1: first, 2: [{"number": 200, "body": "<!-- agent-compat:opencode-v2 -->"}]}
        asked = []

        class Fake(issues.GitHub):
            def call(self, method, path, data=None):
                asked.append(path)
                return pages[int(path.rsplit("page=", 1)[1])]

        found = Fake("o/r", "t").open_issues()
        self.assertEqual({k: v["number"] for k, v in found.items()}, {"kilo": 42, "opencode-v2": 200})
        self.assertEqual(len(asked), 2, "stops at the first short page")

    def test_makes_the_label_only_when_missing(self):
        import urllib.error

        def failing(code):
            class Fake(issues.GitHub):
                calls: list = []

                def call(self, method, path, data=None):
                    self.calls.append((method, path, data))
                    if method == "GET":
                        raise urllib.error.HTTPError(path, code, "x", {}, None)
            return Fake("o/r", "t")

        github = failing(404)
        github.ensure_label()
        self.assertEqual(github.calls[-1][:2], ("POST", "/labels"))
        self.assertEqual(github.calls[-1][2]["name"], issues.LABEL)
        with self.assertRaises(urllib.error.HTTPError):
            failing(401).ensure_label()

    def test_a_failure_with_no_log_or_detail_still_reads(self):
        result = {"id": "gemini", "version": None, "failed": {"step": "install"}, "steps": []}
        body = issues.plan(AGENT, None, result, None)[0]["body"]
        self.assertIn("(version unknown)", body)
        self.assertIn("**install**", body)
        self.assertEqual(issues.tail(None), "")

    def test_a_different_step_failing_next_night_is_still_failing(self):
        first = {"id": "gemini", "version": "1", "failed": {"step": "install", "log": ""}, "steps": []}
        issue = {"number": 4, "body": issues.plan(AGENT, None, first, None)[0]["body"]}
        then = dict(first, failed={"step": "turn: Deny", "log": ""})
        actions = issues.plan(AGENT, None, then, issue)
        self.assertEqual([a["do"] for a in actions], ["comment", "state"])
        self.assertIn("Still failing", actions[0]["body"])
        self.assertEqual(issues.read_state(actions[1]["body"])["failing"], "turn: Deny")

    def test_main_dry_run_blames_a_missing_result_and_touches_no_github(self):
        registry = {"agents": [{"id": "claude", "name": "Claude Code", "level": 3},
                               {"id": "codex", "name": "Codex", "level": 3},
                               {"id": "trae", "name": "Trae", "level": 1}]}
        versions_out = [{"id": "trae", "name": "Trae", "latest": "3.7.0", "verified": "3.6.24", "newer": True,
                         "changelog": None, "lines": [], "error": None},
                        {"id": "codex", "name": "Codex", "latest": "1", "verified": "1", "newer": False,
                         "changelog": None, "lines": [], "error": None}]
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "registry.json").write_text(json.dumps(registry))
            (root / "versions.json").write_text(json.dumps(versions_out))
            (root / "results" / "result-codex").mkdir(parents=True)
            (root / "results" / "result-codex" / "codex.json").write_text(
                json.dumps({"id": "codex", "name": "Codex", "version": "1", "steps": [], "failed": None}))
            env = dict(os.environ)
            for key in ("GITHUB_TOKEN", "GITHUB_REPOSITORY"):
                os.environ.pop(key, None)
            out = []
            import contextlib
            import io
            buffer = io.StringIO()
            try:
                with contextlib.redirect_stdout(buffer):
                    code = issues.main(["--registry", str(root / "registry.json"),
                                        "--versions", str(root / "versions.json"),
                                        "--results", str(root / "results"), "--expected", "claude,codex",
                                        "--dry-run"])
            finally:
                os.environ.clear()
                os.environ.update(env)
            out = buffer.getvalue().splitlines()
        self.assertEqual(code, 0)
        self.assertEqual(out, ['claude: open "Agent check: Claude Code"', 'trae: open "Agent check: Trae"',
                               "1 agent(s) failing"])


RM_GEMINI = {"id": "gemini", "name": "Gemini CLI", "level": 2}
RM_TRAE = {"id": "trae", "name": "Trae", "level": 1}
RM_NEW = {"id": "gemini", "latest": "0.73.0", "verified": "0.66.0", "newer": True, "lines": []}


class ReleasesThroughMain(unittest.TestCase):
    def run_main(self, open_items, closed_items, results, planned=""):
        calls = []

        class Fake(issues.GitHub):
            def call(self, method, path, data=None):
                calls.append((method, path, data))
                if method == "GET" and path.startswith("/labels/"):
                    return {}
                if method == "GET":
                    return open_items if "state=open" in path else closed_items
                if method == "POST" and path == "/issues":
                    return {"number": 999}
                return None

        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            (tmp / "reg.json").write_text(json.dumps({"agents": [RM_GEMINI, RM_TRAE]}))
            (tmp / "v.json").write_text(json.dumps([RM_NEW, dict(RM_NEW, id="trae", latest="3.7.0")]))
            (tmp / "r").mkdir()
            for r in results:
                (tmp / "r" / f"{r['id']}.json").write_text(json.dumps(r))
            real, issues.GitHub = issues.GitHub, Fake
            env = dict(os.environ)
            os.environ.update(GITHUB_REPOSITORY="o/r", GITHUB_TOKEN="t")
            try:
                with contextlib.redirect_stdout(io.StringIO()):
                    issues.main(["--registry", str(tmp / "reg.json"), "--versions", str(tmp / "v.json"),
                                 "--results", str(tmp / "r"), "--planned", planned])
            finally:
                issues.GitHub = real
                os.environ.clear()
                os.environ.update(env)
        return [(m, p, d) for m, p, d in calls if m != "GET"]

    PASS = {"id": "gemini", "version": "0.73.0", "steps": [], "failed": None}
    FAIL = {"id": "gemini", "version": "0.73.0", "steps": [], "failed": {"step": "install", "ok": False, "log": ""}}

    def test_an_open_releases_issue_gets_the_comment_and_is_not_an_agent(self):
        body = issues.write_releases_state(issues.releases_body(), {"noted": {"codex": ["1"]}})
        writes = self.run_main([{"number": 7, "body": body}], [], [self.PASS])
        self.assertEqual([(m, p) for m, p, _ in writes if p != "/issues"],
                         [("POST", "/issues/7/comments"), ("PATCH", "/issues/7")])
        opened = [d["title"] for m, p, d in writes if p == "/issues"]
        self.assertEqual(opened, ["Agent check: Trae"], "no issue of Gemini's own, no second releases issue")
        state = issues.read_releases_state(writes[-1][2]["body"])["noted"]
        self.assertEqual(state, {"codex": ["1"], "gemini": ["0.73.0"]})

    def test_a_closed_releases_issue_keeps_its_notes(self):
        body = issues.write_releases_state(issues.releases_body(), {"noted": {"gemini": ["0.73.0"]}})
        writes = self.run_main([], [{"number": 5, "body": body}], [self.PASS])
        self.assertEqual([d["title"] for m, p, d in writes], ["Agent check: Trae"])

    def test_a_version_noted_in_the_agents_own_issue_is_not_repeated(self):
        own = issues.write_state(issues.opening_body(RM_GEMINI), {"failing": None, "noted": ["0.73.0"]})
        writes = self.run_main([{"number": 3, "body": own}], [], [self.PASS])
        self.assertEqual([d["title"] for m, p, d in writes], ["Agent check: Trae"])

    def test_a_failing_release_stays_in_the_agents_issue(self):
        writes = self.run_main([], [], [self.FAIL])
        opened = {d["title"]: d["body"] for m, p, d in writes if p == "/issues"}
        self.assertEqual(set(opened), {"Agent check: Gemini CLI", "Agent check: Trae"})
        self.assertIn("**New release:** Gemini CLI 0.73.0", opened["Agent check: Gemini CLI"])

    def test_a_planned_check_without_a_result_waits(self):
        writes = self.run_main([], [], [], planned="gemini")
        self.assertEqual([d["title"] for m, p, d in writes], ["Agent check: Trae"])

    def test_a_new_releases_issue_gets_its_note_as_a_comment(self):
        writes = self.run_main([], [], [self.PASS])
        self.assertEqual([(m, p) for m, p, _ in writes],
                         [("POST", "/issues"), ("POST", "/issues"), ("POST", "/issues/999/comments")])
        self.assertIn("### Gemini CLI 0.73.0", writes[-1][2]["body"])


class PlanOutput(unittest.TestCase):
    def test_prints_the_lines_github_output_takes(self):
        import contextlib
        import io
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            plan.main(["--agents", "claude,trae"])
        self.assertEqual(buffer.getvalue().splitlines(), ["agents=claude,trae", 'matrix=["claude"]', "any=true"])


class MockModelEdges(unittest.TestCase):
    # MockModel's own server, without running MockModel's tests twice.
    setUpClass = classmethod(MockModel.setUpClass.__func__)
    tearDownClass = classmethod(MockModel.tearDownClass.__func__)
    post = MockModel.post

    def test_gemini_streams_server_sent_events(self):
        decls = [{"functionDeclarations": [{"name": "run_shell_command", "parameters": {
            "properties": {"command": {"type": "string"}, "is_background": {"type": "boolean"}}}}]}]
        streamed = self.post("/v1beta/models/m:streamGenerateContent?alt=sse", {"tools": decls, "contents": []})
        event = json.loads(streamed.split("data: ", 1)[1])
        call = event["candidates"][0]["content"]["parts"][0]["functionCall"]
        self.assertEqual(call["args"], {"command": mock_model.COMMAND, "is_background": False})
        after = {"tools": decls, "contents": [{"parts": [{"functionResponse": {"name": "run_shell_command"}}]}]}
        whole = json.loads(self.post("/v1beta/models/m:generateContent", after))
        self.assertEqual(whole["candidates"][0]["content"]["parts"][0]["text"], "done")
        self.assertEqual(json.loads(self.post("/v1beta/models/m:countTokens", {}))["totalTokens"], 10)

    def test_responses_whole_and_local_shell(self):
        whole = json.loads(self.post("/v1/responses", {"stream": False, "tools": [{"type": "local_shell"}],
                                                       "input": []}))
        item = whole["output"][0]
        self.assertEqual(item["type"], "local_shell_call")
        self.assertEqual(item["action"]["command"], ["bash", "-lc", mock_model.COMMAND])
        after = {"stream": False, "tools": [{"type": "local_shell"}],
                 "input": [{"type": "local_shell_call_output", "output": "ok"}]}
        self.assertEqual(json.loads(self.post("/v1/responses", after))["output"][0]["content"][0]["text"], "done")

    def test_anthropic_stream_carries_the_tool_input_whole(self):
        tools = [{"name": "Bash", "input_schema": {"properties": {"command": {"type": "string"}}}}]
        streamed = self.post("/v1/messages", {"stream": True, "tools": tools, "messages": []})
        events = [json.loads(line[6:]) for line in streamed.splitlines() if line.startswith("data: ")]
        self.assertEqual([e["type"] for e in events], ["message_start", "content_block_start", "content_block_delta",
                                                         "content_block_stop", "message_delta", "message_stop"])
        self.assertEqual(events[1]["content_block"]["input"], {})
        self.assertEqual(json.loads(events[2]["delta"]["partial_json"]), {"command": mock_model.COMMAND})
        self.assertEqual(events[4]["delta"]["stop_reason"], "tool_use")

    def test_lists_models_and_shrugs_at_anything_else(self):
        with urllib.request.urlopen(f"http://127.0.0.1:{self.port}/v1/models", timeout=5) as response:
            self.assertEqual(json.loads(response.read())["data"][0]["id"], "mock")
        self.assertEqual(json.loads(self.post("/v1/something", {})), {})
        self.assertEqual(mock_model.shell_tool([{"name": "Read"}, "junk", {"name": "shell"}]), ("shell", {}))
        self.assertIsNone(mock_model.shell_tool([{"name": "Read"}]))


class ListenerEdges(unittest.TestCase):
    send = Listener.send

    def test_a_plugin_event_is_named_by_its_kind_and_opencode_gets_its_answer(self):
        with tempfile.TemporaryDirectory(dir="/tmp") as folder:
            path = os.path.join(folder, "s.sock")
            with hook_listener.Listener(path, "allow") as listener:
                self.send(path, b'{"openbar":"opencode","pid":1,"event":{"kind":"created"}}')
                said = self.send(path, b'{"openbar":"opencode","pid":1,"event":{"kind":"permission","id":"p"}}')
                self.assertEqual(json.loads(said), hook_listener.ANSWERS["opencode"]["allow"])
                self.assertEqual(listener.names(), ["created", "permission"])
                dump = Path(folder, "events.jsonl")
                listener.dump(dump)
                self.assertEqual([json.loads(line)["agent"] for line in dump.read_text().splitlines()],
                                 ["opencode", "opencode"])


class CheckFlow(unittest.TestCase):
    """run_checks end to end with a stand-in Openbar and a stand-in agent."""

    def run_fake(self, agent, breaks=None, before=None):
        folder = Path(tempfile.mkdtemp())
        self.addCleanup(__import__("shutil").rmtree, folder, True)
        openbar = fake_openbar(folder)
        root = folder / "rig"
        if before:
            before(root / "home")
        return check.run_checks(agent, str(openbar), root, 0, breaks), root

    def test_every_level_2_step_runs_in_order(self):
        result, root = self.run_fake(fake_agent())
        self.assertIsNone(result["failed"])
        self.assertEqual([s["step"] for s in result["steps"]],
                         ["install", "start", "openbar install", "agent starts with Openbar's files",
                          "still installed"])
        self.assertEqual(result["version"], "1.2.3")
        self.assertTrue((root / "home" / ".agent" / "hooks.json").exists(), "Openbar wrote under the fake HOME")

    def test_an_agent_openbar_adds_nothing_to_only_installs_and_starts(self):
        result, _ = self.run_fake(fake_agent(openbarInstalls=False))
        self.assertEqual([s["step"] for s in result["steps"]], ["install", "start"])

    def test_the_agent_complaining_about_the_config_fails_the_check(self):
        def complain(home):
            home.mkdir(parents=True, exist_ok=True)
            (home / "complain").write_text("1")
        result, _ = self.run_fake(fake_agent(), before=complain)
        self.assertEqual(result["failed"]["step"], "agent starts with Openbar's files")
        self.assertIn("complained", result["failed"]["detail"])

    def test_an_own_check_must_say_what_it_expects(self):
        agent = fake_agent(checks=[{"run": ["fake", "doctor"], "expect": "all good"}])
        result, _ = self.run_fake(agent)
        self.assertIn("did not say", result["failed"]["detail"])
        agent = fake_agent(checks=[{"run": "fake; exit 2", "codes": [0, 2]}])
        self.assertIsNone(self.run_fake(agent)[0]["failed"], "an exit code the registry allows")

    def test_a_row_that_stops_reading_installed_fails(self):
        def outdated(home):
            home.mkdir(parents=True, exist_ok=True)
            (home / "kind").write_text("outdated")
        result, _ = self.run_fake(fake_agent(), before=outdated)
        self.assertEqual(result["failed"]["step"], "openbar install")
        self.assertIn("outdated", result["failed"]["detail"])

    def test_breaking_the_plugin_api_on_purpose_is_caught(self):
        with tempfile.TemporaryDirectory() as folder:
            Path(folder, "plugin.js").write_text("client.session.promptAsync")
            agent = fake_agent(plugin={"names": ["promptAsync"]}, install={
                "script": fake_agent()["install"]["script"] + f'; cp "{folder}/plugin.js" "$PREFIX/"'})
            self.assertIsNone(self.run_fake(agent)[0]["failed"])
            result, _ = self.run_fake(agent, breaks="plugin-api")
        self.assertEqual(result["failed"]["step"], "plugin API names")
        self.assertIn("openbarCompatNameThatDoesNotExist", result["failed"]["detail"])

    def test_breaking_the_hook_event_on_purpose_renames_one_the_turn_needs(self):
        folder = Path(tempfile.mkdtemp())
        self.addCleanup(__import__("shutil").rmtree, folder, True)
        openbar = fake_openbar(folder)
        for agent, written, renamed in (
                ({"id": "claude", "name": "Claude Code", "level": 3}, '{"PermissionRequest":[],"Stop":[]}',
                 "PermissionRequestRenamed"),
                ({"id": "gemini", "name": "Gemini CLI", "level": 2}, '{"SessionStart":[],"BeforeTool":[]}',
                 "BeforeToolRenamed")):
            with self.subTest(agent=agent["id"]):
                run = check.Run(agent, str(openbar), folder / agent["id"], 0, "hook-event")
                file = Path(run.openbar_call("install", agent["id"])["file"])
                file.write_text(written)
                run.apply_break()
                self.assertIn(renamed, file.read_text())
                self.assertIn('"SessionStart"', file.read_text()) if "SessionStart" in written else None
        run = check.Run(fake_agent(), str(openbar), folder / "fake", 0, "hook-event")
        Path(run.openbar_call("install", "fake")["file"]).write_text("{}")
        with self.assertRaises(check.StepFailed, msg="nothing to rename is a failure, not a silent pass"):
            run.apply_break()

    def test_the_agent_runs_without_the_persons_secrets_or_home(self):
        saved = {k: os.environ.get(k) for k in ("GITHUB_TOKEN", "GH_TOKEN", "ANTHROPIC_API_KEY",
                                                 "ACTIONS_RUNTIME_TOKEN", "XDG_CONFIG_HOME")}
        os.environ.update(GITHUB_TOKEN="ghs_secret", GH_TOKEN="gho_secret", ANTHROPIC_API_KEY="sk-secret",
                          ACTIONS_RUNTIME_TOKEN="rt-secret", XDG_CONFIG_HOME="/real/config")
        try:
            with tempfile.TemporaryDirectory() as folder:
                run = check.Run({"id": "x", "name": "X"}, "/bin/true", Path(folder), 1, None)
                seen = run.sh(["env"]).stdout
                home = str(Path(folder) / "home")
        finally:
            for key, value in saved.items():
                if value is None:
                    os.environ.pop(key, None)
                else:
                    os.environ[key] = value
        self.assertNotIn("secret", seen)
        self.assertIn(f"HOME={home}\n", seen)
        self.assertIn(f"XDG_CONFIG_HOME={home}/.config\n", seen)
        self.assertNotIn("/real/config", seen)


class LevelThree(unittest.TestCase):
    def test_a_level_3_agent_says_which_events_its_turn_must_carry(self):
        for agent in REGISTRY["agents"]:
            if agent["level"] == 3:
                with self.subTest(agent=agent["id"]):
                    profile = check.PROFILES[agent["id"]]
                    # A hook's request, or a plugin's (OpenCode 2, #424).
                    self.assertTrue({"PermissionRequest", "permission"} & set(profile["permission"]), "Deny looks for it")
                    self.assertTrue(profile["expect"])


class Workflow(unittest.TestCase):
    """The workflow hands files between jobs by artifact name and path."""

    def test_the_report_reads_what_the_jobs_upload(self):
        text = (HERE.parents[1] / ".github" / "workflows" / "agent-compat.yml").read_text(encoding="utf-8")
        self.assertIn("name: versions\n          path: versions.json", text)
        self.assertIn("name: versions\n          path: artifacts\n", text)
        self.assertIn("--out versions.json", text)
        self.assertIn("name: result-${{ matrix.agent }}\n          path: results/", text)
        self.assertIn('--out "results/$AGENT.json"', text)
        self.assertIn("pattern: result-*\n          merge-multiple: true\n          path: artifacts/results", text)
        self.assertIn("--versions artifacts/versions.json --results artifacts/results", text)
        self.assertIn("needs.versions.result == 'success'", text)


class NightFixes(unittest.TestCase):
    """What the reviews of the first runs found."""

    def test_a_commit_after_a_version_is_its_build_not_a_pre_release(self):
        self.assertFalse(versions.is_newer("0.0.1796673638-g9f6950", "0.0.1796673638"))
        self.assertTrue(versions.is_newer("0.0.1796673638-g9f6950", "0.0.1796169676"))
        self.assertTrue(versions.is_newer("2.0.0", "2.0.0.beta.1"), "a dotted pre-release")
        self.assertTrue(versions.is_newer("0.87.0", "0.87.0.dev1"))

    def test_a_moved_source_is_said_once_and_its_return_too(self):
        def gone(url):
            import urllib.error
            raise urllib.error.HTTPError(url, 404, "Not Found", {}, None)

        def down(url):
            raise TimeoutError("timed out")

        agent = {"id": "cursor", "name": "Cursor", "level": 1, "source": {"type": "npm", "package": "x"}}
        moved = versions.check(dict(agent, verified=None), gone)
        self.assertTrue(moved["broken"])
        self.assertFalse(versions.check(dict(agent, verified=None), down)["broken"], "a hiccup isn't reported")
        opened = issues.plan(agent, moved, None, None)
        self.assertIn("version lookup failed", opened[0]["body"])
        issue = {"number": 4, "body": opened[0]["body"]}
        self.assertEqual(issues.plan(agent, moved, None, issue), [], "said once")
        back = issues.plan(agent, {"latest": "3.0", "newer": None, "verified": None}, None, issue)
        self.assertIn("works again", " ".join(a["body"] for a in back))

    def test_a_release_waits_for_the_checks_that_didnt_run(self):
        version = {"latest": "2.1.400", "verified": "2.1.332", "newer": True, "lines": []}
        agent = {"id": "claude", "name": "Claude Code", "level": 3}
        self.assertEqual(issues.plan(agent, version, None, None, planned=True), [])
        note = issues.plan(agent, version, None, None)[0]["body"]
        self.assertNotIn("manual check", note, "an agent CI runs never needs one")

    def test_a_closed_issue_keeps_its_noted_releases(self):
        version = {"latest": "1.0", "verified": None, "newer": None, "lines": []}
        agent = {"id": "cursor", "name": "Cursor", "level": 1}
        first = issues.plan(agent, version, None, None)[0]["body"]
        self.assertEqual(issues.plan(agent, version, None, None, closed={"number": 1, "body": first}), [])
        self.assertTrue(issues.plan(agent, dict(version, latest="1.1"), None, None, closed={"body": first}))

    def test_a_hand_edited_state_line_of_the_wrong_kind_reads_as_unset(self):
        for line in ('{"failing": null, "noted": null}', '{"failing": 3, "noted": "2.1.4"}', '[1]'):
            state = issues.read_state(f"<!-- agent-compat-state {line} -->")
            self.assertIsNone(state["failing"])
            self.assertEqual(state["noted"], [])

    def test_a_break_that_couldnt_show_is_refused_before_the_run(self):
        turns = check.PROFILES
        plan.check_break(REGISTRY, "claude:hook-event", turns)
        plan.check_break(REGISTRY, "kilo:plugin-api", turns)
        plan.check_break(REGISTRY, "", turns)
        for wanted in ("copilot:hook-event", "claude:plugin-api", "trae:hook-event", "claude:hook_event", "nope:x"):
            with self.subTest(wanted=wanted), self.assertRaises(SystemExit):
                plan.check_break(REGISTRY, wanted, turns)


if __name__ == "__main__":
    unittest.main()
