import AppKit

let app = NSApplication.shared

#if DEBUG
if let folder = UserDefaults.standard.string(forKey: "snapshot") {
    try Snapshots.write(to: folder)
    exit(0)
}
#endif

let delegate = AppDelegate()
app.delegate = delegate
app.run()
