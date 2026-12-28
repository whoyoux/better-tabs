import AppKit
import SwiftUI

/// Explains the Accessibility permission. Closes by itself when the permission is given.
///
/// It does not name the permission: macOS 27 calls it "Device Control and Data Access", older versions "Accessibility".
final class PermissionWindow: NSObject, NSWindowDelegate {
    private let permission: AccessibilityPermission
    private var window: NSWindow?
    private var timer: Timer?

    init(permission: AccessibilityPermission) {
        self.permission = permission
    }

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: PermissionView(openSettings: { [permission] in permission.request() }))
            let window = NSWindow(contentViewController: hosting)
            window.title = "Better Tabs"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            // The window gets its size from the view only later, and would be centered as an empty one.
            window.setContentSize(hosting.view.fittingSize)
            window.center()
            self.window = window
            // A safety net while the user is looking at this window, in case macOS does not report the change.
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [permission] _ in
                MainActor.assumeIsolated { permission.check() }
            }
        }
        // macOS may refuse to activate the app, for example at login. The window still has to be in front.
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func close() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        window = nil
    }
}

struct PermissionView: View {
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "macwindow.on.rectangle")
                .font(.system(size: 44))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Allow Better Tabs to switch windows")
                .font(.title2.bold())
            Text("Better Tabs needs one permission to catch ⌘Tab, read window titles and bring a window to the front.")
            Text("macOS describes this permission broadly. Better Tabs sees keys only while you hold ⌘, and nothing leaves your Mac.")
                .foregroundStyle(.secondary)
            Button("Open System Settings", action: openSettings)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 6)
            Text("Turn on Better Tabs in the list. This window then closes by itself.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(28)
        .frame(width: 400)
    }
}
