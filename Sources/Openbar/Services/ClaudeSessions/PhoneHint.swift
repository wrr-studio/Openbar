// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What an agent is told, out of sight, about a prompt that came from the
/// phone (#497): the person reads its replies there, can't open this
/// computer's links or files, and gets the pictures it names. Claude Code
/// hears it from its prompt hook; Codex, in a thread the island runs with no
/// terminal, as a second part of the prompt it is sent. The prompt itself
/// stays as the person wrote it, in the terminal and in the island. Kept in
/// step with sessions::phone_hint and phone_cases.json "hint".
enum PhoneHint {
    static let text = "The user sent this from their phone through Openbar (Telegram or Discord) and reads your replies "
        + "there, away from this computer. They can't open links or files that point at this computer (file://, "
        + "localhost, local paths). To show them an image, such as a screenshot of the result, save it as a PNG or "
        + "JPEG file and write its absolute path in your reply; Openbar sends that file to their phone. To send a PDF "
        + "or a text file (txt, log, md, csv, json, diff, patch) from the project's folder or a temp folder, link its "
        + "absolute path in Markdown, like [report](/absolute/path/report.pdf); Openbar sends it too."

    /// What the hint said before: an agent may give one back from an older
    /// prompt, and it never shows among the person's words either.
    static let earlier = [
        "The user sent this from their phone through Openbar (Telegram or Discord) and reads your replies there, away "
            + "from this computer. They can't open links or files that point at this computer (file://, localhost, local "
            + "paths). To show them an image, such as a screenshot of the result, save it as a PNG or JPEG file and write "
            + "its absolute path in your reply; Openbar sends that file to their phone.",
    ]

    /// Whether a prompt from the phone is told the hint: only while the
    /// phone gets the pictures the agent names, which Don't send code, Show
    /// previews off and a session on another host each stop.
    static func goes(hideCode: Bool, previews: Bool, remote: Bool) -> Bool {
        !hideCode && previews && !remote
    }

    /// Claude Code's answer to its UserPromptSubmit hook that adds what the
    /// model reads out of sight: the hint, the request for one sentence
    /// (#658), or both.
    static func hookReply(_ texts: [String]) -> Data {
        (try? JSONSerialization.data(
            withJSONObject: ["hookSpecificOutput": ["hookEventName": "UserPromptSubmit",
                                                    "additionalContext": texts.joined(separator: "\n\n")]],
            options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }

    /// The hint, when a Claude Code hook tells of the prompt of a session
    /// that the phone sent it in the last minute.
    static func hint(for payload: Data, origins: PhoneOrigins, now: Date = Date()) -> String? {
        guard !origins.isEmpty,
              let json = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any],
              json["hook_event_name"] as? String == "UserPromptSubmit",
              let session = json["session_id"] as? String, let prompt = json["prompt"] as? String,
              origins.take(session: session, prompt: prompt, at: now) else { return nil }
        return text
    }

    /// Whether a part of a prompt, as an agent gives it back, is what the
    /// island added, the hint or the request for one sentence (#658): it
    /// never shows among the person's words.
    static func isHint(_ text: String) -> Bool {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix(SessionSentence.request) {
            text = text.dropLast(SessionSentence.request.count).trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { return true }
        }
        return text == self.text || earlier.contains(text)
    }
}

/// The prompts the phone sent to sessions in the last minute, each told
/// once: the bridge notes one as it hands it over, and the session's prompt
/// hook takes it. Safe from any thread, as hooks are answered on their own.
final class PhoneOrigins: @unchecked Sendable {
    static let shared = PhoneOrigins()
    /// How long a prompt from the phone waits for its session's hook.
    static let validFor: TimeInterval = 60
    /// Prompts kept at most, should hooks never come.
    static let most = 32

    private struct Note {
        let session: String
        let text: String
        let at: Date
    }

    private let lock = NSLock()
    private var notes: [Note] = []

    var isEmpty: Bool { lock.withLock { notes.isEmpty } }

    func note(session: String, text: String, at now: Date = Date()) {
        lock.withLock {
            notes.removeAll { now.timeIntervalSince($0.at) > Self.validFor }
            notes.append(Note(session: session, text: Self.normalized(text), at: now))
            if notes.count > Self.most { notes.removeFirst(notes.count - Self.most) }
        }
    }

    /// A prompt that didn't reach its session after all: no hook comes for it.
    func forget(session: String, text: String) {
        let text = Self.normalized(text)
        lock.withLock {
            if let index = notes.lastIndex(where: { $0.session == session && $0.text == text }) { notes.remove(at: index) }
        }
    }

    /// Whether `prompt` is one the phone sent `session` in the last minute;
    /// told once, it's forgotten.
    func take(session: String, prompt: String, at now: Date = Date()) -> Bool {
        lock.withLock {
            notes.removeAll { now.timeIntervalSince($0.at) > Self.validFor }
            guard let index = notes.firstIndex(where: { $0.session == session && Self.matches(prompt, noted: $0.text) })
            else { return false }
            notes.remove(at: index)
            return true
        }
    }

    /// Words with every run of spaces and line breaks as one space.
    static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// A prompt as Claude Code hands it to its hook against what the phone
    /// sent (normalized): the same but for spacing, the labels of pasted
    /// pictures (`[Image #1]`, `[Image: /path]`), and pictures' paths after
    /// the words.
    static func matches(_ prompt: String, noted: String) -> Bool {
        let words = normalized(withoutImageLabels(prompt))
        if words == noted { return true }
        guard words.hasPrefix(noted) else { return false }
        let added = words.dropFirst(noted.count)
        guard noted.isEmpty || added.first == " " else { return false }
        return added.split(separator: " ").allSatisfy { isPath(String($0)) }
    }

    /// An absolute path, as a picture's is written after a prompt.
    private static func isPath(_ token: String) -> Bool {
        let bytes = Array(token.utf8)
        let drive = bytes.count > 2 && bytes[1] == UInt8(ascii: ":") && (bytes[2] == UInt8(ascii: "\\") || bytes[2] == UInt8(ascii: "/"))
        return token.hasPrefix("/") || token.hasPrefix("~/") || token.hasPrefix("\\\\") || drive
    }

    /// The text without pictures' labels: `[Image #N]` and `[Image: …]`, in
    /// any case.
    static func withoutImageLabels(_ text: String) -> String {
        let chars = Array(text)
        var out = ""
        var index = 0
        while index < chars.count {
            if chars[index] == "[", let end = imageLabelEnd(chars, from: index) {
                out.append(" ")
                index = end
            } else {
                out.append(chars[index])
                index += 1
            }
        }
        return out
    }

    /// Where a picture's label starting at `open` ends, if one does.
    private static func imageLabelEnd(_ chars: [Character], from open: Int) -> Int? {
        var index = open + 1
        for letter in "image" {
            guard index < chars.count, chars[index].lowercased() == String(letter) else { return nil }
            index += 1
        }
        while index < chars.count, chars[index].isWhitespace, !chars[index].isNewline { index += 1 }
        guard index < chars.count else { return nil }
        if chars[index] == ":" {
            // `[Image: /path]`, on one line.
            guard let close = chars[index...].firstIndex(where: { $0 == "]" || $0.isNewline }), chars[close] == "]"
            else { return nil }
            return close + 1
        }
        guard chars[index] == "#" else { return nil }
        index += 1
        let digits = index
        while index < chars.count, chars[index].isASCII, chars[index].isNumber { index += 1 }
        guard index > digits, index < chars.count, chars[index] == "]" else { return nil }
        return index + 1
    }
}
