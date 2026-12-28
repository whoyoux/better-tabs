import ApplicationServices
import Foundation

/// Every private function the app uses. macOS has no public way to bring one particular window to the front, or to find
/// windows on other Spaces.
///
/// They are looked up while the app runs, so one that a future macOS removes turns off a feature instead of stopping the
/// app from launching. All of them are safe to call from any thread.
nonisolated enum PrivateAPI {
    // MARK: - Accessibility

    /// The window number that connects an Accessibility element with the window list.
    static func windowID(of element: AXUIElement) -> CGWindowID? {
        typealias Function = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
        guard let function: Function = getWindow.as() else { return nil }
        var id: CGWindowID = 0
        return function(element, &id) == .success && id != 0 ? id : nil
    }

    /// Makes an element from an app and the number the app gave it, without asking the app for its windows.
    /// The element may not exist.
    static func element(pid: pid_t, number: UInt64) -> AXUIElement? {
        typealias Function = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
        guard let function: Function = createWithRemoteToken.as() else { return nil }
        var token = Data()
        withUnsafeBytes(of: pid) { token.append(contentsOf: $0) }
        withUnsafeBytes(of: Int32(0)) { token.append(contentsOf: $0) }
        withUnsafeBytes(of: Int32(0x636f_636f)) { token.append(contentsOf: $0) } // "coco"
        withUnsafeBytes(of: number) { token.append(contentsOf: $0) }
        return function(token as CFData)?.takeRetainedValue()
    }

    // MARK: - Spaces

    /// The Spaces a window is on. Empty for some windows that are not really there.
    static func spaces(of window: CGWindowID) -> Set<Int> {
        typealias Function = @convention(c) (UInt32, Int32, CFArray) -> Unmanaged<CFArray>?
        guard let connection, let function: Function = copySpacesForWindows.as() else { return [] }
        let everySpace: Int32 = 7
        let spaces = function(connection, everySpace, [window] as CFArray)?.takeRetainedValue() as? [Int]
        return Set(spaces ?? [])
    }

    /// The Spaces that are on a display right now, one for each display.
    static func visibleSpaces() -> Set<Int> {
        typealias Function = @convention(c) (UInt32) -> Unmanaged<CFArray>?
        guard let connection, let function: Function = copyManagedDisplaySpaces.as() else { return [] }
        let displays = function(connection)?.takeRetainedValue() as? [[String: Any]] ?? []
        return Set(displays.compactMap { ($0["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int })
    }

    // MARK: - Switching

    /// Brings one window of an app to the front and gives it the keyboard. The app's other windows stay where they are.
    /// - Returns: false when macOS does not have the needed functions or refused.
    static func focus(window: CGWindowID, of pid: pid_t) -> Bool {
        typealias GetProcess = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
        typealias SetFront = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
        typealias PostEvent = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError
        guard let getProcess: GetProcess = getProcessForPID.as(), let setFront: SetFront = setFrontProcess.as() else { return false }

        var process = ProcessSerialNumber()
        let chosenByUser: UInt32 = 0x200
        guard getProcess(pid, &process) == noErr, setFront(&process, window, chosenByUser) == .success else { return false }

        // The app is in front now, but still sends keys to the window it used last. A click far outside its windows,
        // addressed to this one, makes it the key window. The method and the layout of the event are from yabai (MIT).
        guard let postEvent: PostEvent = postEventRecord.as() else { return true }
        var event = [UInt8](repeating: 0, count: 0xf8)
        event[0x04] = 0xf8
        event[0x3a] = 0x10
        withUnsafeBytes(of: window) { event.replaceSubrange(0x3c..<0x40, with: $0) }
        event.replaceSubrange(0x20..<0x30, with: repeatElement(0xff, count: 0x10))
        for mouseDownThenUp: UInt8 in [1, 2] {
            event[0x08] = mouseDownThenUp
            _ = postEvent(&process, &event)
        }
        return true
    }

    /// Opens Mission Control, or closes it when it is open.
    static func toggleMissionControl() {
        typealias Function = @convention(c) (CFString, Int32) -> Void
        let function: Function? = sendDockNotification.as()
        function?("com.apple.expose.awake" as CFString, 0)
    }

    // MARK: - Lookup

    /// The address of a function, or nothing when this macOS does not have it.
    private struct Symbol: @unchecked Sendable {
        let address: UnsafeMutableRawPointer?

        init(_ name: String) {
            // SkyLight is loaded by AppKit already. This only makes sure that it can be searched.
            _ = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
            address = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) // RTLD_DEFAULT
        }

        func `as`<Function>() -> Function? { address.map { unsafeBitCast($0, to: Function.self) } }
    }

    private static let getWindow = Symbol("_AXUIElementGetWindow")
    private static let createWithRemoteToken = Symbol("_AXUIElementCreateWithRemoteToken")
    private static let mainConnection = Symbol("CGSMainConnectionID")
    private static let copySpacesForWindows = Symbol("CGSCopySpacesForWindows")
    private static let copyManagedDisplaySpaces = Symbol("CGSCopyManagedDisplaySpaces")
    private static let getProcessForPID = Symbol("GetProcessForPID")
    private static let setFrontProcess = Symbol("_SLPSSetFrontProcessWithOptions")
    private static let postEventRecord = Symbol("SLPSPostEventRecordTo")
    private static let sendDockNotification = Symbol("CoreDockSendNotification")

    private static let connection: UInt32? = {
        typealias Function = @convention(c) () -> UInt32
        let function: Function? = mainConnection.as()
        return function?()
    }()
}
