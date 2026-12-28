import AppKit
import BetterTabsCore
import Synchronization

/// Watches the windows of one app.
///
/// Every question to the app is asked on a queue of its own, so an app that does not answer holds up only itself.
nonisolated final class AppWatcher: @unchecked Sendable {
    enum Report: Sendable {
        /// Everything that is known about the app's windows.
        case windows([AppWindow], first: Bool)
        case title(String, of: CGWindowID)
        /// Another window of the app may have the keyboard now.
        case focusChanged
    }

    let app: NSRunningApplication
    let pid: pid_t
    private let element: WindowElement
    private let queue: DispatchQueue
    private let report: @MainActor (AppWatcher, Report) -> Void

    /// Known windows. Also read by `activate`, which must not wait for the queue.
    private let elements = Mutex<[CGWindowID: WindowElement]>([:])

    // Used only on the queue.
    private var windows: [CGWindowID: AppWindow] = [:]
    private var observer: AXObserver?
    private var isFirstReport = true
    private var refreshIsPlanned = false
    private var lateRefreshIsPlanned = false
    private var changedTitles: Set<CGWindowID> = []
    private var failures = 0

    init(_ app: NSRunningApplication, report: @escaping @MainActor (AppWatcher, Report) -> Void) {
        self.app = app
        self.report = report
        pid = app.processIdentifier
        element = WindowElement(app: pid)
        queue = DispatchQueue(label: "app-\(pid)", qos: .userInitiated, target: .global(qos: .userInitiated))
    }

    func start() {
        queue.async { [self] in
            observe()
            refresh()
        }
    }

    func stop() {
        queue.async { [self] in
            guard let observer else { return }
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            self.observer = nil
            // A notification can be in progress on the main thread, and it uses this object without holding on to it.
            DispatchQueue.main.async { withExtendedLifetime(self) {} }
        }
    }

    func activate(_ id: CGWindowID) {
        guard let window = elements.withLock({ $0[id] }) else { return }
        DispatchQueue.global(qos: .userInteractive).async { [app] in WindowActivator.activate(window, id: id, app: app) }
    }

    /// Presses the window's close button, so the app can still ask about unsaved changes.
    func close(_ id: CGWindowID) {
        guard let window = elements.withLock({ $0[id] }) else { return }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            window.related(kAXCloseButtonAttribute)?.perform(kAXPressAction)
            planRefresh()
            planLateRefresh()
        }
    }

    /// Asks which window has the keyboard. Answers with nil when it is none of the known ones.
    func readFocus(_ answer: @escaping @MainActor (CGWindowID?) -> Void) {
        queue.async { [self] in
            // A palette or a sheet can have the keyboard. The main window behind it is the one that counts then.
            let candidates = [kAXFocusedWindowAttribute, kAXMainWindowAttribute].lazy.compactMap { self.element.related($0)?.windowID }
            let id = candidates.first { self.windows[$0] != nil }
            DispatchQueue.main.async { answer(id) }
        }
    }

    // MARK: - Reading the windows

    /// Reads the app's windows again soon. Many changes at once cause one reading.
    func planRefresh() {
        queue.async { [self] in
            guard !refreshIsPlanned else { return }
            refreshIsPlanned = true
            queue.asyncAfter(deadline: .now() + 0.03) { [self] in
                refreshIsPlanned = false
                refresh()
            }
        }
    }

    /// Some windows get their kind only after they have opened.
    private func planLateRefresh() {
        queue.async { [self] in
            guard !lateRefreshIsPlanned else { return }
            lateRefreshIsPlanned = true
            queue.asyncAfter(deadline: .now() + 0.5) { [self] in
                lateRefreshIsPlanned = false
                refresh()
            }
        }
    }

    private func refresh() {
        guard let listed: [AXUIElement] = element[kAXWindowsAttribute] else { return retry() }
        failures = 0
        let visibleSpaces = PrivateAPI.visibleSpaces()
        var found: [CGWindowID: (WindowElement, AppWindow)] = [:]
        for window in listed.map(WindowElement.init) {
            guard let id = window.windowID, let description = describe(window, id, visibleSpaces) else { continue }
            found[id] = (window, description)
        }
        // Accessibility lists only the windows of the current Space. A known window that is missing is on another Space,
        // or it was closed or became a hidden tab. The last two are on no Space at all.
        for (id, window) in elements.withLock({ $0 }) where found[id] == nil {
            guard isElsewhere(id, visibleSpaces), let description = describe(window, id, visibleSpaces) else { continue }
            found[id] = (window, description)
        }
        if isFirstReport {
            for (id, window) in searchOtherSpaces(besides: Set(found.keys), visibleSpaces) {
                found[id] = describe(window, id, visibleSpaces).map { (window, $0) }
            }
        }

        let known = Set(windows.keys)
        windows = found.mapValues(\.1)
        elements.withLock { $0 = found.mapValues(\.0) }
        for (id, window) in found where !known.contains(id) { observe(window.0) }
        send(.windows(Array(windows.values), first: isFirstReport))
        isFirstReport = false
    }

    /// Apps that are starting or busy do not answer. Tries again a few times, then waits for the next notification.
    private func retry() {
        guard failures < 6, !app.isTerminated else { return }
        failures += 1
        queue.asyncAfter(deadline: .now() + 0.1 * pow(2, Double(failures))) { [self] in
            observe()
            refresh()
        }
    }

    /// - Returns: nil for anything that is not a normal window: palettes, tooltips, the desktop, windows that just closed.
    private func describe(_ window: WindowElement, _ id: CGWindowID, _ visibleSpaces: Set<Int>) -> AppWindow? {
        guard let attributes = window.windowAttributes else {
            // Closed windows are gone for good, but one that only did not answer in time is still there.
            return window.exists ? windows[id] : nil
        }
        // A window turns into a "dialog" while it is minimized.
        guard [kAXStandardWindowSubrole, kAXDialogSubrole].contains(attributes.subrole) else { return nil }
        return AppWindow(
            id: id, app: pid, title: attributes.title, isMinimized: attributes.isMinimized,
            isOnOtherSpace: !attributes.isMinimized && isElsewhere(id, visibleSpaces)
        )
    }

    private func isElsewhere(_ id: CGWindowID, _ visibleSpaces: Set<Int>) -> Bool {
        let spaces = PrivateAPI.spaces(of: id)
        return !spaces.isEmpty && spaces.isDisjoint(with: visibleSpaces)
    }

    /// Finds windows that were on other Spaces before this app started, by trying element numbers one by one.
    private func searchOtherSpaces(besides known: Set<CGWindowID>, _ visibleSpaces: Set<Int>) -> [CGWindowID: WindowElement] {
        let list = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var missing = Set(list.compactMap { window -> CGWindowID? in
            guard window[kCGWindowOwnerPID as String] as? pid_t == pid, window[kCGWindowLayer as String] as? Int == 0,
                  let id = window[kCGWindowNumber as String] as? CGWindowID, !known.contains(id),
                  isElsewhere(id, visibleSpaces) else { return nil }
            return id
        })
        var found: [CGWindowID: WindowElement] = [:]
        let end = Date(timeIntervalSinceNow: 1)
        for number in 0..<UInt64(2000) where !missing.isEmpty && Date() < end {
            guard let window = PrivateAPI.element(pid: pid, number: number).map(WindowElement.init),
                  let id = window.windowID, missing.contains(id), window[kAXRoleAttribute] == kAXWindowRole else { continue }
            found[id] = window
            missing.remove(id)
        }
        return found
    }

    // MARK: - Notifications

    /// Safe to call again: macOS refuses what is already registered.
    private func observe() {
        if observer == nil {
            let callback: AXObserverCallback = { _, element, notification, context in
                guard let context else { return }
                Unmanaged<AppWatcher>.fromOpaque(context).takeUnretainedValue()
                    .received(notification as String, from: WindowElement(element))
            }
            guard AXObserverCreate(pid, callback, &observer) == .success, let observer else { return }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        for name in [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification] {
            add(name, element)
        }
    }

    private func observe(_ window: WindowElement) {
        for name in [
            kAXTitleChangedNotification, kAXUIElementDestroyedNotification,
            kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
        ] {
            add(name, window)
        }
    }

    private func add(_ name: String, _ target: WindowElement) {
        guard let observer else { return }
        AXObserverAddNotification(observer, target.element, name as CFString, Unmanaged.passUnretained(self).toOpaque())
    }

    /// Runs on the main thread, so it asks nothing.
    private func received(_ notification: String, from source: WindowElement) {
        switch notification {
        case kAXTitleChangedNotification:
            queue.async { [self] in titleChanged(source) }
        case kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification:
            send(.focusChanged)
            planRefresh() // Switching a native tab swaps one window for another.
        case kAXWindowCreatedNotification:
            planRefresh()
            planLateRefresh()
        default:
            planRefresh()
        }
    }

    /// Some titles change many times a second, for example a spinner in a terminal. Reads them at most twice a second.
    private func titleChanged(_ window: WindowElement) {
        guard let id = elements.withLock({ $0.first { $0.value == window }?.key }) else { return }
        guard changedTitles.insert(id).inserted, changedTitles.count == 1 else { return }
        queue.asyncAfter(deadline: .now() + 0.5) { [self] in
            for id in changedTitles {
                guard let title = elements.withLock({ $0[id] })?.title, windows[id]?.title != title else { continue }
                windows[id]?.title = title
                send(.title(title, of: id))
            }
            changedTitles = []
        }
    }

    private func send(_ content: Report) {
        DispatchQueue.main.async { [self] in report(self, content) }
    }
}
