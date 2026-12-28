// Prints how macOS describes the open windows, using the same calls the app will use. Changes nothing.
// Needs the Accessibility permission for the app that runs it. Prints the length of titles, never their text.
//
// Usage: swiftc -O scripts/probe-windows.swift -o /tmp/probe-windows && /tmp/probe-windows
import AppKit
import ApplicationServices

@_silgen_name("CGSMainConnectionID") func CGSMainConnectionID() -> UInt32
@_silgen_name("CGSCopySpacesForWindows") func CGSCopySpacesForWindows(_ connection: UInt32, _ mask: Int, _ windows: CFArray) -> CFArray
@_silgen_name("_AXUIElementGetWindow") func _AXUIElementGetWindow(_ element: AXUIElement, _ id: inout CGWindowID) -> AXError
@_silgen_name("_AXUIElementCreateWithRemoteToken") func _AXUIElementCreateWithRemoteToken(_ token: CFData) -> Unmanaged<AXUIElement>?

func milliseconds<T>(_ work: () -> T) -> (T, String) {
    let start = DispatchTime.now().uptimeNanoseconds
    let result = work()
    return (result, String(format: "%.0f ms", Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6))
}

func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value as? T : nil
}

func windowID(_ element: AXUIElement) -> CGWindowID {
    var id: CGWindowID = 0
    return _AXUIElementGetWindow(element, &id) == .success ? id : 0
}

/// Windows on other Spaces are missing from kAXWindowsAttribute. This tries element ids one by one instead.
func windowsByRemoteToken(_ pid: pid_t) -> [CGWindowID] {
    (0..<UInt64(1000)).compactMap { elementID in
        var token = Data()
        withUnsafeBytes(of: pid) { token.append(contentsOf: $0) }
        withUnsafeBytes(of: Int32(0)) { token.append(contentsOf: $0) }
        withUnsafeBytes(of: Int32(0x636f_636f)) { token.append(contentsOf: $0) }
        withUnsafeBytes(of: elementID) { token.append(contentsOf: $0) }
        guard let element = _AXUIElementCreateWithRemoteToken(token as CFData)?.takeRetainedValue(),
              let subrole: String = attribute(element, kAXSubroleAttribute),
              [kAXStandardWindowSubrole, kAXDialogSubrole].contains(subrole) else { return nil }
        return windowID(element)
    }
}

guard AXIsProcessTrusted() else { print("No Accessibility permission for the app that runs this."); exit(1) }

let (list, listTime) = milliseconds { CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as! [[String: Any]] }
print("CGWindowList: \(list.count) windows in \(listTime)\n")

for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
    let pid = app.processIdentifier
    let element = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(element, 0.5)
    let (windows, time): ([AXUIElement]?, String) = milliseconds { attribute(element, kAXWindowsAttribute) }
    print("\(app.localizedName ?? "?")\(app.isHidden ? " (hidden)" : "")")

    var confirmed: Set<CGWindowID> = []
    for window in windows ?? [] {
        let id = windowID(window)
        confirmed.insert(id)
        let title: String? = attribute(window, kAXTitleAttribute)
        let subrole: String? = attribute(window, kAXSubroleAttribute)
        let minimized: Bool? = attribute(window, kAXMinimizedAttribute)
        let fullScreen: Bool? = attribute(window, "AXFullScreen")
        print("  window \(id)  \(subrole ?? "no subrole")  title: \(title?.count ?? 0) characters"
            + "\(minimized == true ? "  minimized" : "")\(fullScreen == true ? "  full screen" : "")")
    }
    let (remote, remoteTime) = milliseconds { windowsByRemoteToken(pid) }
    print("  Accessibility \(time), remote token \(remoteTime): \(remote)")
    confirmed.formUnion(remote)

    for window in list where window[kCGWindowOwnerPID as String] as? pid_t == pid && window[kCGWindowLayer as String] as? Int == 0 {
        guard let id = window[kCGWindowNumber as String] as? CGWindowID, !confirmed.contains(id),
              let bounds = window[kCGWindowBounds as String] as? [String: Double],
              let width = bounds["Width"], let height = bounds["Height"], height > 100, width > 100 else { continue }
        let spaces = CGSCopySpacesForWindows(CGSMainConnectionID(), 7, [id] as CFArray) as? [Int] ?? []
        print("  ghost \(id)  \(Int(width))x\(Int(height))  Spaces: \(spaces)")
    }
}
