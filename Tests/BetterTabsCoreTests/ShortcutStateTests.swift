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
        func modifiersChanged(to modifiers: ShortcutState.Modifiers) -> ShortcutState.Command? { state.modifiersChanged(to: modifiers) }
        func keyUp(code: UInt16) -> Bool { state.keyUp(code: code) }
        func keyDown(_ key: ShortcutState.Key, code: UInt16, modifiers: ShortcutState.Modifiers) -> ShortcutState.Response {
            state.keyDown(key, code: code, modifiers: modifiers)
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

    @Test func tabMovesWhileOpen() {
        let state = Keyboard()
        _ = state.modifiersChanged(to: .command)
        _ = state.keyDown(.tab, code: tab, modifiers: .command)
        #expect(state.keyDown(.tab, code: tab, modifiers: .command) == hidden(.move(1)))
        #expect(state.modifiersChanged(to: [.command, .shift]) == nil)
        #expect(state.keyDown(.tab, code: tab, modifiers: [.command, .shift]) == hidden(.move(-1)))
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
