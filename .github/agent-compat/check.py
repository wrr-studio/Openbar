#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Levels 2 and 3 of the nightly agent check (#407), for one agent.

Level 2, install and load: the agent's newest release goes into a throwaway
HOME, Openbar's own installer (`openbar --agent-compat install`, the Rust
code the Linux app runs) puts its hooks, plugin or mod in, and the agent must
still accept them: it starts, its own config check passes where it has one,
the API names Openbar's plugin calls are still in the package, a headless
turn against the stand-in model (mock_model.py) reaches the stand-in island
(hook_listener.py), and Openbar's row still reads Installed afterwards.

Level 3, one real turn: the agent runs one prompt against the stand-in
model, which calls its shell tool to write a file. The events must reach the
stand-in island in order (session start, the permission request, the tool's
result, the end of the turn); Allow must let the command run and Deny must
stop it. No key and no paid model: the model is the local mock.

    python3 check.py <agent> --openbar <path to the app> --out result.json

AGENT_COMPAT_BREAK=<agent>:<how> breaks the setup on purpose, to prove a
failure is caught and reported (see docs/agent-compat.md).
"""
from __future__ import annotations

import argparse
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import hook_listener  # noqa: E402
import mock_model  # noqa: E402

ROOT = HERE.parents[1]
REGISTRY = ROOT / "docs" / "agent-compat.json"
VERSION = re.compile(r"\d+\.\d+(?:\.\d+)*(?:[-+][0-9A-Za-z.-]+)?")
# Words in an agent's output that say it didn't take Openbar's files.
TROUBLE = re.compile(
    r"(invalid (hook|config|settings|plugin|extension)|unknown hook|failed to load (plugin|extension|mod)|"
    r"(plugin|extension|mod|hook)s? (failed|error)|error (loading|parsing) (config|settings|hooks?|plugin)|"
    r"unrecognized (key|field|event)|schema validation)",
    re.IGNORECASE,
)


class StepFailed(Exception):
    def __init__(self, detail: str, log: str = ""):
        super().__init__(detail)
        self.detail, self.log = detail, log


class Run:
    """One agent's check: the throwaway HOME, its tools, its steps."""

    def __init__(self, agent: dict, openbar: str, root: Path, port: int, breaks: str | None):
        self.agent, self.openbar, self.port, self.breaks = agent, openbar, port, breaks
        self.root = root
        self.home = root / "home"
        self.prefix = root / "prefix"
        self.work = root / "work"
        for folder in (self.home, self.prefix / "bin", self.work):
            folder.mkdir(parents=True, exist_ok=True)
        self.steps: list[dict] = []
        self.version: str | None = None
        self.endpoint: str | None = None
        self.installed_file = ""
        self.env = self.make_env()

    def make_env(self) -> dict:
        keep = ("PATH", "LANG", "LC_ALL", "TERM", "USER", "LOGNAME", "SHELL", "TMPDIR", "CI",
                "GITHUB_ACTIONS", "RUNNER_TEMP", "npm_config_cache", "BUN_INSTALL_CACHE_DIR", "UV_CACHE_DIR", "PIP_CACHE_DIR",
                "CARGO_HOME", "RUSTUP_HOME")
        env = {k: v for k, v in os.environ.items() if k in keep}
        home = str(self.home)
        extra = [str(self.prefix / "bin"), f"{home}/.local/bin", f"{home}/.bun/bin", f"{home}/.npm-global/bin",
                 f"{home}/.cargo/bin", f"{home}/bin"]
        env.update(HOME=home, XDG_CONFIG_HOME=f"{home}/.config", XDG_DATA_HOME=f"{home}/.local/share",
                   XDG_STATE_HOME=f"{home}/.local/state", XDG_CACHE_HOME=f"{home}/.cache",
                   PATH=os.pathsep.join(extra + [env.get("PATH", "/usr/bin:/bin")]),
                   NO_COLOR="1", CI="1", DO_NOT_TRACK="1", DISABLE_AUTOUPDATER="1",
                   PREFIX=str(self.prefix), MOCK_BASE=f"http://127.0.0.1:{self.port}")
        return env

    # MARK: Running things

    def sh(self, command, timeout: int = 300, env: dict | None = None, cwd: Path | None = None,
           check: bool = True, stdin: str | None = None) -> subprocess.CompletedProcess:
        """Runs a command (a list, or a string for bash) in the throwaway HOME."""
        args = command if isinstance(command, list) else ["bash", "-c", command]
        try:
            done = subprocess.run(args, cwd=str(cwd or self.work), env=env or self.env, text=True,
                                  encoding="utf-8", errors="replace", capture_output=True, timeout=timeout,
                                  input=stdin, stdin=None if stdin is not None else subprocess.DEVNULL)
        except subprocess.TimeoutExpired as e:
            out = (e.stdout or b"").decode("utf-8", "replace") if isinstance(e.stdout, bytes) else (e.stdout or "")
            err = (e.stderr or b"").decode("utf-8", "replace") if isinstance(e.stderr, bytes) else (e.stderr or "")
            raise StepFailed(f"`{shown(args)}` ran out of time after {timeout} s", out + err)
        except FileNotFoundError as e:
            raise StepFailed(f"`{shown(args)}` could not start: {e}")
        if check and done.returncode != 0:
            raise StepFailed(f"`{shown(args)}` exited with {done.returncode}", done.stdout + done.stderr)
        return done

    def step(self, name: str, fn, *args):
        """Runs one step; a failure ends the check there."""
        started = time.time()
        try:
            detail = fn(*args) or ""
        except StepFailed as e:
            self.steps.append({"step": name, "ok": False, "detail": e.detail, "log": e.log[-20000:],
                               "seconds": round(time.time() - started, 1)})
            print(f"FAIL {name}: {e.detail}", flush=True)
            raise
        self.steps.append({"step": name, "ok": True, "detail": detail, "seconds": round(time.time() - started, 1)})
        print(f"ok   {name}{': ' + detail if detail else ''}", flush=True)

    def openbar_call(self, *args) -> dict:
        done = self.sh([self.openbar, "--agent-compat", *args], timeout=60)
        try:
            line = json.loads(done.stdout.strip().splitlines()[-1])
        except (ValueError, IndexError):
            raise StepFailed("Openbar's answer was not JSON", done.stdout + done.stderr)
        self.endpoint = line.get("endpoint") or self.endpoint
        return line

    # MARK: Level 2

    def install(self):
        spec = self.agent["install"]
        if "npm" in spec:
            packages = spec["npm"] if isinstance(spec["npm"], list) else [spec["npm"]]
            self.sh(["npm", "install", "-g", "--no-fund", "--no-audit", "--prefix", str(self.prefix),
                     *[p if re.search(r".@", p) else f"{p}@latest" for p in packages]], timeout=600)
        elif "pypi" in spec:
            python = ["--python", spec["python"]] if spec.get("python") else []
            env = dict(self.env, UV_TOOL_DIR=str(self.prefix / "uv-tools"), UV_TOOL_BIN_DIR=str(self.prefix / "bin"))
            self.sh(["uv", "tool", "install", *python, spec["pypi"]], timeout=900, env=env)
        elif "script" in spec:
            self.sh(spec["script"], timeout=900)
        else:
            raise StepFailed(f"no way to install {self.agent['id']}")
        if not shutil.which(self.agent["bin"], path=self.env["PATH"]):
            raise StepFailed(f"`{self.agent['bin']}` is not on PATH after installing")
        return shutil.which(self.agent["bin"], path=self.env["PATH"])

    def start(self):
        done = self.sh(self.agent.get("version") or [self.agent["bin"], "--version"], timeout=120)
        found = VERSION.search(done.stdout + "\n" + done.stderr)
        if not found:
            raise StepFailed("no version in its output", done.stdout + done.stderr)
        self.version = found.group(0)
        return self.version

    def openbar_install(self):
        profile = PROFILES.get(self.agent["id"])
        if profile and profile.get("prepare"):
            profile["prepare"](self)
        folder = self.folder()
        args = ["install", self.key()] + (["--folder", str(folder)] if folder else [])
        line = self.openbar_call(*args)
        if folder and self.agent.get("trust"):
            line = self.openbar_call("trust", self.key(), "--folder", str(folder))
        if line["state"].get("kind") != "installed":
            raise StepFailed(f"the Hooks page would show {line['state']}", json.dumps(line))
        self.installed_file = line.get("file") or ""
        self.apply_break()
        return line.get("file") or ""

    def key(self) -> str:
        """The agent as Openbar names it (OpenCode 2 is Openbar's `opencode`)."""
        return self.agent.get("openbarAgent", self.agent["id"])

    def folder(self) -> Path | None:
        """The config folder Openbar is given, for an agent whose own home
        it leaves alone (Codex's: the island hears it through its server)."""
        folder = self.agent.get("folder")
        return Path(folder.replace("~", str(self.home), 1)) if folder else None

    def accepts(self):
        """The agent starts with Openbar's files in place, and its own checks
        of its config pass."""
        said = []
        checks = self.agent.get("checks") or [{"run": self.agent.get("version") or [self.agent["bin"], "--version"]}]
        for check in checks:
            done = self.sh(check["run"], timeout=check.get("timeout", 120), check=False)
            output = done.stdout + done.stderr
            ok_codes = check.get("codes", [0])
            if done.returncode not in ok_codes:
                raise StepFailed(f"`{shown(check['run'])}` exited with {done.returncode}", output)
            if check.get("expect") and not re.search(check["expect"], output, re.IGNORECASE | re.MULTILINE):
                raise StepFailed(f"`{shown(check['run'])}` did not say /{check['expect']}/", output)
            if check.get("reject", TROUBLE.pattern) and re.search(check.get("reject", TROUBLE.pattern), output,
                                                                    re.IGNORECASE):
                raise StepFailed(f"`{shown(check['run'])}` complained about the config", output)
            said.append(shown(check["run"]))
        return ", ".join(said)

    def plugin_api(self):
        """Every API name Openbar's plugin calls is still in the package."""
        plugin = self.agent["plugin"]
        names = list(plugin["names"])
        if self.breaks == "plugin-api":
            names.append("openbarCompatNameThatDoesNotExist")
        roots = [self.package_root(p) for p in plugin.get("packages") or []]
        for spec in plugin.get("fetch") or []:
            roots.append(self.fetch_package(spec.replace("{version}", self.version or "latest")))
        if not roots:
            roots = [self.prefix]
        missing = [n for n in names if not any(contains(root, n) for root in roots)]
        if missing:
            raise StepFailed("not in the package any more: " + ", ".join(missing),
                             "searched: " + ", ".join(str(r) for r in roots))
        return f"{len(names)} names found"

    def package_root(self, package: str) -> Path:
        """An installed package's folder; the whole prefix when it isn't found."""
        for base in (self.prefix / "lib" / "node_modules", self.prefix / "node_modules", self.prefix / "uv-tools"):
            if (base / package).exists():
                return base / package
        return self.prefix

    def fetch_package(self, spec: str) -> Path:
        """An npm package's files, unpacked without running anything; the
        latest release when the agent's own version of it isn't published."""
        folder = self.root / "packages" / re.sub(r"[^a-z0-9]+", "-", spec.lower())
        folder.mkdir(parents=True, exist_ok=True)
        name = spec if re.search(r".@", spec) else f"{spec}@latest"
        try:
            done = self.sh(["npm", "pack", "--silent", name, "--pack-destination", str(folder)], timeout=300)
        except StepFailed:
            bare = name.rsplit("@", 1)[0]
            done = self.sh(["npm", "pack", "--silent", f"{bare}@latest", "--pack-destination", str(folder)],
                           timeout=300)
        tarball = folder / done.stdout.strip().splitlines()[-1]
        self.sh(["tar", "-xzf", str(tarball), "-C", str(folder)], timeout=120)
        return folder

    def still_installed(self):
        """The agent ran and Openbar's row still reads Installed: the agent
        didn't drop or rewrite what Openbar put in."""
        folder = self.folder()
        line = self.openbar_call("state", self.key(), *(["--folder", str(folder)] if folder else []))
        if self.breaks == "hook-event":
            return "skipped: the setup was broken on purpose"
        if line["state"].get("kind") != "installed":
            raise StepFailed(f"after the agent ran, the Hooks page would show {line['state']}", json.dumps(line))
        return "installed"

    # MARK: Breaking it on purpose

    def apply_break(self):
        """AGENT_COMPAT_BREAK=<agent>:hook-event renames an event the turn
        must hear in what Openbar wrote, as an agent renaming its event would
        look."""
        if self.breaks != "hook-event":
            return
        folder = self.folder()
        file = Path(self.openbar_call("state", self.key(),
                                      *(["--folder", str(folder)] if folder else [])).get("file") or "")
        text = file.read_text(encoding="utf-8")
        # An event the agent's turn must hear: in a hooks file by its name, in
        # a plugin by the agent's own event that the plugin turns into it.
        profile = PROFILES.get(self.agent["id"], {})
        wanted = ["PermissionRequest"] if self.agent.get("level", 1) >= 3 else []
        wanted += [e for e in profile.get("expect", []) if e != "SessionStart"]
        wanted += ["session.created", "session_start", "session.start"]
        for old in wanted:
            if old in text:
                file.write_text(text.replace(old, old + "Renamed"), encoding="utf-8")
                print(f"broke the setup on purpose: {old} -> {old}Renamed in {file}", flush=True)
                return
        raise StepFailed(f"nothing to rename in {file}")

    # MARK: Turns against the stand-in model

    def turn(self, decision: str) -> list[str]:
        """One headless turn; returns the events the stand-in island heard."""
        profile = PROFILES[self.agent["id"]]
        if (self.work / "openbar-compat.txt").exists():
            (self.work / "openbar-compat.txt").unlink()
        server = mock_model.serve(self.port, str(self.root / f"requests-{decision}.jsonl"))
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        listener = hook_listener.Listener(self.endpoint, decision).start()
        try:
            done = self.sh(profile["command"](self), timeout=profile.get("timeout", 240), check=False,
                           env=dict(self.env, **profile.get("env", lambda r: {})(self)))
            time.sleep(1.5)  # the last hooks finish after the agent exits
        finally:
            listener.stop()
            server.shutdown()
            server.server_close()
            # Kept for the run's artifacts, a turn that ran out of time too.
            listener.dump(self.root / f"events-{decision}.jsonl")
        names = listener.names()
        self.last_output = done.stdout + done.stderr
        return names

    def headless(self):
        """Level 2's turn: the agent loads Openbar's files and they report."""
        names = self.turn("allow")
        expected = PROFILES[self.agent["id"]]["expect"]
        missing = hook_listener.in_order(names, expected)
        if missing:
            raise StepFailed(f"the island never heard `{missing}` (heard: {', '.join(f'`{n}`' for n in names) or 'nothing'})",
                             self.last_output)
        return " → ".join(names)

    def line_reaches(self):
        """The island's words for a prompt (#658) reach the model: they are in
        what the agent sent it, as the person's or the system's."""
        log = self.root / "requests-allow.jsonl"
        sent = log.read_text(encoding="utf-8") if log.exists() else ""
        # Its first sentence: an agent may escape or wrap the rest.
        if hook_listener.REQUEST.split(". ")[0] not in sent:
            raise StepFailed("the request for a last line never reached the model", self.last_output)
        return "in the model's request"

    def allow_turn(self):
        names = self.turn("allow")
        expected = PROFILES[self.agent["id"]]["permission"]
        missing = hook_listener.in_order(names, expected)
        if missing:
            raise StepFailed(f"events out of order or missing: no `{missing}` after the ones before it "
                             f"(heard: {', '.join(f'`{n}`' for n in names) or 'nothing'})", self.last_output)
        if not (self.work / "openbar-compat.txt").exists():
            raise StepFailed("Allow from the island did not let the command run", self.last_output)
        return " → ".join(names)

    def deny_turn(self):
        names = self.turn("deny")
        asks = PROFILES[self.agent["id"]]["permission"]
        asks = next((n for n in asks if n.lower().startswith("permission")), "PermissionRequest")
        if asks not in names:
            raise StepFailed(f"no permission request reached the island (heard: {', '.join(f'`{n}`' for n in names) or 'nothing'})",
                             self.last_output)
        if (self.work / "openbar-compat.txt").exists():
            raise StepFailed("Deny from the island did not stop the command", self.last_output)
        return "the command did not run"


def contains(root: Path, name: str) -> bool:
    """Whether any file under `root` holds `name` (binaries too: a compiled
    agent carries its sources' names)."""
    needle = name.encode()
    if root.is_file():
        files = [root]
    else:
        files = (p for p in root.rglob("*") if p.is_file() and not p.is_symlink())
    for file in files:
        try:
            if file.stat().st_size > 400 * 1024 * 1024:
                continue
            with open(file, "rb") as f:
                if needle in f.read():
                    return True
        except OSError:
            continue
    return False


def shown(args) -> str:
    return args[-1] if isinstance(args, list) and args[:2] == ["bash", "-c"] else \
        " ".join(shlex.quote(str(a)) for a in args)


# MARK: Agents' headless turns


def write(path: Path, text: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def claude_prepare(run: Run):
    # A first start would ask about the theme and the key; these say it's done.
    write(run.home / ".claude.json", json.dumps({"hasCompletedOnboarding": True, "lastOnboardingVersion": "9.9.9",
                                                  "bypassPermissionsModeAccepted": False}))


def codex_prepare(run: Run):
    write(run.home / ".codex" / "config.toml", f"""model = "gpt-5.5"
model_provider = "openbar_mock"
approval_policy = "on-request"
sandbox_mode = "read-only"

[model_providers.openbar_mock]
name = "Openbar stand-in model"
base_url = "{run.env['MOCK_BASE']}/v1"
wire_api = "responses"

[features]
code_mode = false
""")


def gemini_prepare(run: Run):
    # The key is the stand-in's; the base URL sends every call to it.
    write(run.home / ".gemini" / "settings.json", json.dumps({"security": {"auth": {"selectedType": "gemini-api-key"}}}))


def opencode_config(run: Run, ask: bool = False) -> str:
    """OpenCode's config (and Kilo Code's and MiMo Code's, forks of it):
    the stand-in model as an OpenAI-compatible provider, shell allowed, or
    asked about for a turn the island answers."""
    rule = "ask" if ask else "allow"
    return json.dumps({
        "provider": {"mock": {"npm": "@ai-sdk/openai-compatible", "name": "Openbar stand-in",
                              "options": {"baseURL": f"{run.env['MOCK_BASE']}/v1", "apiKey": "openbar-mock"},
                              "models": {"m": {"name": "m", "tool_call": True}}}},
        "model": "mock/m", "permission": {"bash": rule, "edit": rule},
        "autoupdate": False, "share": "disabled",
    })


def pi_prepare(run: Run):
    write(run.home / ".pi" / "agent" / "models.json", json.dumps({"providers": {"mock": {
        "baseUrl": f"{run.env['MOCK_BASE']}/v1", "api": "openai-completions", "apiKey": "openbar-mock",
        "models": [{"id": "m"}]}}}))


def traecli_prepare(run: Run):
    # TRAE CLI is a fork of Codex: the stand-in as its model provider. Openbar's
    # trust goes into this same file after it.
    write(run.home / ".trae" / "traecli.toml", f"""model = "gpt-5.5"
model_provider = "openbar_mock"
approval_policy = "on-request"
sandbox_mode = "danger-full-access"

[model_providers.openbar_mock]
name = "Openbar stand-in model"
base_url = "{run.env['MOCK_BASE']}/v1"
wire_api = "responses"
""")


def ohmypi_prepare(run: Run):
    write(run.home / ".omp" / "agent" / "models.yml", f"""providers:
  mock:
    baseUrl: {run.env['MOCK_BASE']}/v1
    api: openai-completions
    apiKey: openbar-mock
    models:
      - id: m
""")


def qwen_prepare(run: Run):
    write(run.home / ".qwen" / "settings.json", json.dumps({"security": {"auth": {"selectedType": "openai"}}}))


def codex_app_server(run: Run) -> str:
    """The island hears Codex's own home through its app-server, not hooks:
    Openbar's own client (`openbar --codex-probe`) must still join Codex's
    daemon, introduce itself and list the loaded threads."""
    env = dict(run.env, CODEX_HOME=str(run.home / ".codex"))
    run.sh(["codex", "app-server", "daemon", "start"], timeout=120, env=env)
    try:
        done = run.sh([run.openbar, "--codex-probe"], timeout=60, env=env, check=False)
    finally:
        run.sh(["codex", "app-server", "daemon", "stop"], timeout=60, env=env, check=False)
    said = done.stdout + done.stderr
    for request, what in ((1, "initialize"), (2, "thread/loaded/list")):
        if not re.search(rf'^<- \{{"id":{request},"result"', said, re.MULTILINE):
            raise StepFailed(f"Codex's app-server didn't answer Openbar's {what}", said)
    return "initialize and thread/loaded/list answered"


CLAUDE_EVENTS = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "PostToolUse", "Stop"]
# What a plugin of OpenCode's kind tells the island of one turn. Each event goes
# on its own connection, and Pi 1.10 starts the session and the turn in the same
# moment, so `created` and `prompt` can land either way round; the island takes
# them in any order (it makes the session on whichever comes first).
PLUGIN_EVENTS = [("created", "prompt"), "tool"]
PROMPT = "Write openbar-compat.txt"
OPENAI_ENV = lambda r: {"OPENAI_BASE_URL": f"{r.env['MOCK_BASE']}/v1", "OPENAI_API_KEY": "openbar-mock",  # noqa: E731
                        "OPENAI_MODEL": "m"}

PROFILES: dict[str, dict] = {
    "claude": {
        "prepare": claude_prepare,
        "env": lambda r: {"ANTHROPIC_BASE_URL": r.env["MOCK_BASE"], "ANTHROPIC_API_KEY": "sk-ant-openbar-mock",
                          "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1", "DISABLE_TELEMETRY": "1"},
        "command": lambda r: ["claude", "-p", "Write openbar-compat.txt", "--output-format", "json"],
        "expect": ["SessionStart", "UserPromptSubmit", "Stop"],
        "permission": CLAUDE_EVENTS,
        "line": True,
    },
    "gemini": {
        "prepare": gemini_prepare,
        "env": lambda r: {"GEMINI_API_KEY": "openbar-mock", "GOOGLE_GEMINI_BASE_URL": r.env["MOCK_BASE"],
                          "GEMINI_CLI_TRUST_WORKSPACE": "true"},
        "command": lambda r: ["gemini", "-p", PROMPT, "--output-format", "json", "--yolo"],
        "expect": ["SessionStart", "BeforeAgent", "BeforeTool", "AfterTool", "AfterAgent"],
        "line": True,
    },
    "opencode": {
        "prepare": lambda r: write(r.home / ".config" / "opencode" / "opencode.json", opencode_config(r)),
        "command": lambda r: ["opencode", "run", PROMPT],
        "expect": PLUGIN_EVENTS,
        "line": True,
    },
    # OpenCode 2's turn goes through its background server, where a request
    # waits for the island as it does in OpenCode's terminal UI and app; `opencode
    # run` turns every one down itself (#424).
    "opencode-v2": {
        "prepare": lambda r: write(r.home / ".config" / "opencode" / "opencode.json", opencode_config(r, ask=True)),
        "command": lambda r: [sys.executable, "-I", str(HERE / "opencode_turn.py"), PROMPT],
        "expect": PLUGIN_EVENTS,
        "permission": ["created", "prompt", "permission", "tool"],
        # Starting the server and the turn's own wait, with room to stop the server after.
        "timeout": 360,
    },
    "kilo": {
        "prepare": lambda r: write(r.home / ".config" / "kilo" / "kilo.json", opencode_config(r)),
        "command": lambda r: ["kilo", "run", PROMPT],
        "expect": PLUGIN_EVENTS,
        "line": True,
    },
    "mimo": {
        "prepare": lambda r: write(r.home / ".config" / "mimocode" / "mimocode.json", opencode_config(r)),
        "command": lambda r: ["mimo", "run", PROMPT],
        "expect": PLUGIN_EVENTS,
        "line": True,
    },
    # Pi and Oh My Pi ask for a last line only in their terminal UI, which says
    # so to the plugin: these turns have none.
    "pi": {
        "prepare": pi_prepare,
        "command": lambda r: ["pi", "-p", PROMPT, "--provider", "mock", "--model", "m"],
        "expect": PLUGIN_EVENTS,
    },
    # Its hooks run only once trusted, so this also checks Openbar's trust
    # hashes against TRAE CLI's own.
    "traecli": {
        "prepare": traecli_prepare,
        "command": lambda r: ["traecli", "exec", "--skip-git-repo-check", PROMPT],
        "expect": ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop"],
        "line": True,
    },
    "ohmypi": {
        "prepare": ohmypi_prepare,
        "command": lambda r: ["omp", "-p", "--model", "mock/m", PROMPT],
        "expect": ["created", "tool"],
    },
    # Amp runs a thread only with an account; its own plugin runner loads
    # Openbar's plugin and hands it an event without one.
    "amp": {
        "command": lambda r: ["amp", "plugins", "exec", r.installed_file, "session.start",
                              "--data", json.dumps({"thread": {"id": "T-openbar-compat"}})],
        "expect": ["created"],
    },
    "qwen": {
        "prepare": qwen_prepare,
        "env": OPENAI_ENV,
        "command": lambda r: ["qwen", "-p", PROMPT, "--yolo"],
        "expect": ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop"],
        "line": True,
    },
    "codebuddy": {
        "env": lambda r: {"CODEBUDDY_API_KEY": "openbar-mock", "CODEBUDDY_BASE_URL": f"{r.env['MOCK_BASE']}/v1"},
        "command": lambda r: ["codebuddy", "-p", PROMPT, "--dangerously-skip-permissions"],
        "expect": ["UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop"],
        "line": True,
    },
    "codex": {
        "prepare": codex_prepare,
        "env": lambda r: {"CODEX_HOME": str(r.home / ".codex")},
        "command": lambda r: ["codex", "exec", "--skip-git-repo-check", "Write openbar-compat.txt"],
        "extra": [("app-server: Openbar's client joins", codex_app_server)],
        "expect": ["SessionStart", "UserPromptSubmit", "Stop"],
        "permission": CLAUDE_EVENTS,
        "line": True,
    },
}


# MARK: The whole check


def run_checks(agent: dict, openbar: str, root: Path, port: int, breaks: str | None) -> dict:
    run = Run(agent, openbar, root, port, breaks)
    profile = PROFILES.get(agent["id"], {})
    level = agent.get("level", 1)
    failed = None
    try:
        run.step("install", run.install)
        run.step("start", run.start)
        # Cline, Goose and Aider get nothing from Openbar: it reads what they keep.
        installs = agent.get("openbarInstalls", True)
        if installs:
            run.step("openbar install", run.openbar_install)
            run.step("agent starts with Openbar's files", run.accepts)
        if agent.get("plugin"):
            run.step("plugin API names", run.plugin_api)
        for name, fn in profile.get("extra", []):
            run.step(name, fn, run)
        if profile.get("command") and level >= 3:
            run.step("turn: events and Allow", run.allow_turn)
            run.step("turn: Deny", run.deny_turn)
        elif profile.get("command"):
            run.step("headless turn reaches the island", run.headless)
        if profile.get("line"):
            run.step("the request for a last line reaches the model", run.line_reaches)
        if installs:
            run.step("still installed", run.still_installed)
    except StepFailed:
        failed = next(s for s in run.steps if not s["ok"])
    except Exception as e:  # a bug of the check's own still says where it stopped  # noqa: BLE001
        import traceback
        failed = {"step": "the check itself", "ok": False, "detail": f"{type(e).__name__}: {e}",
                  "log": traceback.format_exc()}
        run.steps.append(failed)
    return {"id": agent["id"], "name": agent["name"], "level": level, "version": run.version,
            "steps": run.steps, "failed": failed}


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("agent")
    parser.add_argument("--openbar", required=True, help="the Linux app's executable")
    parser.add_argument("--out", required=True)
    parser.add_argument("--registry", default=str(REGISTRY))
    parser.add_argument("--port", type=int, default=18407)
    parser.add_argument("--keep", help="a folder to keep the throwaway HOME in")
    args = parser.parse_args(argv)
    registry = json.loads(Path(args.registry).read_text(encoding="utf-8"))
    agent = next((a for a in registry["agents"] if a["id"] == args.agent), None)
    if agent is None:
        print(f"no agent {args.agent} in {args.registry}", file=sys.stderr)
        return 2
    breaks = None
    wanted = os.environ.get("AGENT_COMPAT_BREAK", "")
    if wanted.startswith(agent["id"] + ":"):
        breaks = wanted.split(":", 1)[1]
    root = Path(args.keep) if args.keep else Path(tempfile.mkdtemp(prefix=f"agent-compat-{agent['id']}-"))
    root.mkdir(parents=True, exist_ok=True)
    result = run_checks(agent, os.path.abspath(args.openbar), root, args.port, breaks)
    if breaks:
        result["broken"] = breaks
    Path(args.out).write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(f"{agent['id']}: {'FAILED at ' + result['failed']['step'] if result['failed'] else 'passed'}", flush=True)
    # The report step decides what a failure means; the job itself fails too,
    # so the run shows red.
    return 1 if result["failed"] else 0


if __name__ == "__main__":
    sys.exit(main())
