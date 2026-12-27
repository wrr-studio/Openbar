// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

SuperKeyMappingGuard.runIfRequestedAndExit()
// Mistral Vibe's server, relayed for the island: no preferences, no UI.
if VibeProxy.isRequested(by: CommandLine.arguments) {
    VibeProxy.runAndExit()
}
#if OPENBAR_DEVELOPMENT
// Before Defaults.register(), whose migrations write to the running build's
// preferences: the companion probe must leave them as they are.
if NotchCompanionProbe.isRequested(by: CommandLine.arguments) {
    NotchCompanionProbe.runAndExit()
}
// The session handoff's views on a sample session, drawn to PNGs (#404).
if NotchSessionHandoffProbe.isRequested(by: CommandLine.arguments) {
    NotchSessionHandoffProbe.runAndExit()
}
// One sentence for each finished turn, drawn to PNGs (#658).
if NotchSessionSentenceProbe.isRequested(by: CommandLine.arguments) {
    NotchSessionSentenceProbe.runAndExit()
}
// The strip that finishes a session's work, drawn to PNGs (#618).
if NotchSessionFinishProbe.isRequested(by: CommandLine.arguments) {
    NotchSessionFinishProbe.runAndExit()
}
// Pictures between a session and the person, drawn to PNGs (#659).
if SessionPicturesProbe.isRequested(by: CommandLine.arguments) {
    SessionPicturesProbe.runAndExit()
}
// What the island and Settings show of Grok, drawn to PNGs (#602).
if NotchGrokProbe.isRequested(by: CommandLine.arguments) {
    NotchGrokProbe.runAndExit()
}
// Editing shortcuts pressed on a reply box in the island's panel (#442).
if NotchReplyPasteProbe.isRequested(by: CommandLine.arguments) {
    NotchReplyPasteProbe.runAndExit()
}
// The AI page's cards on sample usage, in a window of their own.
if NotchAgentsUsageProbe.isRequested(by: CommandLine.arguments) {
    NotchAgentsUsageProbe.runAndExit()
}
#endif
Defaults.register()
NotchControlItem.keyboardLightIsSupported = { BrightnessService.keyboardLightIsSupported }
MouseAccelerationGuard.runIfRequestedAndExit()
MouseAccelerationService.recoverPendingAtLaunch()

if CommandLine.arguments.contains("--selftest") {
    SelfTest.runAndExit()
}
if CommandLine.arguments.contains("--sensors") {
    SensorDump.runAndExit()
}
if CommandLine.arguments.contains("--uninstall") {
    Uninstaller.runAndExit()
}

#if OPENBAR_DEVELOPMENT
// A probe mode on its own would otherwise launch the whole app, and TCC kills
// that from a shell whose host app lacks a Bluetooth usage description. The
// commands above come first, so `--selftest` beside a probe mode runs the
// selftest, not the probe.
if NotchPresentationProbe.isRequested(by: CommandLine.arguments) {
    NotchPresentationProbe.runAndExit()
}
#endif

// Bring settings, data and agent hooks over from the bundle ID this build had
// before Openbar's own, before any feature or window reads them.
LegacyIdentity.run()
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
