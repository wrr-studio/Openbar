# Release notes

One file per release, named after its tag: `v<version>.md` (Mac), `windows-v<version>.md`, `linux-v<version>.md`. The [release workflow](../../.github/workflows/release.yml) uses the file as the release's text, and won't release a tag without one. Write them in the version bump PR ([RELEASING.md](../RELEASING.md)).

Each file is what people read on the release page, so it stands on its own:

- an optional picture of what's new at the top, from `docs/assets/releases/`, by a raw URL at a commit (a relative path doesn't work on a release page);
- **Install**: what the platform needs, then the ways to get it in the README's order (Mac: Homebrew, the Terminal line, the DMG);
- **New since \<last version\>**: what changed for people on that platform, from CHANGELOG.md. A change behind a platform check belongs only in that platform's notes; shared island and Settings code ships everywhere.

The Windows file is also the text of the installed app's update prompt (`latest.json`), and the Mac app shows the release's text in its own prompt, so keep install steps for a first install short.
