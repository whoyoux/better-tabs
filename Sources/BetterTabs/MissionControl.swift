import AppKit

/// Mission Control stays open when a window comes to the front, and keeps the keyboard. macOS has no public way to ask
/// about it or to close it.
enum MissionControl {
    /// Also closes App Exposé.
    static func closeIfOpen() {
        if isOpen { PrivateAPI.toggleMissionControl() }
    }

    /// Looks for the window that covers the display behind the small windows. Seen on macOS 27. A version that does it
    /// in another way only leaves Mission Control open.
    private static var isOpen: Bool {
        let display = CGDisplayBounds(CGMainDisplayID())
        return WindowServer.windowsOnScreen().contains { window in
            window.layer == 19 && window.frame == display
                && NSRunningApplication(processIdentifier: window.app)?.bundleIdentifier == "com.apple.WindowManager" && !isStageManagerOn
        }
    }

    /// The same process draws Stage Manager. What its windows look like was not tried, and a wrong guess would open
    /// Mission Control after every switch.
    private static var isStageManagerOn: Bool {
        UserDefaults(suiteName: "com.apple.WindowManager")?.bool(forKey: "GloballyEnabled") ?? false
    }
}
