import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let permission = AccessibilityPermission()
    private lazy var permissionWindow = PermissionWindow(permission: permission)
    private lazy var statusItem = StatusItem(permission: permission) { [permissionWindow] in permissionWindow.show() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        permission.onChange = { [weak self] in self?.permissionChanged() }
        permissionChanged()
    }

    private func permissionChanged() {
        statusItem.refresh()
        if permission.isGranted {
            permissionWindow.close()
        } else {
            permissionWindow.show()
        }
    }
}
