import BetterTabsCore
import CoreGraphics
import Foundation
import OSLog
import Synchronization

/// Catches ⌘Tab before the system does.
///
/// Two event taps do this. One sees only modifier keys. The other one sees all keys, and is on only while ⌘ is held, so
/// normal typing never passes through the app. When the app quits or crashes, macOS removes both, and the system switcher
/// works again.
///
/// The first tap sits one step earlier in the system than the second. A Tab that comes at the same moment as ⌘ then waits
/// until the second tap is on. With both at the same step, about one in ten got past, and the system switcher opened.
///
/// Releasing ⌘ counts only when the second tap sees it. The first one can see it before a Tab that was pressed earlier.
///
/// Both run on a thread of their own, because every key press waits for them.
nonisolated final class HotKey: @unchecked Sendable {
    private struct Taps: @unchecked Sendable {
        let modifiers: CFMachPort
        let keys: CFMachPort
    }

    private struct State {
        var shortcut: ShortcutState
        var taps: Taps?
    }

    private let state: Mutex<State>
    private let onCommand: @MainActor (ShortcutState.Command) -> Void
    @MainActor private var runLoop: CFRunLoop?

    private static let log = Logger(subsystem: "dev.whxx.bettertabs", category: "shortcut")

    init(onCommand: @escaping @MainActor (ShortcutState.Command) -> Void) {
        state = Mutex(State(shortcut: ShortcutState()))
        self.onCommand = onCommand
    }

    /// - Returns: false when macOS refuses, because the permission is missing.
    @MainActor func start() -> Bool {
        guard runLoop == nil else { return true }
        guard let modifiers = makeTap(at: .cghidEventTap, for: [.flagsChanged], callback: { _, type, event, context in
            Unmanaged<HotKey>.fromOpaque(context!).takeUnretainedValue().early(type, event)
            return Unmanaged.passUnretained(event)
        }), let keys = makeTap(at: .cgSessionEventTap, for: [.keyDown, .keyUp, .flagsChanged], callback: { _, type, event, context in
            let hide = Unmanaged<HotKey>.fromOpaque(context!).takeUnretainedValue().shouldHide(type, event)
            return hide ? nil : Unmanaged.passUnretained(event)
        }) else { return false }
        CGEvent.tapEnable(tap: keys, enable: false)
        let taps = Taps(modifiers: modifiers, keys: keys)
        state.withLock { $0.taps = taps }

        nonisolated(unsafe) var threadRunLoop: CFRunLoop?
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread {
            for tap in [taps.modifiers, taps.keys] {
                CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
            }
            threadRunLoop = CFRunLoopGetCurrent()
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Keyboard"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        runLoop = threadRunLoop
        return true
    }

    /// Lets go of the keyboard at once. A tap that stays after the permission was taken away can block it.
    @MainActor func stop() {
        let taps = state.withLock { state in
            defer { state = State(shortcut: ShortcutState(holdKey: state.shortcut.holdKey)) }
            return state.taps
        }
        guard let taps, let runLoop else { return }
        for tap in [taps.modifiers, taps.keys] {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        CFRunLoopStop(runLoop)
        self.runLoop = nil
    }

    /// The key that has to be held. Works at once, also while the app is listening.
    var holdKey: ShortcutState.Modifiers {
        get { state.withLock { $0.shortcut.holdKey } }
        set { state.withLock { if $0.shortcut.holdKey != newValue { $0.shortcut = ShortcutState(holdKey: newValue) } } }
    }

    /// The switcher closed without the keyboard, for example with a click.
    func close() { state.withLock { $0.shortcut.close() } }

    /// Looks whether the modifier key is still held, in case macOS did not tell. An open switcher would stay forever.
    @MainActor func checkModifiers() { onKeyboardThread { $0.readModifiers() } }

    /// Changes to the taps happen only there, so they cannot get in the way of a key press.
    @MainActor private func onKeyboardThread(_ work: @escaping @Sendable (HotKey) -> Void) {
        guard let runLoop else { return }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { @Sendable [self] in work(self) }
        CFRunLoopWakeUp(runLoop)
    }

    // MARK: - On the keyboard thread

    private func makeTap(at step: CGEventTapLocation, for types: [CGEventType], callback: @escaping CGEventTapCallBack) -> CFMachPort? {
        CGEvent.tapCreate(
            tap: step, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: types.reduce(0) { $0 | 1 << $1.rawValue },
            callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
    }

    /// The first tap, for modifier keys only.
    private func early(_ type: CGEventType, _ event: CGEvent) {
        switch type {
        case .flagsChanged:
            let modifiers = ShortcutState.Modifiers(event.flags)
            let (before, after) = state.withLock { state in
                let before = state.shortcut
                state.shortcut.modifiersWillChange(to: modifiers)
                return (before, state.shortcut)
            }
            listenToKeys(after.isListening)
            if after.releases != before.releases {
                // The second tap normally sees the release right after this. If it does not, typing must not go through it.
                // Does not ask macOS for the state of the keys, which can be a moment old when ⌘ is pressed again.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    self?.onKeyboardThread { $0.apply { $0.finishRelease(after.releases) } }
                }
            }
        case .tapDisabledByTimeout:
            recover()
        default:
            break
        }
    }

    /// The second tap, for all keys while the modifier key is held.
    private func shouldHide(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .flagsChanged:
            let modifiers = ShortcutState.Modifiers(event.flags)
            apply { $0.modifiersChanged(to: modifiers) }
            return false
        case .keyDown:
            let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let response = state.withLock {
                $0.shortcut.keyDown(.init(event, code: code), code: code, modifiers: .init(event.flags), isRepeat: isRepeat)
            }
            send(response.command)
            return response.hide
        case .keyUp:
            return state.withLock { $0.shortcut.keyUp(code: UInt16(event.getIntegerValueField(.keyboardEventKeycode))) }
        case .tapDisabledByTimeout:
            recover()
            return false
        default:
            // Includes tapDisabledByUserInput. That one also arrives when this app turns off `keys`, but late: ⌘ can be down
            // again by then. Reacting to it made the app miss every other ⌘Tab.
            return false
        }
    }

    private func apply(_ change: (inout ShortcutState) -> ShortcutState.Command?) {
        let (command, isListening) = state.withLock { state in (change(&state.shortcut), state.shortcut.isListening) }
        listenToKeys(isListening)
        send(command)
    }

    private func listenToKeys(_ on: Bool) {
        guard let taps = state.withLock({ $0.taps }), CGEvent.tapIsEnabled(tap: taps.keys) != on else { return }
        CGEvent.tapEnable(tap: taps.keys, enable: on)
    }

    private func readModifiers() {
        let modifiers = ShortcutState.Modifiers(CGEventSource.flagsState(.combinedSessionState))
        apply {
            $0.modifiersWillChange(to: modifiers)
            return $0.modifiersChanged(to: modifiers)
        }
    }

    /// macOS turned a tap off, because the Mac was too busy to answer in time.
    private func recover() {
        Self.log.error("macOS turned the shortcut off for a moment")
        guard let taps = state.withLock({ $0.taps }) else { return }
        CGEvent.tapEnable(tap: taps.modifiers, enable: true)
        // ⌘ may have been pressed or released without us.
        readModifiers()
    }

    private func send(_ command: ShortcutState.Command?) {
        guard let command else { return }
        DispatchQueue.main.async { [onCommand] in onCommand(command) }
    }
}

private nonisolated extension ShortcutState.Modifiers {
    init(_ flags: CGEventFlags) {
        self = []
        if flags.contains(.maskCommand) { insert(.command) }
        if flags.contains(.maskAlternate) { insert(.option) }
        if flags.contains(.maskControl) { insert(.control) }
        if flags.contains(.maskShift) { insert(.shift) }
    }
}

private nonisolated extension ShortcutState.Key {
    init(_ event: CGEvent, code: UInt16) {
        switch code {
        case 48: self = .tab
        case 53: self = .escape
        case 123: self = .left
        case 124: self = .right
        case 125: self = .down
        case 126: self = .up
        default:
            // Letters by what is printed on them. On keyboards without Latin letters, by their usual place.
            var length = 0
            var character: UniChar = 0
            event.keyboardGetUnicodeString(maxStringLength: 1, actualStringLength: &length, unicodeString: &character)
            switch (length > 0 ? character : 0, code) {
            case (0x77, _), (0x57, _), (0x80..., 13): self = .w
            case (0x71, _), (0x51, _), (0x80..., 12): self = .q
            default: self = .other
            }
        }
    }
}
