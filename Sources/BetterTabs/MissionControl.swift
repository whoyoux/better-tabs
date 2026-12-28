import AppKit

/// Mission Control stays open when a window comes to the front, and keeps the keyboard. macOS has no public way to ask
/// about it or to close it.
nonisolated enum MissionControl {
    /// Also closes App Exposé. Takes a few milliseconds, so call it off the main thread.
    static func closeIfOpen() {
        if isOpen { PrivateAPI.toggleMissionControl() }
    }

    /// Looks for the window that covers the display behind the small windows. Seen on macOS 27. A version that does it
    /// in another way only leaves Mission Control open.
    private static var isOpen: Bool {
        let display = CGDisplayBounds(CGMainDisplayID())
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { window in
            guard window[kCGWindowLayer as String] as? Int == 19, let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = window[kCGWindowBounds as String], CGRect(dictionaryRepresentation: bounds as! CFDictionary) == display
            else { return false }
            return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.WindowManager" && !isStageManagerOn
        }
    }

    /// The same process draws Stage Manager. What its windows look like was not tried, and a wrong guess would open
    /// Mission Control after every switch.
    private static var isStageManagerOn: Bool {
        UserDefaults(suiteName: "com.apple.WindowManager")?.bool(forKey: "GloballyEnabled") ?? false
    }
}
