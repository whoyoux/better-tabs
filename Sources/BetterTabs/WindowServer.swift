import CoreGraphics

/// The list of windows that macOS itself has.
///
/// **Only for the main thread.** Asking for the list waits until macOS has drawn this app's last change, and holds a lock
/// meanwhile. The main thread needs that lock for its next change, so from another thread both can wait for each other,
/// until macOS gives up after half a second.
@MainActor enum WindowServer {
    struct Window: Sendable {
        let id: CGWindowID
        let app: pid_t
        /// 0 for normal windows.
        let layer: Int
        let frame: CGRect
    }

    /// Front to back. Takes 1-2 ms.
    static func windowsOnScreen() -> [Window] { windows([.optionOnScreenOnly]) }

    /// Also those that are minimized, hidden or on other Spaces, and many that are not really there. Takes about 9 ms.
    static func allWindows() -> [Window] { windows([.excludeDesktopElements]) }

    private static func windows(_ options: CGWindowListOption) -> [Window] {
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { window in
            guard let id = window[kCGWindowNumber as String] as? CGWindowID, let app = window[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = window[kCGWindowLayer as String] as? Int, let bounds = window[kCGWindowBounds as String],
                  let frame = CGRect(dictionaryRepresentation: bounds as! CFDictionary) else { return nil }
            return Window(id: id, app: app, layer: layer, frame: frame)
        }
    }
}
