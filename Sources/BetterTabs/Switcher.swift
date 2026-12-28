import AppKit
import BetterTabsCore
import OSLog

/// Joins the shortcut, the list of windows, the panel and the switch itself.
final class Switcher {
    private let preferences: Preferences
    private let capturePermission: CapturePermission
    private let tracker = WindowTracker()
    private let panel = SwitcherPanel()
    private lazy var hotKey = HotKey { [weak self] in self?.handle($0) }
    /// Set while the switcher is open, also before the panel is on screen.
    private var selection: Selection?
    /// Counts openings, so a delayed panel does not appear for one that is over.
    private var opening = 0
    /// Runs only while the switcher is open.
    private var modifierCheck: Timer?
    private var clickMonitor: Any?

    private let camera = WindowCamera()
    /// Pictures from earlier, shown until there are new ones.
    private var thumbnails = RecentCache<CGWindowID, CGImage>(limit: 16 << 20)
    /// Decided when the panel opens, and nil while it is closed.
    private var showsThumbnails: Bool?

    /// The window VoiceOver was told about, so changes in other windows do not repeat it.
    private var announced: CGWindowID?

    /// A quick ⌘Tab is over before this, and then the panel would only flash.
    private static let panelDelay = DispatchTimeInterval.milliseconds(120)
    private static let missionControlDelay = DispatchTimeInterval.milliseconds(50)
    private static let log = Logger(subsystem: "dev.whxx.bettertabs", category: "switcher")

    init(preferences: Preferences, capturePermission: CapturePermission) {
        self.preferences = preferences
        self.capturePermission = capturePermission
        if preferences.showsThumbnails { capturePermission.refresh() }
        followShortcut()
    }

    /// - Returns: false when macOS does not allow it.
    func start() -> Bool {
        guard hotKey.start() else { return false }
        tracker.onChange = { [weak self] in self?.windowsChanged() }
        panel.content.onHover = { [weak self] in self?.hover($0) }
        panel.content.onClick = { [weak self] in self?.click($0) }
        tracker.start()
        panel.prepare()
        return true
    }

    func stop() {
        close()
        hotKey.stop()
        tracker.stop()
    }

    /// The other preferences are read when the switcher opens.
    private func followShortcut() {
        hotKey.holdKey = withObservationTracking { preferences.shortcut.holdKey } onChange: { [weak self] in
            // Called before the change.
            DispatchQueue.main.async { self?.followShortcut() }
        }
    }

    private func handle(_ command: ShortcutState.Command) {
        Self.log.debug("\(String(describing: command), privacy: .public)")
        switch command {
        case .open(let backwards):
            open(backwards: backwards)
        case .move(let steps, let wraps):
            selection?.move(by: steps, wraps: wraps)
            selectionChanged()
        case .moveRow(let rows):
            guard let selection, panel.isVisible else { return }
            self.selection?.select(panel.content.layout.tile(from: selection.index, rows: rows))
            selectionChanged()
        case .closeWindow:
            // Only what the user can see. The tile goes away when the window does, which the app may refuse.
            if let selection, panel.isVisible { tracker.close(selection.selected) }
        case .quitApp:
            if let selection, panel.isVisible { tracker.quit(selection.selected.app) }
        case .choose:
            choose()
        case .cancel:
            close()
        }
    }

    private func open(backwards: Bool) {
        selection = Selection(tracker.list.choices(preferences.filter), focused: tracker.list.focused, backwards: backwards)
        guard selection != nil else { return }
        opening += 1
        let number = opening
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.panelDelay) { [weak self] in
            if let self, opening == number { showPanel() }
        }
        modifierCheck?.invalidate()
        modifierCheck = .scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.hotKey.checkModifiers() }
        }
    }

    /// Windows can close, and change their titles, while the switcher is open.
    private func windowsChanged() {
        guard let selection else { return }
        self.selection = selection.updated(from: tracker.list.windows)
        if self.selection == nil {
            close()
            hotKey.close()
        } else if panel.isVisible {
            showPanel()
        }
    }

    private func showPanel() {
        guard let selection else { return }
        if clickMonitor == nil {
            // Sees only clicks in other apps. They still get the click.
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
                self?.close()
                self?.hotKey.close()
            }
        }
        let start = ContinuousClock.now
        let isOpening = showsThumbnails == nil
        let withThumbnails = showsThumbnails ?? (preferences.showsThumbnails && capturePermission.isGranted)
        showsThumbnails = withThumbnails
        panel.show(selection.windows.map(tile), selected: selection.index, tileSize: preferences.tileSize, thumbnails: withThumbnails)
        CATransaction.flush()
        Self.log.debug("panel with \(selection.windows.count, privacy: .public) tiles in \(start.duration(to: .now) / .milliseconds(1), privacy: .public) ms")
        if isOpening, withThumbnails { takePictures(for: selection) }
        announce()
    }

    /// The selected window first, then the ones after it.
    private func takePictures(for selection: Selection) {
        let known = Set(tracker.list.windows.map(\.id))
        thumbnails.removeAll { !known.contains($0) }
        let order = (selection.windows[selection.index...] + selection.windows[..<selection.index]).map(\.id)
        let picture = panel.content.layout.picture, scale = panel.backingScaleFactor
        camera.takePictures(of: order, size: CGSize(width: picture.width * scale, height: picture.height * scale)) { [weak self] id, image in
            guard let self else { return }
            thumbnails.store(image, for: id, cost: image.bytesPerRow * image.height)
            if let index = self.selection?.windows.firstIndex(where: { $0.id == id }) { panel.content.setThumbnail(image, at: index) }
        }
    }

    private func selectionChanged() {
        guard let selection, panel.isVisible else { return }
        panel.content.select(selection.index)
        announce()
    }

    /// VoiceOver follows the keyboard, which the panel never gets. So it has to be told what is selected.
    private func announce() {
        guard let window = selection?.selected, window.id != announced, NSWorkspace.shared.isVoiceOverEnabled else { return }
        announced = window.id
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [
            .announcement: tile(for: window).spoken, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    private func hover(_ index: Int) {
        guard let selection, selection.index != index else { return }
        self.selection?.select(index)
        selectionChanged()
    }

    private func click(_ index: Int) {
        selection?.select(index)
        choose()
        hotKey.close()
    }

    private func choose() {
        guard let selection else { return }
        Self.log.debug("switch to \(selection.selected.id, privacy: .public), place \(selection.index + 1, privacy: .public) of \(selection.windows.count, privacy: .public)")
        close()
        tracker.activate(selection.selected)
        // Not at once, so that it does not hold up the next ⌘Tab when they come quickly one after another.
        let number = opening
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.missionControlDelay) { [weak self] in
            if self?.opening == number { MissionControl.closeIfOpen() }
        }
    }

    private func close() {
        selection = nil
        modifierCheck?.invalidate()
        clickMonitor.map(NSEvent.removeMonitor)
        clickMonitor = nil
        camera.stop()
        showsThumbnails = nil
        announced = nil
        panel.orderOut(nil)
    }

    private func tile(for window: AppWindow) -> Tile {
        let app = tracker.apps[window.app]
        let names = app?.names ?? []
        return Tile(
            icon: app?.icon, thumbnail: showsThumbnails == true ? thumbnails[window.id] : nil,
            title: WindowTitle.short(window.title, appNames: names), appName: names.first ?? "",
            state: window.isMinimized ? .minimized : tracker.list.hiddenApps.contains(window.app) ? .hidden : .normal
        )
    }
}
