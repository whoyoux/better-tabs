// Presses ⌘Tab on the windows of two test apps and checks where the keyboard ends up. Better Tabs has to be running.
// scripts/test-switching.sh builds and runs it. Waits for a pause in the user's own typing, and gives up when there is none.
import AppKit

func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }

/// One running copy of scripts/test-windows.swift.
final class TestApp: @unchecked Sendable {
    let name: String
    private let process = Process(), input = Pipe(), output = Pipe(), lock = NSLock()
    private var lines: [(time: Double, text: String)] = []

    init(_ name: String, _ labels: String...) {
        self.name = name
        process.executableURL = URL(filePath: CommandLine.arguments[1])
        process.arguments = [name] + labels
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        var rest = ""
        output.fileHandleForReading.readabilityHandler = { [self] handle in
            rest += String(decoding: handle.availableData, as: UTF8.self)
            let parts = rest.components(separatedBy: "\n")
            rest = parts.last!
            lock.withLock {
                for part in parts.dropLast() {
                    let words = part.split(separator: " ", maxSplits: 2)
                    if words.count == 3, let time = Double(words[0]) { lines.append((time, String(words[2]))) }
                }
            }
        }
        try! process.run()
        guard wait("ready") != nil else { fatalError("\(name) did not start") }
    }

    func send(_ command: String) { input.fileHandleForWriting.write(Data((command + "\n").utf8)) }

    /// The time when the app reported this, or nil.
    @discardableResult func wait(_ text: String, after start: Double = 0, timeout: Double = 2) -> Double? {
        let end = now() + timeout * 1000
        repeat {
            if let line = lock.withLock({ lines.first { $0.time > start && $0.text.hasPrefix(text) } }) { return line.time }
            usleep(500)
        } while now() < end
        return nil
    }

    func events(after start: Double) -> [String] {
        lock.withLock { lines.filter { $0.time > start }.map { "\($0.time) \($0.text)" } }
    }

    /// The window that has the keyboard, according to the last report.
    private var keyWindow: String? {
        let last = lock.withLock { lines.last { $0.text.hasPrefix("key ") || $0.text.hasPrefix("nokey ") } }
        return last.flatMap { $0.text.hasPrefix("key ") ? String($0.text.dropFirst(4)) : nil }
    }

    /// macOS does not let an app that was started in the background come to the front by itself.
    func bringToFront(_ label: String) {
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(process.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        send("front \(label)")
        let end = now() + 2000
        while keyWindow != label {
            if now() > end { stopIfDisturbed(); finish("\(name) \(label) did not come to the front") }
            usleep(5000)
        }
        usleep(400_000) // Better Tabs waits for things to calm down before it looks
    }

    /// A place near the bottom left corner of a window.
    func corner(_ label: String) -> CGPoint {
        let number = lock.withLock { lines.last { $0.text.hasPrefix("window \(label) ") } }!.text.split(separator: " ").last!
        let windows = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(number)!) as! [[String: Any]]
        let bounds = CGRect(dictionaryRepresentation: windows[0][kCGWindowBounds as String] as! CFDictionary)!
        return CGPoint(x: bounds.minX + 30, y: bounds.maxY - 30)
    }

    var isRunning: Bool { process.isRunning }
    func quit() { if isRunning { send("quit") } }
}

// MARK: - Keyboard

let tab: CGKeyCode = 48, escape: CGKeyCode = 53, command: CGKeyCode = 55, left: CGKeyCode = 123, right: CGKeyCode = 124, letterA: CGKeyCode = 0, letterJ: CGKeyCode = 38, letterW: CGKeyCode = 13, letterQ: CGKeyCode = 12
let source = CGEventSource(stateID: .hidSystemState)

func press(_ key: CGKeyCode, _ flags: CGEventFlags = [], down: Bool? = nil) {
    for isDown in down.map({ [$0] }) ?? [true, false] {
        let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: isDown)!
        event.flags = flags
        event.post(tap: .cghidEventTap)
    }
}

/// Holds ⌘, presses Tab a number of times and lets go. Returns when ⌘ was released.
@discardableResult func commandTab(_ times: Int = 1, pause: useconds_t = 30_000, cancel: Bool = false) -> Double {
    press(command, .maskCommand, down: true)
    usleep(1000)
    for _ in 0..<times { press(tab, .maskCommand); usleep(pause) }
    if cancel { press(escape, .maskCommand); usleep(pause) }
    let time = now()
    press(command, [], down: false)
    return time
}

var patience = 20.0
func waitForPause() {
    let start = now()
    while [CGEventType.keyDown, .leftMouseDown, .mouseMoved, .scrollWheel]
        .map({ CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }).min()! < 1.5 {
        usleep(100_000)
        if now() - start > patience * 1000 { finish("the user is busy, so the rest was not tested") }
    }
    patience -= (now() - start) / 1000
    pausedAt = now()
}

// MARK: - The panel

/// Where the panel is, or nil when it is not on screen.
var panel: CGRect? {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    let window = windows.first {
        $0[kCGWindowOwnerName as String] as? String == "Better Tabs" && $0[kCGWindowLayer as String] as? Int == Int(NSWindow.Level.popUpMenu.rawValue)
    }
    return (window?[kCGWindowBounds as String]).flatMap { CGRect(dictionaryRepresentation: $0 as! CFDictionary) }
}

/// The window can get the keyboard up to 20 ms before the panel is off the screen.
func isPanelGone() -> Bool {
    let end = now() + 100
    while now() < end { if panel == nil { return true } }
    return false
}

/// The middle of a tile in the first row, for the default size.
func tile(_ index: Int) -> CGPoint {
    let panel = panel ?? .zero
    return CGPoint(x: panel.minX + 16 + CGFloat(index) * 136 + 66, y: panel.minY + 70)
}

/// What VoiceOver and similar tools find at a place.
func element(at place: CGPoint) -> (element: AXUIElement, label: String, isSelected: Bool)? {
    var found: AXUIElement?
    AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(place.x), Float(place.y), &found)
    guard let found else { return nil }
    func value(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(found, name as CFString, &value)
        return value
    }
    return (found, value(kAXDescriptionAttribute) as? String ?? "", value(kAXSelectedAttribute) as? Bool ?? false)
}

/// With ⌘ held, like in real use.
func mouse(_ type: CGEventType, at place: CGPoint) {
    let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: place, mouseButton: .left)!
    event.flags = .maskCommand
    event.post(tap: .cghidEventTap)
    usleep(30_000)
    pausedAt = now() // This was not the user.
}

/// Presses ⌘Tab and keeps holding ⌘ until the panel is there.
func openPanel() {
    waitForPause()
    press(command, .maskCommand, down: true)
    usleep(1000)
    press(tab, .maskCommand)
    usleep(300_000)
}

/// Returns when ⌘ was released.
func letGo() -> Double {
    let time = now()
    press(command, [], down: false)
    return time
}

// MARK: - Checks

setvbuf(stdout, nil, _IOLBF, 0)
var failures = 0
var delays: [Double] = []
let frontBefore = NSWorkspace.shared.frontmostApplication

/// Stops when someone moved or clicked the mouse since the last pause. The results would mean nothing.
var pausedAt = now()
func stopIfDisturbed() {
    let types: [CGEventType] = [.leftMouseDown, .mouseMoved, .scrollWheel]
    let last = types.map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min()!
    if last < (now() - pausedAt) / 1000 { finish("someone used the Mac during the test, run it again") }
}

func check(_ passed: Bool, _ what: String) {
    if !passed { stopIfDisturbed() }
    print(passed ? "✔" : "✘", what)
    guard !passed else { return }
    failures += 1
    let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "nothing"
    print("  in front: \(front), panel: \(panel.map { "\($0)" } ?? "none")")
    for app in [apple, banana] { print("  \(app.name):", app.events(after: now() - 1500).joined(separator: ", ")) }
}

/// Whether the window got the keyboard after `start`, and typing goes there.
func expect(_ app: TestApp, _ label: String, after start: Double, _ what: String) {
    let time = app.wait("key \(label)", after: start)
    if let time { delays.append(time - start) }
    usleep(60_000)
    let typed = now()
    press(letterA)
    check(time != nil && app.wait("typed \(label) a", after: typed, timeout: 1) != nil,
          what + (time.map { String(format: " (%.0f ms)", $0 - start) } ?? " (never)"))
    usleep(450_000)
}

func finish(_ problem: String? = nil) -> Never {
    apple.quit()
    banana.quit()
    usleep(200_000)
    frontBefore?.activate()
    if let problem { print("stopped:", problem) }
    print(failures == 0 && problem == nil ? "All good" : "\(failures) failed")
    exit(failures == 0 && problem == nil ? 0 : 1)
}

let apple = TestApp("Apple", "red", "green")
let banana = TestApp("Banana", "one")
/// Uses these windows one after another, so that the last one is in front and the others follow it in the list.
func use(_ windows: (TestApp, String)...) {
    waitForPause()
    for (app, label) in windows { app.bringToFront(label) }
}

if CommandLine.arguments.contains("--panel") {
    use((apple, "red"), (apple, "green"), (banana, "one"))
    let quick = commandTab()
    var flashed = false
    while now() - quick < 250 { flashed = flashed || panel != nil }
    check(!flashed, "a quick ⌘Tab shows no panel")
    use((banana, "one"))

    var opened = now()
    openPanel()
    check(panel != nil, "holding ⌘ shows the panel")
    check(banana.events(after: opened).isEmpty, "the active app keeps the keyboard")
    expect(apple, "green", after: letGo(), "releasing ⌘ switches")
    check(panel == nil, "and the panel is gone")

    opened = now()
    openPanel()
    press(escape, .maskCommand)
    usleep(100_000)
    check(panel == nil, "Escape closes the panel")
    _ = letGo()
    check(apple.wait("nokey", after: opened, timeout: 0.3) == nil, "and nothing is switched")

    use((apple, "red"), (apple, "green"), (banana, "one"))
    openPanel()
    press(right, .maskCommand)
    usleep(30_000)
    expect(apple, "red", after: letGo(), "right arrow")
    openPanel()
    for key in [right, left, left] { press(key, .maskCommand); usleep(30_000) }
    usleep(1_300_000) // Longer than the check whether ⌘ is still held.
    check(panel != nil, "the panel stays as long as ⌘ is held")
    let same = letGo()
    check(apple.wait("nokey", after: same, timeout: 0.3) == nil, "left arrow, back to the window in use")

    apple.send("new blue")
    use((apple, "green"), (apple, "blue"), (banana, "one"))
    openPanel()
    let width = panel?.width ?? 0
    apple.send("close blue")
    apple.wait("closed blue")
    usleep(200_000)
    check((panel?.width).map { $0 <= width } == true, "the panel stays when the selected window closes by itself")
    expect(apple, "green", after: letGo(), "and the next window is selected")

    use((apple, "red"), (apple, "green"), (banana, "one"))
    let pointer = CGEvent(source: nil)!.location
    openPanel()
    let red = tile(2)
    press(escape, .maskCommand)
    _ = letGo()
    CGWarpMouseCursorPosition(red) // Moves the pointer without telling anyone.
    openPanel()
    expect(apple, "green", after: letGo(), "a pointer that does not move selects nothing")
    use((apple, "red"), (apple, "green"), (banana, "one"))
    openPanel()
    mouse(.mouseMoved, at: tile(1))
    mouse(.mouseMoved, at: tile(2))
    expect(apple, "red", after: letGo(), "hovering selects")
    use((apple, "red"), (apple, "green"), (banana, "one"))
    openPanel()
    let clicked = now()
    mouse(.leftMouseDown, at: tile(2))
    mouse(.leftMouseUp, at: tile(2))
    check(apple.wait("key red", after: clicked, timeout: 1) != nil && isPanelGone(), "a click switches at once")
    let released = letGo()
    check(apple.wait("nokey", after: released, timeout: 0.3) == nil, "and releasing ⌘ afterwards does nothing")
    use((apple, "red"), (apple, "green"), (banana, "one"))
    openPanel()
    let spoken = [1, 2].map { element(at: tile($0)) }
    check(spoken[0]?.label.hasPrefix("green") == true && spoken[1]?.label.hasPrefix("red") == true, "VoiceOver can read the tiles")
    check(spoken[0]?.isSelected == true && spoken[1]?.isSelected == false, "and which one is selected")
    let pressed = now()
    if let red = spoken[1] { AXUIElementPerformAction(red.element, kAXPressAction as CFString) }
    check(apple.wait("key red", after: pressed, timeout: 1) != nil && isPanelGone(), "and press one")
    _ = letGo()
    use((banana, "one"))
    openPanel()
    let outside = banana.corner("one")
    check(panel?.contains(outside) == false, "there is a place to click outside the panel")
    let missed = now()
    mouse(.leftMouseDown, at: outside)
    mouse(.leftMouseUp, at: outside)
    check(panel == nil, "a click outside closes the panel")
    _ = letGo()
    check(banana.wait("nokey", after: missed, timeout: 0.3) == nil, "and nothing is switched")
    CGWarpMouseCursorPosition(pointer)
    pausedAt = now()

    apple.send("fullscreen green")
    apple.wait("fullscreen green", timeout: 4)
    usleep(700_000)
    openPanel()
    check(panel != nil, "the panel opens over a full screen window")
    press(escape, .maskCommand)
    _ = letGo()
    apple.send("fullscreen green")
    apple.wait("windowed green", timeout: 4)

    // From here on a wrong selection would close someone's real window. So the first three are always test windows, and
    // nothing is pressed after a failure.
    if failures > 0 { finish("closing and quitting was not tested") }
    use((apple, "red"), (apple, "green"), (banana, "one"))
    openPanel()
    let before = panel?.width ?? 0
    press(letterW, .maskCommand)
    check(apple.wait("closed green", timeout: 1) != nil, "W closes the selected window")
    usleep(200_000)
    check((panel?.width).map { $0 <= before } == true, "and the panel stays")
    expect(apple, "red", after: letGo(), "with the next window selected")
    if failures > 0 { finish("quitting was not tested") }

    apple.send("asks unsaved")
    use((apple, "red"), (apple, "unsaved"), (banana, "one"))
    openPanel()
    let tiles = panel?.width ?? 0
    press(letterW, .maskCommand)
    check(apple.wait("asked unsaved", timeout: 1) != nil, "W lets the app ask about unsaved changes")
    usleep(700_000)
    check(panel?.width == tiles, "and the tile stays")
    let asked = letGo()
    check(apple.wait("active", after: asked, timeout: 1) != nil, "releasing ⌘ goes to the question")
    if failures > 0 { finish("quitting was not tested") }

    usleep(500_000)
    use((banana, "one"), (apple, "red"))
    openPanel()
    press(letterQ, .maskCommand)
    let end = now() + 1500
    while banana.isRunning, now() < end { usleep(5000) }
    check(!banana.isRunning, "Q quits the app of the selected window")
    usleep(200_000)
    check(panel != nil, "and the panel stays")
    press(escape, .maskCommand)
    _ = letGo()
} else if CommandLine.arguments.contains("--windows") {
    use((banana, "one"), (apple, "green"))
    apple.send("tab second green")
    usleep(900_000)
    expect(banana, "one", after: commandTab(), "a hidden tab is not a window")
    expect(apple, "second", after: commandTab(), "comes back to the visible tab")
    use((apple, "green"))
    expect(banana, "one", after: commandTab(), "after changing the tab")
    expect(apple, "green", after: commandTab(), "comes back to the new tab")

    apple.send("panel palette")
    usleep(900_000)
    expect(banana, "one", after: commandTab(), "a palette is not a window")

    use((apple, "green"), (banana, "one"))
    NSWorkspace.shared.open(URL(filePath: "/System/Applications/Mission Control.app"))
    usleep(1_500_000)
    openPanel()
    check(panel != nil, "the panel opens over Mission Control")
    check(apple.wait("key green", after: letGo()) != nil, "and switches")
    usleep(800_000)
    let typed = now()
    press(letterA)
    let isClosed = apple.wait("typed green a", after: typed, timeout: 1) != nil
    check(isClosed, "Mission Control closes")
    if !isClosed { press(escape) }
    usleep(700_000)

    banana.send("new two")
    use((banana, "one"), (banana, "two"))
    apple.send("freeze 3")
    apple.wait("frozen")
    expect(banana, "one", after: commandTab(), "a frozen app does not hold up the others")
    expect(banana, "two", after: commandTab(), "and back")
    apple.wait("thawed", timeout: 4)

    use((banana, "two"), (apple, "red"))
    apple.send("fullscreen red")
    apple.wait("fullscreen red", timeout: 4)
    usleep(700_000)
    expect(banana, "two", after: commandTab(), "from full screen to the desktop")
    usleep(700_000)
    expect(apple, "red", after: commandTab(), "back to full screen")
    usleep(700_000)
    apple.send("fullscreen red")
    apple.wait("windowed red", timeout: 4)
} else {
    use((apple, "red"), (apple, "green"), (banana, "one"))
    expect(apple, "green", after: commandTab(), "goes to the previous window, in another app")
    if failures > 0 { finish("Better Tabs does not react") } // or every ⌘Tab below would switch the user's own apps
    expect(banana, "one", after: commandTab(), "goes back")
    expect(apple, "red", after: commandTab(2), "two tabs go two windows back")
    expect(banana, "one", after: commandTab(), "the order follows")

    use((apple, "red"), (apple, "green"))
    expect(apple, "red", after: commandTab(), "between two windows of one app")
    expect(apple, "green", after: commandTab(), "and back")

    let cancelled = now()
    commandTab(cancel: true)
    usleep(300_000)
    check(apple.wait("nokey", after: cancelled, timeout: 0.1) == nil, "Escape cancels")

    let shortcut = now()
    press(command, .maskCommand, down: true)
    press(letterJ, .maskCommand)
    press(command, [], down: false)
    check(apple.wait("typed green j", after: shortcut, timeout: 1) != nil, "other ⌘ shortcuts reach the app")

    use((banana, "one"), (apple, "green"), (apple, "red"))
    apple.send("minimize red")
    apple.wait("minimized red")
    usleep(700_000)
    apple.bringToFront("green")
    expect(banana, "one", after: commandTab(), "a minimized window goes to the end of the list")

    use((banana, "one"), (apple, "green"))
    apple.send("new blue")
    usleep(700_000)
    let closing = now()
    apple.send("close green")
    apple.wait("closed green", after: closing)
    usleep(300_000)
    expect(banana, "one", after: commandTab(), "a closed window is skipped")

    banana.send("new two")
    use((banana, "one"), (banana, "two"))
    var caught = 0, here = "two"
    let rounds = 300
    for round in 0..<rounds where round - caught < 3 {
        if round % 75 == 74 { waitForPause() }
        let other = here == "one" ? "two" : "one"
        let start = commandTab(pause: useconds_t(round % 3) * 1000)
        if banana.wait("key \(other)", after: start, timeout: 0.5) != nil {
            caught += 1
            here = other
        } else {
            print("  missed one, now in \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "nothing"):", banana.events(after: start - 20))
            usleep(600_000) // It may still switch, but late.
            for label in [other, here] { banana.bringToFront(label) }
        }
    }
    check(caught == rounds, "very quick ⌘Tab, caught \(caught) of \(rounds)")

    banana.send("password secret")
    use((banana, "one"), (banana, "secret"))
    let secret = commandTab()
    let left = banana.wait("nokey secret", after: secret, timeout: 1)
    print("  in a password field, Better Tabs \(left == nil ? "does not switch" : "switches too")")
}

let sorted = delays.sorted()
print(String(format: "  from releasing ⌘ to having the keyboard: median %.0f ms, slowest %.0f ms", sorted[sorted.count / 2], sorted.last!))
finish()
