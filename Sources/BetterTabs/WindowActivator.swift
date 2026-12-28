import AppKit

/// Brings exactly one window to the front, without pulling the app's other windows along.
nonisolated enum WindowActivator {
    /// Waits for the app that owns the window, so call it on that app's queue.
    static func activate(_ window: WindowElement, id: CGWindowID, app: NSRunningApplication) {
        if app.isHidden { app.unhide() }
        // First, because it does not wait for the app. A frozen app comes to the front once it responds again.
        let focused = PrivateAPI.focus(window: id, of: app.processIdentifier)
        if window.isMinimized { window.set(kAXMinimizedAttribute, to: false) }
        window.perform(kAXRaiseAction)
        if !focused {
            window.set(kAXMainAttribute, to: true)
            app.activate()
        }
    }
}
