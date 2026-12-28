/// The windows in an open switcher and the one that is selected. Never changes order while it is open.
public struct Selection: Equatable, Sendable {
    public private(set) var windows: [AppWindow]
    public private(set) var index: Int

    public var selected: AppWindow { windows[index] }

    /// Starts at the previous window, because the first one is where the user already is.
    /// - Returns: nil when there is nothing to choose from.
    public init?(_ windows: [AppWindow], focused: UInt32?, backwards: Bool = false) {
        guard !windows.isEmpty else { return nil }
        self.windows = windows
        index = windows.first?.id == focused && windows.count > 1 ? 1 : 0
        if backwards { index = windows.count - 1 }
    }

    /// Goes around at both ends.
    public mutating func move(by steps: Int) {
        index = ((index + steps) % windows.count + windows.count) % windows.count
    }
}
