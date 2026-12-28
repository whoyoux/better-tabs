import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let permission = AccessibilityPermission()
    private let switcher = Switcher()
    private lazy var permissionWindow = PermissionWindow(permission: permission)
    private lazy var statusItem = StatusItem(permission: permission) { [permissionWindow] in permissionWindow.show() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        quitOtherCopies()
        permission.onChange = { [weak self] in self?.permissionChanged() }
        permissionChanged()
    }

    func applicationWillTerminate(_ notification: Notification) { switcher.stop() }

    private func permissionChanged() {
        // First, because a leftover event tap can block the keyboard.
        if !permission.isGranted { switcher.stop() }
        statusItem.refresh()
        if permission.isGranted, switcher.start() {
            permissionWindow.close()
        } else {
            permissionWindow.show()
        }
    }

    /// Two copies would both react to ⌘Tab. The newest one stays, so starting an update replaces the old version.
    private func quitOtherCopies() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) where app != .current { app.terminate() }
    }
}
