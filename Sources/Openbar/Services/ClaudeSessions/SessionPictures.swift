// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import AppKit
import ImageIO

/// The pictures an agent made, for its session's page (#659): those a turn's
/// replies name and those its commands made, by the phone's rule, never a
/// hidden file or one named like a secret. When a turn ends only their size
/// and date are noted; a picture is read when the page shows it, and one
/// changed since then says so. Kept in step with sessions/pictures.rs.
enum SessionPictures {
    /// A bigger picture stays where it is, as for the phone.
    static let maxBytes = PhoneImages.maxBytes

    struct Noted: Equatable {
        let path: String
        let size: Int
        let modified: Date?
        var name: String { (path as NSString).lastPathComponent }
    }

    /// One picture as the page shows it.
    struct Shown: Identifiable {
        let path: String
        /// Nil when it is gone, too big by now or no picture.
        let image: NSImage?
        /// Its own pixels, for two that can lie on top of each other.
        let pixels: CGSize
        /// The file isn't the one the turn ended with.
        let changed: Bool
        /// It plays: a GIF of more than one frame.
        let moves: Bool
        var id: String { path }
        var name: String { (path as NSString).lastPathComponent }
    }

    private struct Turn {
        let began: Date
        let pictures: [Noted]
    }

    private static let lock = NSLock()
    private static var turns: [String: Turn] = [:]

    /// The turn whose pictures a session at rest shows.
    static func turn(of session: ClaudeSession) -> Date? {
        guard session.phase == .finished || session.phase == .idle, session.host.remoteAlias == nil else { return nil }
        return session.turnStarted
    }

    // MARK: When a turn ends

    /// Notes the pictures of turns that just ended, off this thread. With
    /// previews off it notes nothing and lets go of what was.
    static func follow(_ sessions: [ClaudeSession], previews: Bool) {
        lock.lock()
        guard previews else {
            turns = [:]
            lock.unlock()
            return
        }
        let listed = Set(sessions.map(\.id))
        turns = turns.filter { listed.contains($0.key) }
        let ended = sessions.filter { session in
            guard session.id != ClaudeSessionSample.id, let began = turn(of: session) else { return false }
            return turns[session.id]?.began != began
        }
        lock.unlock()
        guard !ended.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async { ended.forEach(note) }
    }

    private static func note(_ session: ClaudeSession) {
        guard let began = turn(of: session) else { return }
        lock.lock()
        let known = turns[session.id]?.began == began
        lock.unlock()
        // The page may have asked first: what it was told stays.
        guard !known else { return }
        let pictures = find(session, home: NSHomeDirectory())
        lock.lock(); defer { lock.unlock() }
        if turns[session.id]?.began != began { turns[session.id] = Turn(began: began, pictures: pictures) }
    }

    /// The turn's pictures that are there: the first four, none twice under two names.
    static func find(_ session: ClaudeSession, home: String) -> [Noted] {
        var found: [Noted] = []
        var real = Set<String>()
        for (path, since) in PhoneImages.turnFiles(of: session, home: home) {
            guard found.count < PhoneImages.most else { break }
            guard let noted = stat(path, since: since), !PhoneFiles.pictureIsPrivate(path, cwd: session.cwd, home: home) else { continue }
            if real.insert(URL(fileURLWithPath: path).resolvingSymlinksInPath().path).inserted { found.append(noted) }
        }
        return found
    }

    private static func stat(_ path: String, since: Date?) -> Noted? {
        // The file itself, not a link's own size and date.
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]),
              values.isRegularFile == true, let size = values.fileSize, size <= maxBytes else { return nil }
        if let since, let modified = values.contentModificationDate, modified < since { return nil }
        // One still empty is being written: listed, and read when it is shown.
        return Noted(path: path, size: size, modified: values.contentModificationDate)
    }

    /// The pictures of the session's last turn, while it rests.
    static func list(_ session: ClaudeSession) -> [Noted] {
        note(session)
        guard let began = turn(of: session) else { return [] }
        lock.lock(); defer { lock.unlock() }
        return turns[session.id].flatMap { $0.began == began ? $0.pictures : nil } ?? []
    }

    // MARK: On the page

    static func read(_ noted: Noted) -> Shown {
        let gone = Shown(path: noted.path, image: nil, pixels: .zero, changed: false, moves: false)
        guard let now = stat(noted.path, since: nil), now.size > 0,
              let data = try? Data(contentsOf: URL(fileURLWithPath: noted.path)), data.count <= maxBytes,
              isPicture(data), let source = CGImageSourceCreateWithData(data as CFData, nil),
              let first = CGImageSourceCreateImageAtIndex(source, 0, nil), let image = NSImage(data: data) else { return gone }
        // One the agent was still writing as the turn ended is the turn's own.
        return Shown(path: noted.path, image: image, pixels: CGSize(width: first.width, height: first.height),
                     changed: noted.size != 0 && (now.size != noted.size || now.modified != noted.modified),
                     moves: CGImageSourceGetCount(source) > 1 && data.starts(with: Array("GIF8".utf8)))
    }

    /// PNG, JPEG, GIF or WebP by its first bytes: a name can say anything.
    static func isPicture(_ data: Data) -> Bool {
        let bytes = [UInt8](data.prefix(12))
        return bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) || bytes.starts(with: [0xFF, 0xD8, 0xFF])
            || bytes.starts(with: Array("GIF8".utf8))
            || (bytes.count >= 12 && bytes.starts(with: Array("RIFF".utf8)) && Array(bytes[8..<12]) == Array("WEBP".utf8))
    }

    /// The turn's pictures, all read before the first shows, so the page
    /// makes room for them once. What was still being written is tried again.
    static func load(_ session: ClaudeSession, again: Duration? = .milliseconds(1500)) async -> [Shown] {
        let noted = await Task.detached(priority: .userInitiated) { list(session) }.value
        guard !noted.isEmpty else { return [] }
        let read = { await Task.detached(priority: .userInitiated) { noted.map(Self.read) }.value }
        let shown = await read()
        guard let again, shown.contains(where: { $0.image == nil }) else { return shown }
        try? await Task.sleep(for: again)
        return Task.isCancelled ? shown : await read()
    }

    /// As a picture opens: whether its file has changed since the turn ended.
    /// The one shown stays.
    static func check(_ shown: Shown, of session: ClaudeSession) async -> Shown {
        await Task.detached(priority: .userInitiated) {
            guard let noted = list(session).first(where: { $0.path == shown.path }) else { return shown }
            let now = read(noted)
            guard shown.image != nil else { return now }
            return Shown(path: shown.path, image: shown.image, pixels: shown.pixels,
                         changed: shown.changed || now.changed || now.image == nil, moves: shown.moves)
        }.value
    }

    /// The turn's first picture, small and still, for its notice; nil when
    /// there is none in time.
    static func noticePicture(_ session: ClaudeSession, side: CGFloat = 48) -> NSImage? {
        list(session).lazy.compactMap { noted -> NSImage? in
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: noted.path)), data.count <= maxBytes,
                  isPicture(data) else { return nil }
            return ClaudeChatImage.preview(of: data, side: Int(side * 4)).flatMap(NSImage.init(data:))
        }.first
    }

    /// A finished turn's notice waits this long for its picture at most, and
    /// not at all when there can be none.
    static func forNotice(of session: ClaudeSession, within: TimeInterval = 0.7, then tell: @escaping (NSImage?) -> Void) {
        guard turn(of: session) != nil, UserDefaults.standard.bool(forKey: DefaultsKey.notchSessionsContentPreview)
        else { return tell(nil) }
        var told = false
        let once = { (picture: NSImage?) in
            if !told { told = true; tell(picture) }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let picture = noticePicture(session)
            DispatchQueue.main.async { once(picture) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + within) { once(nil) }
    }

    // MARK: Before and after

    /// "home-before.png" is "before" and "home.png"; nil for a name that says neither.
    private static func side(_ name: String) -> (before: Bool, rest: String)? {
        var parts: [String] = []
        var part = ""
        for character in name {
            let starts = character.isUppercase && part.last?.isLowercase == true
            if !character.isLetter && !character.isNumber || starts {
                if !part.isEmpty { parts.append(part.lowercased()) }
                part = ""
            }
            if character.isLetter || character.isNumber { part.append(character) }
        }
        if !part.isEmpty { parts.append(part.lowercased()) }
        guard let at = parts.firstIndex(where: { $0 == "before" || $0 == "after" }) else { return nil }
        let before = parts.remove(at: at) == "before"
        return (before, parts.joined(separator: " "))
    }

    /// Two pictures of one size whose names say before and after: their places in the list.
    static func beforeAfter(_ pictures: [(name: String, pixels: CGSize)]) -> (before: Int, after: Int)? {
        for (index, picture) in pictures.enumerated() {
            guard let from = side(picture.name), from.before, picture.pixels.width > 0 else { continue }
            if let after = pictures.firstIndex(where: { other in
                guard let to = side(other.name) else { return false }
                return !to.before && to.rest == from.rest && other.pixels == picture.pixels
            }) { return (index, after) }
        }
        return nil
    }
}
