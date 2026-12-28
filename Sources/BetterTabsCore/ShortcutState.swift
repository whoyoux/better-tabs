/// Decides what each key press means and whether other apps get to see it.
///
/// Runs inside the keyboard callback, where every key press on the Mac waits for it. So it only does simple things.
public struct ShortcutState: Sendable {
    public struct Modifiers: OptionSet, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let command = Self(rawValue: 1)
        public static let option = Self(rawValue: 2)
        public static let control = Self(rawValue: 4)
        public static let shift = Self(rawValue: 8)
    }

    public enum Key: Equatable, Sendable {
        case tab, escape, other
    }

    public enum Command: Equatable, Sendable {
        case open(backwards: Bool)
        case move(Int)
        /// The user let go of the modifier key: switch to the selected window.
        case choose
        case cancel
    }

    /// Whether to hide a key press from other apps, and what to do.
    public struct Response: Equatable, Sendable {
        public let hide: Bool
        public let command: Command?

        static let ignore = Response(hide: false, command: nil)
    }

    /// The key that has to be held: `.command` or `.option`.
    public let holdKey: Modifiers
    /// Whether to listen to other keys at all. Only while the modifier key is held.
    public private(set) var isListening = false
    public private(set) var isOpen = false
    /// Keys whose press was hidden from other apps, so their release has to be hidden too.
    private var hiddenKeys: Set<UInt16> = []

    public init(holdKey: Modifiers = .command) { self.holdKey = holdKey }

    public mutating func modifiersChanged(to modifiers: Modifiers) -> Command? {
        isListening = modifiers.contains(holdKey)
        guard !isListening else { return nil }
        hiddenKeys = []
        guard isOpen else { return nil }
        isOpen = false
        return .choose
    }

    public mutating func keyDown(_ key: Key, code: UInt16, modifiers: Modifiers) -> Response {
        guard modifiers.contains(holdKey) else { return .ignore }
        let command: Command?
        let backwards = modifiers.contains(.shift)
        switch (isOpen, key) {
        case (false, .tab) where modifiers.subtracting([holdKey, .shift]).isEmpty:
            isOpen = true
            command = .open(backwards: backwards)
        case (false, _):
            return .ignore
        case (true, .tab):
            command = .move(backwards ? -1 : 1)
        case (true, .escape):
            isOpen = false
            command = .cancel
        case (true, .other):
            command = nil
        }
        hiddenKeys.insert(code)
        return Response(hide: true, command: command)
    }

    /// - Returns: whether to hide the release from other apps.
    public mutating func keyUp(code: UInt16) -> Bool { hiddenKeys.remove(code) != nil }

    /// The switcher closed without the keyboard.
    public mutating func close() { isOpen = false }
}
