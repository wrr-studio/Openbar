# Releasing

Releases are built, signed and published by [the release workflow](../.github/workflows/release.yml) on GitHub's runners. Push a tag and it does the rest:

```sh
git tag v3.19.0 && git push origin v3.19.0                  # Mac
git tag windows-v1.16.0 && git push origin windows-v1.16.0  # Windows
git tag linux-v1.14.0 && git push origin linux-v1.14.0      # Linux
```

Before the tag, in a PR:

1. Move CHANGELOG.md's Unreleased entries under the new version (the Mac app shows CHANGELOG.md, so it has to be in the tagged commit).
2. Bump the versions (`Resources/Info.plist`, `Tests/SwitcherModelFeatureTests.swift`, for Windows `windows/package.json`, `tauri.conf.json`, `Cargo.toml`, `Cargo.lock`, and for Linux `tauri.linux.conf.json`).
3. Write the release notes in `docs/release-notes/<tag>.md`, one file per platform ([what goes in them](release-notes/README.md)). The Windows file is also what the installed app shows in its update prompt.
4. The README's download buttons show each platform's version: run `bash docs/assets/brand/source/site/build.sh buttons`, which reads the new versions from `Resources/Info.plist`, `windows/src-tauri/tauri.conf.json` and `windows/src-tauri/tauri.linux.conf.json` ([brand notes](assets/brand/README.md)), and commit the new `docs/assets/readme/download/*.png`.

Then tag the merged commit. The workflow refuses a tag whose version isn't the one in the app's files at that commit, or that has no notes. For each platform it builds the files, signs them with the update keys, checks every signature against the key the app ships with, installs and runs the result (the DMG's code signature and selftest on a Mac runner, both installers on Windows x64 and ARM, the `.deb` on a bare Ubuntu 22.04 and the AppImage), records a [build provenance attestation](https://docs.github.com/actions/security-for-github-actions/using-artifact-attestations) for each file, and publishes the release. The Mac release is marked Latest, the others are not.

To check a build before tagging, run the workflow by hand (**Actions › Release › Run workflow**) on main with the tag and **draft** on: it builds main and leaves a draft release that names the commit; publishing the draft creates the tag. Publish a Windows or Linux draft with `gh release edit <tag> --draft=false --latest=false` (or untick **Set as the latest release** on the page), so the Mac release stays Latest. A run by hand for a tag that exists retries it, as long as there is no release for it yet, draft or published. A release that is out is never replaced.

Only admins can create, move or delete the release tags (`v*`, `windows-v*`, `linux-v*`): the repository's "Release tags" ruleset. A tag run reads the signing keys, so whoever can push one can sign a release.

Push tags one or a few at a time: GitHub starts no run at all for a push of more than three tags at once (`git push --tags`).

Anyone can check that a file came from this repository's workflow, and from which commit:

```sh
gh attestation verify Openbar-3.19.0.dmg -R wrr-studio/OpenBar
```

After a release, point the package managers at it: `Tools/bump-packages.sh mac <version>` or `Tools/bump-packages.sh windows <version>` (below). The run's summary prints the command.

`Tools/release.sh --mac|--windows --notes-mac F --notes-windows F [--dry-run]` still builds, signs and publishes Mac and Windows releases from a Mac that has the keys in its keychain, for when GitHub's runners can't. It doesn't do Linux, and its files carry no attestation.

## What gets published

| Platform | Tag | Files |
| --- | --- | --- |
| Mac | `v<version>` | `Openbar-<version>.dmg`, `Openbar-<version>.dmg.sig` |
| Windows | `windows-v<version>` | `Openbar_<version>_{x64,arm64}-setup.exe`, their `.sig` files, `latest.json` |
| Linux | `linux-v<version>` | `Openbar_<version>_{amd64,arm64}.deb`, `Openbar-<version>-1.{x86_64,aarch64}.rpm`, `Openbar_<version>_{amd64,aarch64}.AppImage` |

The Mac's one-line install (`curl -fsSL https://openbar.run/install.sh | sh`, [Tools/install.sh](../Tools/install.sh)) takes the newest `v<version>` release that isn't a draft or a pre-release and has both `Openbar-<version>.dmg` and its `.sig`, so those names must stay. The release notes' install section lists the Mac in the same order as the README: Homebrew, the Terminal line, then the DMG.

A version with a hyphen (`3.6.0-beta.1`) is a beta; it goes out as a GitHub pre-release and reaches only people with beta updates on.

## Update keys

Installed copies refuse an update that isn't signed with these keys. Losing one means those copies can't update themselves any more, so keep a backup of both.

The workflow reads them, and the Mac signing certificate, from the secrets of the repository's `release` environment, which only tag runs and runs started by hand from main can read:

| Secret | What |
| --- | --- |
| `SIGNING_CERT_P12`, `SIGNING_CERT_PASSWORD` | the `Openbar Signing` certificate as a base64 `.p12`, and its password |
| `MAC_UPDATE_KEY` | the Mac update key, base64 of the raw Ed25519 private key (what the keychain item holds) |
| `TAURI_SIGNING_PRIVATE_KEY`, `TAURI_SIGNING_PRIVATE_KEY_PASSWORD` | the contents of `tauri-updater.key`, and its password |

`Tools/verify-update-signature.py mac|tauri <file> <file.sig>` checks a signature against the public key in the source, as the workflow does.

- **Mac:** an Ed25519 key in the login keychain (generic password, service `openbar-update-signing`). Its public half is `UpdateSignature.publicKeyBase64`. `swift Tools/sign-update.swift --public-key` prints it; `--generate` makes a new one on a new machine (and then the app must ship the new public key before releases signed with it can install). `PUBLIC_KEY` in `Tools/install.sh` must change with it; `Tests/InstallScriptTests.sh` fails while the two differ.
- **Windows:** the Tauri updater key at `~/.openbar-release/tauri-updater.key`, its password in the keychain (service `openbar-tauri-updater`). Its public half is `plugins.updater.pubkey` in `windows/src-tauri/tauri.conf.json`.

The Mac installer also requires the new app to be signed by the same certificate as the running one (`Openbar Signing`, or later an Apple Developer ID), so privacy permissions carry over.

## Package managers

`Tools/bump-packages.sh mac|windows <version>` points them at a published release. The release workflow leaves it to you (it needs push access to the tap and a winget-pkgs fork); `Tools/release.sh` runs it at the end. It runs on Linux too (`shasum` comes with Perl, on Arch in `/usr/bin/core_perl`):

- **Homebrew:** rewrites `Casks/openbar.rb` in [wrr-studio/homebrew-openbar](https://github.com/wrr-studio/homebrew-openbar) from `packaging/homebrew/openbar.rb`. The official homebrew/cask repository needs a notarized app; move there after notarization.
- **winget:** fills `packaging/winget/` and opens a PR to microsoft/winget-pkgs with [komac](https://github.com/russellbanks/Komac) (`brew install komac`, or its release binary) using `gh auth token`. Microsoft reviews it, which takes a day or more.

## openbar.run/install.sh

The site serves a copy of `Tools/install.sh`. After a change to the script is merged, bump `openbar.ref` in [openbar-site](https://github.com/wrr-studio/openbar-site), run `node scripts/install-sh.mjs --write` there and deploy; the site's build fails while its copy differs from the file at that ref.
