// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 MF DEV, Adrian and the Openbar contributors

import AppKit

/// Which session a captured window belongs to (#659), by the cases Windows
/// and Linux check too.
enum ScreenshotOriginTests {
    static let casesPath = "windows/src-tauri/src/capture/origin_cases.json"

    static func run(_ suite: TestSuite) {
        suite.run("screenshot origin: the session a window points at (shared)") {
            guard let data = FileManager.default.contents(atPath: casesPath),
                  let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let sessions = all["sessions"] as? [[String: Any]], let windows = all["windows"] as? [[String: Any]],
                  let addresses = all["addresses"] as? [[String: Any]], !windows.isEmpty, !addresses.isEmpty else {
                return suite.expect(false, "origin_cases.json is readable")
            }
            let candidates = sessions.map {
                ScreenshotOrigin.Candidate(id: $0["id"] as? String ?? "", pid: Int32($0["pid"] as? Int ?? 0),
                                           names: $0["names"] as? [String] ?? [], ports: $0["ports"] as? [Int] ?? [],
                                           processes: ($0["processes"] as? [Int] ?? []).map(Int32.init))
            }
            for window in windows {
                let facts = ScreenshotOrigin.Facts(title: window["title"] as? String ?? "",
                                                   pid: Int32(window["pid"] as? Int ?? 0),
                                                   address: window["address"] as? String, ports: window["ports"] as? [Int] ?? [],
                                                   app: (window["app"] as? [Int] ?? []).map(Int32.init))
                let found = ScreenshotOrigin.sessions(of: facts, among: candidates)
                suite.expect(found == window["expect"] as? [String], "\(window["about"] ?? ""): \(found)")
            }
            for item in addresses {
                let address = item["address"] as? String ?? ""
                let port = ScreenshotOrigin.localPort(address)
                suite.expect(port == item["port"] as? Int, "\(address): \(port.map(String.init) ?? "elsewhere")")
            }
        }

        suite.run("screenshot origin: the window under a capture") {
            let window = { (pid: Int32, x: CGFloat, width: CGFloat) in
                ScreenshotOrigin.Window(pid: pid, title: "", bounds: CGRect(x: x, y: 0, width: width, height: 100))
            }
            let area = CGRect(x: 0, y: 0, width: 100, height: 100)
            let pick = { ScreenshotOrigin.window(under: area, among: $0)?.pid }
            suite.expect(pick([window(1, 0, 60), window(2, 0, 100)]) == 1, "the front one that fills half of it")
            suite.expect(pick([window(1, 0, 20), window(2, 0, 100)]) == 2, "a small one in front is not meant")
            suite.expect(pick([window(1, 0, 20), window(2, 60, 40)]) == 2, "else the one with the most of it")
            suite.expect(pick([window(1, 95, 100)]) == nil && pick([]) == nil, "one only touched is not meant")
            suite.expect(ScreenshotOrigin.window(under: .zero, among: [window(1, 0, 60)]) == nil, "nothing captured, no window")
        }
    }
}
