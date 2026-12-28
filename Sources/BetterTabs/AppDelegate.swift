import AppKit
import BetterTabsCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences()
    private let loginItem = LoginItem()
    private let permission = AccessibilityPermission()
    private let capturePermission = CapturePermission()
    private lazy var switcher = Switcher(preferences: preferences, capturePermission: capturePermission)
    private lazy var permissionWindow = PermissionWindow(permission: permission)
    private lazy var settingsWindow = SettingsWindow(
        preferences: preferences, loginItem: loginItem, permission: permission, capturePermission: capturePermission
    )
    private lazy var statusItem = StatusItem(
        permission: permission,
        askForPermission: { [weak self] in self?.permissionWindow.show() },
        openSettings: { [weak self] in self?.settingsWindow.show() }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        quitOtherCopies()
        permission.onChange = { [weak self] in self?.permissionChanged() }
        permissionChanged()
        loginItem.setUpOnce()
    }

    /// Opening the app again, for example from Finder. Helps when the menu bar is too full to show the icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if permission.isGranted { settingsWindow.show() } else { permissionWindow.show() }
        return false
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
