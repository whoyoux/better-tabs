import AppKit
import BetterTabsCore
import OSLog

/// Joins the shortcut, the list of windows and the switch itself.
final class Switcher {
    private let tracker = WindowTracker()
    private lazy var hotKey = HotKey { [weak self] in self?.handle($0) }
    private var selection: Selection?

    private static let log = Logger(subsystem: "dev.whxx.bettertabs", category: "switcher")

    /// - Returns: false when macOS does not allow it.
    func start() -> Bool {
        guard hotKey.start() else { return false }
        tracker.start()
        return true
    }

    func stop() {
        hotKey.stop()
        tracker.stop()
        selection = nil
    }

    private func handle(_ command: ShortcutState.Command) {
        Self.log.debug("\(String(describing: command), privacy: .public)")
        switch command {
        case .open(let backwards):
            selection = Selection(tracker.list.choices(), focused: tracker.list.focused, backwards: backwards)
        case .move(let steps):
            selection?.move(by: steps)
        case .choose:
            if let selection {
                Self.log.debug("switch to \(selection.selected.id, privacy: .public), place \(selection.index + 1, privacy: .public) of \(selection.windows.count, privacy: .public)")
                tracker.activate(selection.selected)
            }
            selection = nil
        case .cancel:
            selection = nil
        }
    }
}
