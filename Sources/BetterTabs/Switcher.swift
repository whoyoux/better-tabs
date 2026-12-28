import AppKit
import BetterTabsCore
import OSLog

/// Joins the shortcut, the list of windows, the panel and the switch itself.
final class Switcher {
    private let tracker = WindowTracker()
    private let panel = SwitcherPanel()
    private lazy var hotKey = HotKey { [weak self] in self?.handle($0) }
    /// Set while the switcher is open, also before the panel is on screen.
    private var selection: Selection?
    /// Counts openings, so a delayed panel does not appear for one that is over.
    private var opening = 0

    /// A quick ⌘Tab is over before this, and then the panel would only flash.
    private static let panelDelay = DispatchTimeInterval.milliseconds(120)
    private static let log = Logger(subsystem: "dev.whxx.bettertabs", category: "switcher")

    /// - Returns: false when macOS does not allow it.
    func start() -> Bool {
        guard hotKey.start() else { return false }
        tracker.start()
        panel.prepare()
        return true
    }

    func stop() {
        close()
        hotKey.stop()
        tracker.stop()
    }

    private func handle(_ command: ShortcutState.Command) {
        Self.log.debug("\(String(describing: command), privacy: .public)")
        switch command {
        case .open(let backwards):
            open(backwards: backwards)
        case .move(let steps):
            selection?.move(by: steps)
            selectionChanged()
        case .choose:
            choose()
        case .cancel:
            close()
        }
    }

    private func open(backwards: Bool) {
        selection = Selection(tracker.list.choices(), focused: tracker.list.focused, backwards: backwards)
        opening += 1
        let number = opening
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.panelDelay) { [weak self] in
            guard let self, opening == number, selection != nil else { return }
            showPanel()
        }
    }

    private func showPanel() {
        guard let selection else { return }
        let start = ContinuousClock.now
        panel.show(selection.windows.map(tile), selected: selection.index)
        CATransaction.flush()
        Self.log.debug("panel with \(selection.windows.count, privacy: .public) tiles in \(start.duration(to: .now) / .milliseconds(1), privacy: .public) ms")
    }

    private func selectionChanged() {
        if let selection, panel.isVisible { panel.content.select(selection.index) }
    }

    private func choose() {
        guard let selection else { return }
        Self.log.debug("switch to \(selection.selected.id, privacy: .public), place \(selection.index + 1, privacy: .public) of \(selection.windows.count, privacy: .public)")
        close()
        tracker.activate(selection.selected)
    }

    private func close() {
        selection = nil
        panel.orderOut(nil)
    }

    private func tile(for window: AppWindow) -> Tile {
        let app = tracker.apps[window.app]
        let names = app?.names ?? []
        return Tile(
            icon: app?.icon, title: WindowTitle.short(window.title, appNames: names), appName: names.first ?? "",
            state: window.isMinimized ? .minimized : tracker.list.hiddenApps.contains(window.app) ? .hidden : .normal
        )
    }
}
