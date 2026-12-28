import AppKit

/// The icon in the menu bar, with its menu.
final class StatusItem: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let permission: AccessibilityPermission
    private let askForPermission: () -> Void
    private let openSettings: () -> Void

    init(permission: AccessibilityPermission, askForPermission: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.permission = permission
        self.askForPermission = askForPermission
        self.openSettings = openSettings
        super.init()
        // Lets macOS remember where the user dragged the item. Never change this name.
        item.autosaveName = "main"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        refresh()
    }

    /// Call this when the permission was given or taken away.
    func refresh() {
        let name = permission.isGranted ? "macwindow.on.rectangle" : "exclamationmark.triangle"
        item.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "Better Tabs")
        item.button?.toolTip = permission.isGranted ? nil : "Better Tabs needs a permission"
    }

    /// Built on every open, so it never shows an old state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !permission.isGranted {
            menu.addItem(withTitle: "Permission Needed…", action: #selector(permissionChosen), keyEquivalent: "").target = self
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "Settings…", action: #selector(settingsChosen), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Better Tabs", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    @objc private func permissionChosen() { askForPermission() }
    @objc private func settingsChosen() { openSettings() }
}
