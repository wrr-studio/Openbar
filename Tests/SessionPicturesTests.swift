// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import AppKit

/// The agent's pictures on its session's page (#659), with real files.
enum SessionPicturesTests {
    /// A picture of one color, `width` by `height`.
    static func png(_ width: Int = 4, _ height: Int = 3, _ color: NSColor = .red) -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        for x in 0..<width { for y in 0..<height { rep.setColor(color, atX: x, y: y) } }
        return rep.representation(using: .png, properties: [:])!
    }

    private static func session(_ id: String, in folder: URL, words: String, command: String? = nil) -> ClaudeSession {
        var session = NotchSessionAgentTests.session("pictures-\(id)-\(UUID().uuidString)", .finished, provider: .claude)
        let began = Date().addingTimeInterval(-60)
        session = ClaudeSession(id: session.id, pid: 7, cwd: folder.path, project: "app", name: "app",
                                host: .terminal(tty: "/dev/ttys001"), phase: .finished, phaseSince: Date(), turnStarted: began,
                                timeline: [], subagents: [], tokens: AgentTokens(), cost: 0, hooked: true)
        session.lastText = words
        if let command {
            session.timeline = [ClaudeToolUse(id: "1", name: "Bash", summary: command, started: began.addingTimeInterval(1))]
        }
        return session
    }

    private static func folder(_ body: (URL) throws -> Void) rethrows {
        let folder = FileManager.default.temporaryDirectory.appending(path: "openbar-pictures-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    static func run(_ suite: TestSuite) {
        suite.run("session pictures: those a turn named or made") {
            try? folder { folder in
                for name in ["after.png", "other.png", "my-token.png", "made.png", "old.png"] {
                    try png().write(to: folder.appending(path: name))
                }
                try FileManager.default.createDirectory(at: folder.appending(path: ".cache"), withIntermediateDirectories: true)
                try png().write(to: folder.appending(path: ".cache/hidden.png"))
                let before = Date().addingTimeInterval(-3600)
                try FileManager.default.setAttributes([.modificationDate: before], ofItemAtPath: folder.appending(path: "old.png").path)
                let session = session("list", in: folder,
                                      words: "Saved after.png, ./after.png, gone.png, my-token.png and .cache/hidden.png",
                                      command: "shot made.png && cp old.png")
                let names = SessionPictures.list(session).map(\.name)
                suite.expect(names == ["after.png", "made.png"],
                             "none twice, missing, hidden, named like a secret or older than the command's turn: \(names)")
                var working = session
                working.phase = .generating
                suite.expect(SessionPictures.list(working).isEmpty, "a turn under way shows none")
                working.phase = .idle
                suite.expect(SessionPictures.list(working).count == 2, "at rest it keeps them")
            }
        }

        suite.run("session pictures: one written over says so, one gone shows nothing") {
            try? folder { folder in
                for name in ["a.png", "b.png", "c.png"] { try png().write(to: folder.appending(path: name)) }
                let session = session("changed", in: folder, words: "a.png b.png c.png")
                let noted = SessionPictures.list(session)
                suite.expect(noted.count == 3, "three of them")
                guard noted.count == 3 else { return }
                let first = SessionPictures.read(noted[0])
                suite.expect(first.image != nil && !first.changed && first.pixels == CGSize(width: 4, height: 3), "as it was made")
                try png(8, 6, .blue).write(to: folder.appending(path: "a.png"))
                try FileManager.default.removeItem(at: folder.appending(path: "b.png"))
                try Data("no picture".utf8).write(to: folder.appending(path: "c.png"))
                suite.expect(SessionPictures.read(noted[0]).changed, "written over, it says it changed")
                suite.expect(SessionPictures.read(noted[1]).image == nil, "gone, there is nothing to show")
                suite.expect(SessionPictures.read(noted[2]).image == nil, "a name alone makes no picture")
                suite.expect(SessionPictures.list(session) == noted, "the turn keeps the pictures it ended with")
            }
        }

        suite.run("session pictures: four at most, none too big") {
            try? folder { folder in
                var words = "big.png"
                FileManager.default.createFile(atPath: folder.appending(path: "big.png").path, contents: nil)
                let big = try FileHandle(forWritingTo: folder.appending(path: "big.png"))
                try big.truncate(atOffset: UInt64(SessionPictures.maxBytes + 1))
                try big.close()
                for index in 0..<6 {
                    try png().write(to: folder.appending(path: "\(index).png"))
                    words += " \(index).png"
                }
                let names = SessionPictures.list(session("most", in: folder, words: words)).map(\.name)
                suite.expect(names.count <= PhoneImages.most && !names.isEmpty && !names.contains("big.png"), "\(names)")
            }
        }

        suite.run("session pictures: the notice's, still and small") {
            try? folder { folder in
                try png(400, 200).write(to: folder.appending(path: "wide.png"))
                let picture = SessionPictures.noticePicture(session("notice", in: folder, words: "none.png wide.png"))
                suite.expect(picture != nil && (picture?.size.width ?? 999) <= 200, "the first that is there, scaled down")
                suite.expect(SessionPictures.noticePicture(session("none", in: folder, words: "Done.")) == nil, "none made, none shown")
            }
        }

        suite.run("session pictures: before and after") {
            let size = CGSize(width: 40, height: 30)
            let pair = { (names: [String]) in SessionPictures.beforeAfter(names.map { ($0, size) }) }
            suite.expect(pair(["home-before.png", "home-after.png"]).map { [$0.before, $0.after] } == [0, 1], "told by their names")
            suite.expect(pair(["after.png", "x.png", "before.png"]).map { [$0.before, $0.after] } == [2, 0], "in any order")
            suite.expect(pair(["homeBefore.png", "homeAfter.png"]).map { [$0.before, $0.after] } == [0, 1], "with capitals too")
            suite.expect(pair(["home-before.png", "cart-after.png"]) == nil, "of the same thing only")
            suite.expect(pair(["beforehand.png", "afternoon.png"]) == nil && pair(["a.png"]) == nil, "part of a word says nothing")
            suite.expect(SessionPictures.beforeAfter([("before.png", size), ("after.png", CGSize(width: 41, height: 30))]) == nil,
                         "of one size only")
        }

        suite.run("session pictures: words in every language") {
            for language in AppLanguage.allCases {
                let text = SessionPictureStrings.forLanguage(language)
                suite.expect(text.sendTo("x").contains("x") && text.sentTo("x").contains("x") && text.show("x").contains("x"),
                             "\(language.rawValue): the names have their place")
            }
        }
    }
}
