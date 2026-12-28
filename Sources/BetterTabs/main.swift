import AppKit

let app = NSApplication.shared

#if DEBUG
if let folder = UserDefaults.standard.string(forKey: "snapshot") {
    try Snapshots.write(to: folder)
    exit(0)
}
if UserDefaults.standard.integer(forKey: "panel") > 0 {
    Snapshots.showPanel(count: UserDefaults.standard.integer(forKey: "panel"))
}
if let appearance = UserDefaults.standard.string(forKey: "screenshot") { Snapshots.showForScreenshot(appearance: appearance) }
#endif

let delegate = AppDelegate()
app.delegate = delegate
app.run()
