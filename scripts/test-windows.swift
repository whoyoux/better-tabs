// A tiny app with windows to test on, so that nobody's real windows get closed, minimized or moved.
//
//   swiftc -O scripts/test-windows.swift -o build/test-windows
//   build/test-windows Apple red green blue        opens three windows titled "red - Apple" and so on
//
// It reads commands from standard input, one per line:
//   new <label>          opens a window                    dialog <label>       opens a dialog
//   asks <label>         opens a window that asks before closing
//   password <label>     opens a window with a focused password field
//   tab <label> <host>   opens a window as a tab of <host>
//   panel <label>        opens a floating palette, which must not appear in the switcher
//   minimize, restore, close, front, fullscreen <label>
//   title <label> <text> changes the title
//   hide, unhide, activate, freeze <seconds>, quit
//
// It writes what happens to standard output, with the time since the Mac started in milliseconds:
//   <time> <app> window <label> <window number> | key <label> | nokey | typed <label> <text> | active | inactive | ...
import AppKit

let arguments = CommandLine.arguments
let appName = arguments.count > 1 ? arguments[1] : "Test"

@MainActor func report(_ text: String) {
    let time = Double(DispatchTime.now().uptimeNanoseconds) / 1e6
    print(String(format: "%.1f", time), appName, text)
    fflush(stdout)
}

final class TextView: NSTextView {
    var label = ""
    override func keyDown(with event: NSEvent) {
        report("typed \(label) \(event.characters ?? "")")
    }
}

@MainActor final class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var windows: [String: NSWindow] = [:]
    var askBeforeClosing: Set<String> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        for label in arguments.dropFirst(2) { open(label) }
        NSApp.activate()
        report("ready \(ProcessInfo.processInfo.processIdentifier)")
        Thread.detachNewThread {
            while let line = readLine() {
                DispatchQueue.main.async { MainActor.assumeIsolated { self.run(line.split(separator: " ", maxSplits: 2).map(String.init)) } }
            }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) { report("active") }
    func applicationDidResignActive(_ notification: Notification) { report("inactive") }
    func windowDidBecomeKey(_ notification: Notification) { report("key \(label(notification))") }
    func windowDidResignKey(_ notification: Notification) { report("nokey \(label(notification))") }
    func windowDidMiniaturize(_ notification: Notification) { report("minimized \(label(notification))") }
    func windowDidDeminiaturize(_ notification: Notification) { report("restored \(label(notification))") }
    func windowDidEnterFullScreen(_ notification: Notification) { report("fullscreen \(label(notification))") }
    func windowDidExitFullScreen(_ notification: Notification) { report("windowed \(label(notification))") }

    func windowWillClose(_ notification: Notification) {
        let label = label(notification)
        report("closed \(label)")
        windows[label] = nil
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard askBeforeClosing.contains(sender.identifier!.rawValue) else { return true }
        let alert = NSAlert()
        alert.messageText = "Save changes?"
        alert.beginSheetModal(for: sender)
        report("asked \(sender.identifier!.rawValue)")
        return false
    }

    private func label(_ notification: Notification) -> String {
        (notification.object as? NSWindow)?.identifier?.rawValue ?? "?"
    }

    @discardableResult private func open(_ label: String, style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable], panel: Bool = false) -> NSWindow {
        let place = CGFloat(windows.count) * 40
        let frame = CGRect(x: 200 + place + (appName.hashValue % 2 == 0 ? 0 : 20), y: 300 - place / 2, width: 420, height: 260)
        let window = panel
            ? NSPanel(contentRect: frame, styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
            : NSWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.identifier = NSUserInterfaceItemIdentifier(label)
        window.title = "\(label) - \(appName)"
        window.delegate = self
        let text = TextView(frame: window.contentLayoutRect)
        text.label = label
        window.contentView = text
        window.makeFirstResponder(text)
        windows[label] = window
        window.makeKeyAndOrderFront(nil)
        report("window \(label) \(window.windowNumber)")
        return window
    }

    private func run(_ words: [String]) {
        guard let command = words.first else { return }
        let label = words.count > 1 ? words[1] : ""
        let window = windows[label]
        switch command {
        case "new": open(label)
        case "dialog": open(label, style: [.titled, .closable])
        case "panel": open(label, panel: true)
        case "asks": askBeforeClosing.insert(label); open(label)
        case "password":
            let window = open(label)
            let field = NSSecureTextField(frame: CGRect(x: 20, y: 120, width: 200, height: 24))
            window.contentView = NSView()
            window.contentView?.addSubview(field)
            window.makeFirstResponder(field)
        case "tab":
            guard let host = windows[words[2]] else { return report("no window \(words[2])") }
            let tab = open(label)
            for window in [host, tab] { window.tabbingMode = .preferred }
            host.addTabbedWindow(tab, ordered: .above)
            tab.makeKeyAndOrderFront(nil)
        case "minimize": window?.miniaturize(nil)
        case "restore": window?.deminiaturize(nil)
        case "close": window?.performClose(nil)
        case "front": window?.makeKeyAndOrderFront(nil)
        case "fullscreen":
            window?.collectionBehavior.insert(.fullScreenPrimary)
            window?.toggleFullScreen(nil)
        case "title": window?.title = words.count > 2 ? words[2] : ""
        case "hide": NSApp.hide(nil)
        case "unhide": NSApp.unhide(nil)
        case "activate": NSApp.activate()
        case "freeze": report("frozen"); Thread.sleep(forTimeInterval: Double(label) ?? 10); report("thawed")
        case "quit": NSApp.terminate(nil)
        default: report("unknown command \(command)")
        }
    }
}

setvbuf(stdout, nil, _IOLBF, 0)
MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let controller = Controller()
    app.delegate = controller
    withExtendedLifetime(controller) { app.run() }
}
