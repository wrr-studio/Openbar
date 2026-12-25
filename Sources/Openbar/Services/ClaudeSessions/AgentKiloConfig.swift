// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Naming the island's plugin in Kilo Code's own settings (#640), as the
/// Windows and Linux app's `kilo_config.rs`.
///
/// A plugin file in Kilo's `plugins` folder makes Kilo install
/// `@kilocode/plugin` there (62 MB) the first time it starts, and every
/// session waits for it: a few seconds on a fast disk, minutes on Windows
/// with its antivirus reading each file. A plugin named in the global
/// settings' `plugin` list has no such wait, and Kilo Desktop keeps its own
/// plugins out of that folder for the same reason. The settings are the
/// person's, comments and all, so the text is changed only where the entry
/// goes, and only when it then reads as before plus that entry.
enum AgentKiloConfig {
    /// Kilo's global settings files, in the order it reads them: a list in a
    /// later one takes the place of an earlier one's.
    static let files = ["config.json", "kilo.json", "kilo.jsonc", "opencode.json", "opencode.jsonc"]

    /// The one Kilo makes itself when there is none.
    static let newFile = "kilo.jsonc"

    static let key = "plugin"

    /// The settings without their comments and trailing commas, or nil when
    /// they aren't an object. An empty file reads as an empty object.
    static func parse(_ text: String) -> [String: Any]? {
        guard let plain = plain(Array(text.utf8)) else { return nil }
        if plain.allSatisfy(isSpace) { return [:] }
        return (try? JSONSerialization.jsonObject(with: Data(plain))) as? [String: Any]
    }

    /// The plugins the settings name, or nil when they name them in no list.
    static func plugins(_ settings: [String: Any]) -> [String]? {
        (settings[key] as? [Any])?.compactMap { $0 as? String ?? ($0 as? [Any])?.first as? String }
    }

    /// The text with `entry` at the end of its `plugin` list, or nil when it
    /// can't be put there safely.
    static func adding(_ text: String, entry: String) -> String? {
        guard let before = parse(text) else { return nil }
        if plugins(before)?.contains(entry) == true { return text }
        let bytes = Array(text.utf8), literal = "\"\(entry)\""
        let changed: String
        if plain(bytes)?.allSatisfy(isSpace) == true {
            // Comments of the person's, if any, stay above it.
            var kept = bytes.dropFirst(bom(bytes)).allSatisfy(isSpace) ? "" : text
            if !kept.isEmpty, bytes.last != 0x0A { kept += eol(bytes) }
            changed = "\(kept){\n  \"\(key)\": [\(literal)]\n}\n"
        } else {
            guard let open = skip(bytes, bom(bytes)), let members = items(bytes, open) else { return nil }
            let line = eol(bytes)
            if let value = member(bytes, members) {
                guard let list = items(bytes, value) else { return nil }
                if let last = list.last {
                    let gap = ownLine(bytes, last.start).map { line + $0 } ?? " "
                    changed = insert(bytes, last.end, ",\(gap)\(literal)")
                } else {
                    changed = insert(bytes, value + 1, literal)
                }
            } else if let first = members.first {
                if let indent = ownLine(bytes, first.start) {
                    changed = insert(bytes, open + 1, "\(line)\(indent)\"\(key)\": [\(literal)],")
                } else {
                    changed = insert(bytes, open + 1, "\"\(key)\": [\(literal)], ")
                }
            } else {
                changed = insert(bytes, open + 1, "\(line)  \"\(key)\": [\(literal)]\(line)")
            }
        }
        var wanted = before
        guard var list = (before[key] ?? [Any]()) as? [Any] else { return nil }
        list.append(entry)
        wanted[key] = list
        return same(parse(changed), wanted) ? changed : nil
    }

    /// The text without `entry`, and without the list when that empties it and
    /// it wasn't the person's (`keepList`). Nil when it isn't there or can't
    /// be taken out safely.
    static func removing(_ text: String, entry: String, keepList: Bool = false) -> String? {
        let bytes = Array(text.utf8)
        guard let before = parse(text), var all = before[key] as? [Any],
              // The person may have given it options of its own.
              let at = all.firstIndex(where: { ($0 as? String ?? ($0 as? [Any])?.first as? String) == entry }),
              let open = skip(bytes, bom(bytes)), let members = items(bytes, open),
              let value = member(bytes, members) else { return nil }
        var wanted = before
        let changed: String?
        if all.count == 1, !keepList {
            guard let index = members.firstIndex(where: { $0.value == value }) else { return nil }
            wanted[key] = nil
            changed = cut(bytes, members, index)
        } else {
            all.remove(at: at)
            wanted[key] = all
            changed = items(bytes, value).flatMap { cut(bytes, $0, at) }
        }
        guard let changed, same(parse(changed), wanted) else { return nil }
        // Listed twice, it goes twice.
        return removing(changed, entry: entry, keepList: keepList) ?? changed
    }

    private static func same(_ one: [String: Any]?, _ other: [String: Any]) -> Bool {
        one.map { NSDictionary(dictionary: $0).isEqual(to: other) } ?? false
    }

    // MARK: The text

    /// One member of an object or element of a list: where it starts and
    /// ends, and for a member where its value starts.
    private struct Item {
        var start: Int
        var end: Int
        var value: Int?
    }

    private static func string(_ bytes: some Sequence<UInt8>) -> String { String(decoding: Array(bytes), as: UTF8.self) }

    private static func insert(_ bytes: [UInt8], _ at: Int, _ what: String) -> String {
        string(bytes[..<at] + Array(what.utf8) + bytes[at...])
    }

    /// Where the value of the settings' `plugin` starts. Of several, JSON's last counts.
    private static func member(_ bytes: [UInt8], _ members: [Item]) -> Int? {
        members.last { member in
            guard let end = stringEnd(bytes, member.start) else { return false }
            let name = try? JSONSerialization.jsonObject(with: Data(bytes[member.start..<end]), options: .fragmentsAllowed)
            return name as? String == key
        }?.value
    }

    /// The item taken out with one comma, and its line when it had it alone.
    private static func cut(_ bytes: [UInt8], _ items: [Item], _ index: Int) -> String? {
        var start = items[index].start, end = items[index].end
        guard let after = skip(bytes, end) else { return nil }
        var out = bytes
        if after < bytes.count, bytes[after] == UInt8(ascii: ",") {
            out.remove(at: after)
            if after == end {
                // The space that followed the comma goes too.
                while end < out.count, out[end] == UInt8(ascii: " ") { end += 1 }
            }
        } else if index > 0 {
            guard let comma = skip(bytes, items[index - 1].end), comma < bytes.count,
                  bytes[comma] == UInt8(ascii: ",") else { return nil }
            out.remove(at: comma)
            start -= 1
            end -= 1
            if start == comma + 1 { start = comma }
        }
        let newline = UInt8(ascii: "\n")
        if let before = out[..<start].lastIndex(of: newline), let next = out[end...].firstIndex(of: newline),
           out[(before + 1)..<start].allSatisfy(isSpace), out[end..<next].allSatisfy(isSpace) {
            start = before + 1
            end = next + 1
        }
        out.removeSubrange(start..<end)
        return string(out)
    }

    /// The indent of what starts at `at` when nothing stands before it on its line.
    private static func ownLine(_ bytes: [UInt8], _ at: Int) -> String? {
        guard let line = bytes[..<at].lastIndex(of: UInt8(ascii: "\n")) else { return nil }
        let indent = bytes[(line + 1)..<at]
        return indent.allSatisfy { $0 == 0x20 || $0 == 0x09 } ? string(indent) : nil
    }

    private static func eol(_ bytes: [UInt8]) -> String {
        zip(bytes, bytes.dropFirst()).contains { $0 == 0x0D && $1 == 0x0A } ? "\r\n" : "\n"
    }

    private static func bom(_ bytes: [UInt8]) -> Int { bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0 }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D }

    /// Past the space and comments at `at`; nil in a comment left open.
    private static func skip(_ bytes: [UInt8], _ from: Int) -> Int? {
        let slash = UInt8(ascii: "/"), star = UInt8(ascii: "*")
        var at = from
        while at < bytes.count {
            if isSpace(bytes[at]) {
                at += 1
            } else if bytes[at] == slash, at + 1 < bytes.count, bytes[at + 1] == slash {
                while at < bytes.count, bytes[at] != 0x0A { at += 1 }
            } else if bytes[at] == slash, at + 1 < bytes.count, bytes[at + 1] == star {
                at += 2
                while at + 1 < bytes.count, !(bytes[at] == star && bytes[at + 1] == slash) { at += 1 }
                guard at + 1 < bytes.count else { return nil }
                at += 2
            } else {
                return at
            }
        }
        return at
    }

    /// Past the string that starts at `at`.
    private static func stringEnd(_ bytes: [UInt8], _ from: Int) -> Int? {
        guard from < bytes.count, bytes[from] == UInt8(ascii: "\"") else { return nil }
        var at = from + 1
        while at < bytes.count {
            switch bytes[at] {
            case UInt8(ascii: "\\"): at += 2
            case UInt8(ascii: "\""): return at + 1
            default: at += 1
            }
        }
        return nil
    }

    private static func opens(_ byte: UInt8) -> Bool { byte == UInt8(ascii: "{") || byte == UInt8(ascii: "[") }
    private static func closes(_ byte: UInt8) -> Bool { byte == UInt8(ascii: "}") || byte == UInt8(ascii: "]") }

    /// Past the value that starts at `at`.
    private static func valueEnd(_ bytes: [UInt8], _ from: Int) -> Int? {
        guard from < bytes.count else { return nil }
        if bytes[from] == UInt8(ascii: "\"") { return stringEnd(bytes, from) }
        var at = from
        guard opens(bytes[from]) else {
            while at < bytes.count, !isSpace(bytes[at]), !closes(bytes[at]),
                  bytes[at] != UInt8(ascii: ","), bytes[at] != UInt8(ascii: "/") { at += 1 }
            return at > from ? at : nil
        }
        var depth = 0
        while let next = skip(bytes, at), next < bytes.count {
            at = next
            if bytes[at] == UInt8(ascii: "\"") {
                guard let end = stringEnd(bytes, at) else { return nil }
                at = end
                continue
            }
            if opens(bytes[at]) { depth += 1 }
            if closes(bytes[at]) { depth -= 1 }
            at += 1
            if depth == 0 { return at }
        }
        return nil
    }

    /// What the object or list that opens at `open` holds.
    private static func items(_ bytes: [UInt8], _ open: Int) -> [Item]? {
        guard open < bytes.count, opens(bytes[open]), var at = skip(bytes, open + 1) else { return nil }
        let object = bytes[open] == UInt8(ascii: "{")
        var out: [Item] = []
        while at < bytes.count {
            if closes(bytes[at]) { return out }
            let start = at
            var value: Int?
            if object {
                guard let name = stringEnd(bytes, at), let colon = skip(bytes, name), colon < bytes.count,
                      bytes[colon] == UInt8(ascii: ":"), let begins = skip(bytes, colon + 1) else { return nil }
                value = begins
                at = begins
            }
            guard let end = valueEnd(bytes, at), let next = skip(bytes, end) else { return nil }
            out.append(Item(start: start, end: end, value: value))
            at = next
            if at < bytes.count, bytes[at] == UInt8(ascii: ",") {
                guard let past = skip(bytes, at + 1) else { return nil }
                at = past
            }
        }
        return nil
    }

    /// The text as plain JSON: comments and trailing commas made spaces.
    private static func plain(_ bytes: [UInt8]) -> [UInt8]? {
        var out = bytes
        var at = bom(bytes)
        for i in 0..<at { out[i] = 0x20 }
        var comma: Int?
        while at < bytes.count {
            guard let next = skip(bytes, at) else { return nil }
            for i in at..<next where out[i] != 0x0A && out[i] != 0x0D { out[i] = 0x20 }
            at = next
            guard at < bytes.count else { break }
            if bytes[at] == UInt8(ascii: "\"") {
                guard let end = stringEnd(bytes, at) else { return nil }
                at = end
                comma = nil
                continue
            }
            if bytes[at] == UInt8(ascii: ",") {
                comma = at
            } else {
                if closes(bytes[at]), let comma { out[comma] = 0x20 }
                comma = nil
            }
            at += 1
        }
        return out
    }
}
