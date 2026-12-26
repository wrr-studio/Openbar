// A hand on the Mac: mouse, keyboard, pictures of the screen, and where an app's elements are.
import AppKit
import ApplicationServices

let bundle = CommandLine.arguments[1]
let source = CGEventSource(stateID: .hidSystemState)
var place = CGPoint(x: 10, y: 500)
var held = false

func mouse(_ type: CGEventType, clicks: Int64 = 1) {
    let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: place, mouseButton: .left)
    event?.setIntegerValueField(.mouseEventClickState, value: clicks)
    event?.post(tap: .cghidEventTap)
}
func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
        usleep(40_000)
    }
}
func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var got: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &got) == .success ? got : nil
}
func frame(_ element: AXUIElement) -> CGRect? {
    guard let at = value(element, kAXPositionAttribute), let big = value(element, kAXSizeAttribute) else { return nil }
    var origin = CGPoint.zero, size = CGSize.zero
    AXValueGetValue(at as! AXValue, .cgPoint, &origin)
    AXValueGetValue(big as! AXValue, .cgSize, &size)
    return CGRect(origin: origin, size: size)
}
func words(_ element: AXUIElement) -> [String] {
    [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXHelpAttribute, kAXIdentifierAttribute, "AXPlaceholderValue"]
        .compactMap { value(element, $0) as? String }.filter { !$0.isEmpty }
}
func roots() -> [AXUIElement] {
    guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundle }) else { return [] }
    let element = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetAttributeValue(element, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    AXUIElementSetMessagingTimeout(element, 3)
    return (value(element, kAXWindowsAttribute) as? [AXUIElement] ?? []) + (value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [])
}
/// Every element once, parents first.
func walk(_ visit: (AXUIElement, Int) -> Bool) {
    var stack = roots().reversed().map { ($0, 0) }, count = 0
    var known = Set<CFHashCode>()
    while let (element, depth) = stack.popLast(), count < 6000 {
        guard known.insert(CFHash(element)).inserted else { continue }
        count += 1
        if visit(element, depth) { return }
        if (value(element, kAXRoleAttribute) as? String) == "AXMenuBar" { continue }
        for child in (value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []).reversed() { stack.append((child, depth + 1)) }
    }
}
func find(_ text: String, role: String?) -> CGRect? {
    var close: CGRect?, exact: CGRect?
    walk { element, _ in
        if let role, (value(element, kAXRoleAttribute) as? String) != role { return false }
        let all = words(element)
        guard all.contains(where: { $0.localizedCaseInsensitiveContains(text) }), let rect = frame(element), rect.width > 0 else { return false }
        if all.contains(where: { $0.caseInsensitiveCompare(text) == .orderedSame }) { exact = rect; return true }
        close = close ?? rect
        return false
    }
    return exact ?? close
}

while let line = readLine() {
    let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
    let rest = parts.count > 1 ? parts[1] : ""
    var said = "ok"
    switch parts.first ?? "" {
    case "move":
        let to = rest.split(separator: " ").compactMap { Double($0) }
        place = CGPoint(x: to[0], y: to[1])
        mouse(held ? .leftMouseDragged : .mouseMoved)
    case "down": held = true; mouse(.leftMouseDown)
    case "up": held = false; mouse(.leftMouseUp)
    case "type":
        for character in rest {
            let units = Array(String(character).utf16)
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                event?.flags = []
                event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                event?.post(tap: .cghidEventTap)
            }
            usleep(15_000)
        }
    case "key":
        let codes: [String: CGKeyCode] = ["return": 36, "escape": 53, "left": 123, "right": 124, "4": 21, "v": 9]
        var flags: CGEventFlags = []
        let names = rest.split(separator: "+").map(String.init)
        if names.contains("cmd") { flags.insert(.maskCommand) }
        if names.contains("ctrl") { flags.insert(.maskControl) }
        if names.contains("alt") { flags.insert(.maskAlternate) }
        key(codes[names.last ?? ""] ?? 36, flags)
    case "find":
        let role = rest.hasPrefix("AX") ? String(rest.prefix { $0 != " " }) : nil
        let text = role.map { String(rest.dropFirst($0.count + 1)) } ?? rest
        said = find(text, role: role).map { "ok \($0.minX) \($0.minY) \($0.width) \($0.height)" } ?? "none"
    case "tree":
        var lines: [String] = []
        walk { element, depth in
            let role = value(element, kAXRoleAttribute) as? String ?? "?"
            let all = words(element)
            if !all.isEmpty {
                let rect = frame(element) ?? .zero
                lines.append(String(repeating: " ", count: min(depth, 20)) + "\(role) \(all) \(Int(rect.minX)),\(Int(rect.minY)) \(Int(rect.width))x\(Int(rect.height))")
            }
            return false
        }
        try? lines.joined(separator: "\n").write(toFile: rest, atomically: true, encoding: .utf8)
        said = "ok \(lines.count)"
    case "front": said = "ok \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-")"
    case "trusted": said = "ok \(AXIsProcessTrusted()) \(CGPreflightScreenCaptureAccess())"
    case "screen": said = "ok \(CGDisplayBounds(CGMainDisplayID()).width) \(CGDisplayBounds(CGMainDisplayID()).height)"
    default: said = "what?"
    }
    print(said)
    fflush(stdout)
}
