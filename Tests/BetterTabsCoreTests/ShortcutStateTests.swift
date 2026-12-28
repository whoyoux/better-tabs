import Testing
@testable import BetterTabsCore

@Suite struct ShortcutStateTests {
    private let tab: UInt16 = 48, letter: UInt16 = 0

    /// A reference, because `#expect` cannot call mutating functions of a value.
    private final class Keyboard {
        var state: ShortcutState
        init(holdKey: ShortcutState.Modifiers = .command) { state = ShortcutState(holdKey: holdKey) }
        var isListening: Bool { state.isListening }
        var isOpen: Bool { state.isOpen }
        func modifiersWillChange(to modifiers: ShortcutState.Modifiers) { state.modifiersWillChange(to: modifiers) }
        func modifiersChanged(to modifiers: ShortcutState.Modifiers, early: Bool = true) -> ShortcutState.Command? {
            if early { state.modifiersWillChange(to: modifiers) }
            return state.modifiersChanged(to: modifiers)
        }
        func keyUp(code: UInt16) -> Bool { state.keyUp(code: code) }
        var releases: Int { state.releases }
        func finishRelease(_ number: Int) -> ShortcutState.Command? { state.finishRelease(number) }
        func close() { state.close() }
        func keyDown(
            _ key: ShortcutState.Key, code: UInt16, modifiers: ShortcutState.Modifiers, isRepeat: Bool = false
        ) -> ShortcutState.Response {
            state.keyDown(key, code: code, modifiers: modifiers, isRepeat: isRepeat)
        }
    }

    private func hidden(_ command: ShortcutState.Command?) -> ShortcutState.Response { .init(hide: true, command: command) }

    @Test func listensOnlyWhileTheModifierIsHeld() {
        let state = Keyboard()
        #expect(!state.isListening)
        #expect(state.modifiersChanged(to: .shift) == nil)
        #expect(!state.isListening)
        #expect(state.modifiersChanged(to: .command) == nil)
        #expect(state.isListening)
        #expect(state.modifiersChanged(to: []) == nil)
        #expect(!state.isListening)
    }

    @Test func tapSwitches() {
        let state = Keyboard()
        _ = state.modifiersChanged(to: .command)
        #expect(state.keyDown(.tab, code: tab, modifiers: .command) == hidden(.open(backwards: false)))
        #expect(state.keyUp(code: tab))
        #expect(state.modifiersChanged(to: []) == .choose)
        #expect(!state.isOpen)
    }

    /// When the Mac is busy, the early listener sees the release before the Tab that was pressed earlier.
    @Test func tabThatArrivesAfterTheEarlyReleaseStillSwitches() {
        let state = Keyboard()
        _ = state.modifiersChanged(to: .command)
        state.modifiersWillChange(to: [])
        #expect(state.isListening)
        #expect(state.keyDown(.tab, code: tab, modifiers: .command) == hidden(.open(backwards: false)))
        #expect(state.modifiersChanged(to: [], early: false) == .choose)
        #expect(!state.isListening)
    }

    @Test func missedReleaseIsMadeUpFor() {
        let state = Keyboard()
        _ = state.modifiersChanged(to: .command)
        _ = state.keyDown(.tab, code: tab, modifiers: .command)
        #expect(state.finishRelease(state.releases) == nil) // still held
        state.modifiersWillChange(to: [])
        #expect(state.finishRelease(state.releases) == .choose)
        #expect(!state.isListening)
    }

    @Test func lateCheckLeavesTheNextPressAlone() {
        let state = Keyboard()
        _ = state.modifiersChanged(to: .command)
        _ = state.modifiersChanged(to: [])
        let first = state.releases
        _ = state.modifiersChanged(to: .command)
        #expect(state.finishRelease(first) == nil)
        #expect(state.isListening)
        // Tab was pressed before this release, but has not arrived yet.
        state.modifiersWillChange(to: [])
        #expect(state.finishRelease(first) == nil)
        #expect(state.isListening)
    }

    @Test func pressingAgainBeforeTheReleaseArrivesKeepsListening() {
        let state = Keyboard()
        _ = state.modifiersChanged(to: .command)
        _ = state.keyDown(.tab, code: tab, modifiers: .command)
        state.modifiersWillChange(to: [])
        state.modifiersWillChange(to: .command)
        #expect(state.modifiersChanged(to: [], early: false) == .choose)
        #expect(state.isListening)
        #expect(state.keyDown(.tab, code: tab, modifiers: .command) == hidden(.open(backwards: false)))
    }

    @Test func tabMovesWhileOpen() {
        let state = Keyboard()
        _ = state.modifiersChanged(to: .command)
        _ = state.keyDown(.tab, code: tab, modifiers: .command)
        #expect(state.keyDown(.tab, code: tab, modifiers: .command) == hidden(.move(1, wraps: true)))
        #expect(state.modifiersChanged(to: [.command, .shift]) == nil)
        #expect(state.keyDown(.tab, code: tab, modifiers: [.command, .shift]) == hidden(.move(-1, wraps: true)))
    }

    @Test func arrowsMoveOnlyWhileOpen() {
        let state = Keyboard()
        _ = state.modifiersChanged(to: .command)
        #expect(state.keyDown(.left, code: 123, modifiers: .command) == .ignore)
        _ = state.keyDown(.tab, code: tab, modifiers: .command)
        #expect(state.keyDown(.left, code: 123, modifiers: .command) == hidden(.move(-1, wraps: true)))
        #expect(state.keyDown(.right, code: 124, modifiers: .command) == hidden(.move(1, wraps: true)))
        #expect(state.keyDown(.up, code: 126, modifiers: .command) == hidden(.moveRow(-1)))
        #expect(state.keyDown(.down, code: 125, modifiers: .command) == hidden(.moveRow(1)))
    }

    @Test func closesAndQuitsOncePerPress() {
        let state = Keyboard()
        _ = state.modifiersChanged(to: .command)
        #expect(state.keyDown(.w, code: 13, modifiers: .command) == .ignore)
        #expect(state.keyDown(.q, code: 12, modifiers: .command) == .ignore)
        _ = state.keyDown(.tab, code: tab, modifiers: .command)
        #expect(state.keyDown(.w, code: 13, modifiers: .command) == hidden(.closeWindow))
        #expect(state.keyDown(.w, code: 13, modifiers: .command, isRepeat: true) == hidden(nil))
        #expect(state.keyDown(.q, code: 12, modifiers: .command) == hidden(.quitApp))
        #expect(state.keyDown(.q, code: 12, modifiers: .command, isRepeat: true) == hidden(nil))
    }

    @Test func heldTabStopsAtTheEnd() {
        let state = Keyboard()
        _ = state.modifiersChanged(to: .command)
        _ = state.keyDown(.tab, code: tab, modifiers: .command)
        #expect(state.keyDown(.tab, code: tab, modifiers: .command, isRepeat: true) == hidden(.move(1, wraps: false)))
    }

    /// Otherwise the switcher would open again right after a click or Escape.
    @Test func heldTabDoesNothingAfterClosing() {
        let state = Keyboard()
        _ = state.modifiersChanged(to: .command)
        _ = state.keyDown(.tab, code: tab, modifiers: .command)
        state.close()
        #expect(state.keyDown(.tab, code: tab, modifiers: .command, isRepeat: true) == hidden(nil))
        #expect(!state.isOpen)
        #expect(state.keyUp(code: tab))
        #expect(state.modifiersChanged(to: []) == nil)
    }

    @Test func otherShortcutsPassThrough() {
        let state = Keyboard()
        _ = state.modifiersChanged(to: .command)
        #expect(state.keyDown(.other, code: letter, modifiers: .command) == .ignore)
        #expect(!state.keyUp(code: letter))
        #expect(state.keyDown(.escape, code: 53, modifiers: .command) == .ignore)
        #expect(state.keyDown(.tab, code: tab, modifiers: [.command, .control]) == .ignore)
        #expect(state.keyDown(.tab, code: tab, modifiers: [.command, .option]) == .ignore)
        #expect(!state.isOpen)
    }

    /// While the switcher is open, ⌘S must not save anything in the app behind it.
    @Test func hidesEveryKeyWhileOpen() {
        let state = Keyboard()
        _ = state.modifiersChanged(to: .command)
        _ = state.keyDown(.tab, code: tab, modifiers: .command)
        #expect(state.keyDown(.other, code: letter, modifiers: .command) == hidden(nil))
        #expect(state.keyUp(code: letter))
    }

    @Test func escapeCancels() {
        let state = Keyboard()
        _ = state.modifiersChanged(to: .command)
        _ = state.keyDown(.tab, code: tab, modifiers: .command)
        #expect(state.keyDown(.escape, code: 53, modifiers: .command) == hidden(.cancel))
        #expect(state.modifiersChanged(to: []) == nil)
    }

    /// The listener can be turned off a moment late, when the user is already typing.
    @Test func neverTouchesNormalTyping() {
        let state = Keyboard()
        _ = state.modifiersChanged(to: .command)
        #expect(state.keyDown(.tab, code: tab, modifiers: []) == .ignore)
    }

    @Test func optionInsteadOfCommand() {
        let state = Keyboard(holdKey: .option)
        _ = state.modifiersChanged(to: .command)
        #expect(!state.isListening)
        _ = state.modifiersChanged(to: .option)
        #expect(state.keyDown(.tab, code: tab, modifiers: .option) == hidden(.open(backwards: false)))
    }
}
