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
        case tab, escape, left, right, up, down, w, q, other
    }

    public enum Command: Equatable, Sendable {
        case open(backwards: Bool)
        /// `wraps` is false while a key is held down, so that it stops at the end instead of spinning around.
        case move(Int, wraps: Bool)
        case moveRow(Int)
        case closeWindow
        case quitApp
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
    /// What the early listener saw last.
    private var isHeld = false
    /// How many times the early listener saw the modifier key go up.
    public private(set) var releases = 0
    public private(set) var isOpen = false
    /// Keys whose press was hidden from other apps, so their release has to be hidden too.
    private var hiddenKeys: Set<UInt16> = []

    public init(holdKey: Modifiers = .command) { self.holdKey = holdKey }

    /// The early listener sees modifier keys before other keys can arrive. Only starts the listening: a Tab that was
    /// pressed before the release may still be on its way.
    public mutating func modifiersWillChange(to modifiers: Modifiers) {
        if isHeld, !modifiers.contains(holdKey) { releases += 1 }
        isHeld = modifiers.contains(holdKey)
        if isHeld { isListening = true }
    }

    /// The same change, seen in the right order with the other keys.
    public mutating func modifiersChanged(to modifiers: Modifiers) -> Command? {
        guard !modifiers.contains(holdKey) else { return nil }
        // The key can be down again already.
        isListening = isHeld
        hiddenKeys = []
        guard isOpen else { return nil }
        isOpen = false
        return .choose
    }

    /// Makes up for a release that only the early listener saw. Does nothing when there was another one since: a key that
    /// was pressed before that one may still be on its way.
    public mutating func finishRelease(_ number: Int) -> Command? {
        number == releases && isListening && !isHeld ? modifiersChanged(to: []) : nil
    }

    /// - Parameter isRepeat: whether macOS made this one up, because the key is held down.
    public mutating func keyDown(_ key: Key, code: UInt16, modifiers: Modifiers, isRepeat: Bool = false) -> Response {
        guard modifiers.contains(holdKey) else { return .ignore }
        // The switcher has just closed, and the key is still down. It must not open again or reach the app behind it.
        if !isOpen, isRepeat, hiddenKeys.contains(code) { return Response(hide: true, command: nil) }
        let command: Command?
        let backwards = modifiers.contains(.shift)
        switch (isOpen, key) {
        case (false, .tab) where modifiers.subtracting([holdKey, .shift]).isEmpty:
            isOpen = true
            command = .open(backwards: backwards)
        case (false, _):
            return .ignore
        case (true, .tab):
            command = .move(backwards ? -1 : 1, wraps: !isRepeat)
        case (true, .left):
            command = .move(-1, wraps: !isRepeat)
        case (true, .right):
            command = .move(1, wraps: !isRepeat)
        case (true, .up):
            command = .moveRow(-1)
        case (true, .down):
            command = .moveRow(1)
        case (true, .escape):
            isOpen = false
            command = .cancel
        // Once per press. A key held a moment too long must not close one window after another.
        case (true, .w):
            command = isRepeat ? nil : .closeWindow
        case (true, .q):
            command = isRepeat ? nil : .quitApp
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
