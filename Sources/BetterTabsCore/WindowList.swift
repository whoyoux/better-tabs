/// An open window of some app.
public struct AppWindow: Identifiable, Equatable, Sendable {
    public let id: UInt32
    /// The process that owns the window.
    public let app: Int32
    public var title: String
    public var isMinimized: Bool
    public var isOnOtherSpace: Bool

    public init(id: UInt32, app: Int32, title: String = "", isMinimized: Bool = false, isOnOtherSpace: Bool = false) {
        self.id = id
        self.app = app
        self.title = title
        self.isMinimized = isMinimized
        self.isOnOtherSpace = isOnOtherSpace
    }
}

/// Which windows the switcher offers, besides the ones on the current desktop.
public struct WindowFilter: Equatable, Sendable {
    public var minimized: Bool
    public var otherSpaces: Bool
    public var hiddenApps: Bool

    public init(minimized: Bool = true, otherSpaces: Bool = true, hiddenApps: Bool = true) {
        self.minimized = minimized
        self.otherSpaces = otherSpaces
        self.hiddenApps = hiddenApps
    }
}

/// Every open window, the most recently used first.
public struct WindowList: Sendable {
    public private(set) var windows: [AppWindow] = []
    /// The window that has the keyboard, or nil when it is none of these.
    public private(set) var focused: UInt32?
    public private(set) var hiddenApps: Set<Int32> = []

    /// Higher is more recent.
    private var ranks: [UInt32: Int] = [:]
    private var highest = 0
    private var lowest = 0

    /// - Parameter stackingOrder: the windows on screen, front to back. Stands in for the order in which they were used
    ///   before the app started.
    public init(stackingOrder: [UInt32] = []) {
        for id in stackingOrder where ranks[id] == nil { ranks[id] = nextLowest() }
    }

    /// Replaces everything known about the windows of one app.
    /// - Parameter justOpened: whether unknown windows are new. False at the start, when they were there all along.
    public mutating func update(_ current: [AppWindow], of app: Int32, justOpened: Bool = true) {
        let known = Dictionary(uniqueKeysWithValues: windows.filter { $0.app == app }.map { ($0.id, $0) })
        for window in current {
            let wasMinimized = known[window.id]?.isMinimized ?? false
            if window.isMinimized, !wasMinimized, known[window.id] != nil || justOpened {
                // Like on Windows: minimizing a window says that it is not needed now.
                ranks[window.id] = nextLowest()
            } else if ranks[window.id] == nil {
                // Right behind the window in use. If the new one gets the keyboard, it moves to the front by itself.
                ranks[window.id] = justOpened ? highest - 1 : nextLowest()
            }
        }
        let gone = Set(known.keys).subtracting(current.map(\.id))
        for id in gone { ranks[id] = nil }
        if let focused, gone.contains(focused) { self.focused = nil }
        windows.removeAll { $0.app == app }
        windows += current
        sort()
    }

    public mutating func remove(app: Int32) {
        update([], of: app)
        hiddenApps.remove(app)
    }

    public mutating func setHidden(_ hidden: Bool, app: Int32) {
        if hidden { hiddenApps.insert(app) } else { hiddenApps.remove(app) }
    }

    public mutating func setTitle(_ title: String, of id: UInt32) {
        guard let index = windows.firstIndex(where: { $0.id == id }) else { return }
        windows[index].title = title
    }

    /// The user is in this window now, or in something that is not in the list.
    public mutating func focus(_ id: UInt32?) {
        guard let id, windows.contains(where: { $0.id == id }) else {
            focused = nil
            return
        }
        guard focused != id || windows.first?.id != id else { return }
        focused = id
        highest += 2 // leaves a rank for windows that open behind this one
        ranks[id] = highest
        sort()
    }

    /// What the switcher shows, in order.
    public func choices(_ filter: WindowFilter = WindowFilter()) -> [AppWindow] {
        windows.filter { window in
            (filter.minimized || !window.isMinimized)
                && (filter.otherSpaces || !window.isOnOtherSpace)
                && (filter.hiddenApps || !hiddenApps.contains(window.app))
        }
    }

    private mutating func nextLowest() -> Int {
        lowest -= 1
        return lowest
    }

    private mutating func sort() {
        // Windows that opened together share a rank. The one with the higher number is newer.
        windows.sort { (ranks[$0.id] ?? 0, $0.id) > (ranks[$1.id] ?? 0, $1.id) }
    }
}
