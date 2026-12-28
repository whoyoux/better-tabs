import AppKit
import BetterTabsCore
import OSLog

/// Keeps the list of windows up to date from notifications, so it is ready before ⌘Tab is pressed.
final class WindowTracker {
    private(set) var list = WindowList() { didSet { onChange?() } }
    private(set) var apps: [pid_t: AppDescription] = [:]
    var onChange: (() -> Void)?
    private var watchers: [pid_t: AppWatcher] = [:]
    private var observations: [any NSObjectProtocol] = []
    /// When to look which window has the keyboard. Only the last plan counts.
    private var focusCheck: (time: DispatchTime, number: Int) = (.now(), 0)

    private static let log = Logger(subsystem: "dev.whxx.bettertabs", category: "windows")

    func start() {
        guard watchers.isEmpty else { return }
        startTime = .now
        WindowElement.setTimeout(1)
        list = WindowList(stackingOrder: Self.windowsOnScreen())
        let workspace = NSWorkspace.shared
        on(NSWorkspace.didLaunchApplicationNotification) { tracker, app in tracker.watch(app) }
        on(NSWorkspace.didTerminateApplicationNotification) { tracker, app in tracker.forget(app.processIdentifier) }
        on(NSWorkspace.didHideApplicationNotification) { tracker, app in tracker.list.setHidden(true, app: app.processIdentifier) }
        on(NSWorkspace.didUnhideApplicationNotification) { tracker, app in tracker.list.setHidden(false, app: app.processIdentifier) }
        on(NSWorkspace.didActivateApplicationNotification) { tracker, app in
            tracker.watch(app) // Some apps get a Dock icon only when they open a window.
            tracker.planFocusCheck()
        }
        observations.append(workspace.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.watchers.values.forEach { $0.planRefresh() }
                self?.planFocusCheck()
            }
        })
        workspace.runningApplications.forEach(watch)
        planFocusCheck()
    }

    func stop() {
        observations.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observations = []
        watchers.values.forEach { $0.stop() }
        watchers = [:]
        apps = [:]
        list = WindowList()
    }

    /// Switches to a window and counts it as used at once, without waiting for macOS to confirm.
    func activate(_ window: AppWindow) {
        guard let watcher = watchers[window.app] else { return }
        watcher.activate(window.id)
        list.focus(window.id)
        // While apps change places, the new one can still name its previous window. So look again only when it is over.
        planFocusCheck(after: .milliseconds(400))
    }

    func close(_ window: AppWindow) { watchers[window.app]?.close(window.id) }

    /// Asks politely, so the app can still offer to save changes.
    func quit(_ app: pid_t) {
        // Without Finder there is no desktop, and it has no Quit in its menu either.
        guard let app = watchers[app]?.app, app.bundleIdentifier != "com.apple.finder" else { return }
        app.terminate()
    }

    // MARK: - Apps

    private func watch(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard app.activationPolicy == .regular, pid > 0, pid != getpid(), watchers[pid] == nil else { return }
        let watcher = AppWatcher(app) { [weak self] watcher, report in
            // A late answer from an app that has quit already.
            guard let self, watchers[watcher.pid] === watcher else { return }
            received(report, from: watcher.pid)
        }
        watchers[pid] = watcher
        list.setHidden(app.isHidden, app: pid)
        watcher.start()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let description = AppDescription(app)
            DispatchQueue.main.async {
                if self?.watchers[pid] === watcher { self?.apps[pid] = description }
            }
        }
    }

    private func forget(_ pid: pid_t) {
        watchers.removeValue(forKey: pid)?.stop()
        apps[pid] = nil
        list.remove(app: pid)
        logList()
    }

    private func received(_ report: AppWatcher.Report, from pid: pid_t) {
        switch report {
        case .windows(let windows, let first):
            // The first report of an app that has just started brings new windows. At the start, everything is old.
            list.update(windows, of: pid, justOpened: !first || hasSettled)
            // A focused window can be reported before it is in the list.
            if list.focused == nil, pid == Self.activeApp { planFocusCheck() }
            logList()
        case .title(let title, let id):
            list.setTitle(title, of: id)
        case .focusChanged:
            if pid == Self.activeApp { planFocusCheck() }
        }
    }

    /// Whether the app has been running long enough to know the windows that were open before it.
    private var hasSettled: Bool { startTime.duration(to: .now) > .seconds(5) }
    private var startTime = ContinuousClock.now

    // MARK: - Focus

    private static var activeApp: pid_t? { NSWorkspace.shared.frontmostApplication?.processIdentifier }

    /// Looks which window has the keyboard, once things have calmed down. A click in another app can report that app's
    /// previous window for a moment, which would mix up the order.
    private func planFocusCheck(after delay: DispatchTimeInterval = .milliseconds(80)) {
        focusCheck = (max(focusCheck.time, .now() + delay), focusCheck.number + 1)
        let number = focusCheck.number
        DispatchQueue.main.asyncAfter(deadline: focusCheck.time) { [weak self] in
            guard let self, focusCheck.number == number else { return }
            checkFocus(number)
        }
    }

    private func checkFocus(_ number: Int) {
        guard let pid = Self.activeApp, let watcher = watchers[pid] else { return list.focus(nil) }
        watcher.readFocus { [weak self] id in
            guard let self, focusCheck.number == number, Self.activeApp == pid else { return }
            list.focus(id)
            logList()
        }
    }

    // MARK: - Helpers

    private func on(_ name: Notification.Name, _ handle: @escaping @MainActor (WindowTracker, NSRunningApplication) -> Void) {
        observations.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if let self, let app { handle(self, app) }
            }
        })
    }

    /// Front to back.
    private static func windowsOnScreen() -> [CGWindowID] {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.filter { $0[kCGWindowLayer as String] as? Int == 0 }.compactMap { $0[kCGWindowNumber as String] as? CGWindowID }
    }

    /// Never contains titles. To see it: `log stream --level debug --predicate 'subsystem == "dev.whxx.bettertabs"'`
    private func logList() {
        Self.log.debug("\(self.logLine, privacy: .public)")
    }

    private var logLine: String {
        let windows = list.windows.map { window in
            "\(window.id)" + (window.id == list.focused ? "*" : "") + (window.isMinimized ? "m" : "")
                + (window.isOnOtherSpace ? "s" : "") + (list.hiddenApps.contains(window.app) ? "h" : "")
        }
        return "list: " + windows.joined(separator: " ")
    }
}
