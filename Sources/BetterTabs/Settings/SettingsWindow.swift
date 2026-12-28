import AppKit
import BetterTabsCore
import SwiftUI

/// Opens the Settings window. The window and its views exist only while it is open.
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let preferences: Preferences
    private let loginItem: LoginItem
    private let permission: AccessibilityPermission
    private let capturePermission: CapturePermission
    private var window: NSWindow?

    init(preferences: Preferences, loginItem: LoginItem, permission: AccessibilityPermission, capturePermission: CapturePermission) {
        self.preferences = preferences
        self.loginItem = loginItem
        self.permission = permission
        self.capturePermission = capturePermission
    }

    func show() {
        loginItem.refresh()
        capturePermission.refresh()
        let window = window ?? makeWindow()
        self.window = window
        // The app has no Dock icon, so without this the window could open behind the others.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
        window = nil
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: SettingsView(
            preferences: preferences, loginItem: loginItem, permission: permission, capturePermission: capturePermission
        ))
        hosting.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: hosting)
        window.title = "Better Tabs Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .moveToActiveSpace
        window.delegate = self
        // The window gets its size from the view only later, and would be centered as an empty one.
        window.setContentSize(hosting.view.fittingSize)
        window.center()
        return window
    }
}
