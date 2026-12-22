# Security policy

Openbar runs on your machine, talks to coding agents over local sockets and can answer their permission prompts. A bug that lets something else answer those prompts, read session content, or misuse the app's macOS or Windows permissions is a security bug. Please treat it as one.

## Reporting a vulnerability

Report it privately. Don't open a public issue, pull request or discussion.

**[Open a private security advisory](https://github.com/wrr-studio/OpenBar/security/advisories/new)**

Only you and the maintainers can see it. Please include:

- what the issue is and what an attacker could do with it,
- steps to reproduce, or a proof of concept,
- the commit or Windows release you tested, your OS version, and the agent and its version if Sessions is involved.

## What to expect

This is a community project looked after on a best-effort basis. You'll get a reply as soon as possible, and a fix lands on `main` before the issue is discussed in public. Reporters are credited if they want to be.

## Supported versions

Fixes land on `main` and in the next release. Please check that the issue still happens on the latest release or `main`.

Every file on a release page is built and signed by the [release workflow](.github/workflows/release.yml) on GitHub's runners, from the commit its tag names. To check that a download came from there, and from which commit:

```sh
gh attestation verify Openbar-3.19.0.dmg -R wrr-studio/OpenBar
```

## Scope

In scope:

- the local hook socket, Codex app-server and OpenCode plugin bridges, and anything that decides which agent request gets which answer;
- reading or keeping session content beyond what [the privacy notes](docs/PRIVACY.md) describe;
- the Windows installer and its elevated helper tasks;
- the Mac install script (`Tools/install.sh`, served as openbar.run/install.sh) and its signature check.

Out of scope: bugs in the agents themselves (Claude Code, Codex and the rest) and in outside services the app only talks to. Please report those to their makers.
