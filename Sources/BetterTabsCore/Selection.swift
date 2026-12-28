/// The windows in an open switcher and the one that is selected.
///
/// While it is open, the order never changes and new windows are not added, so nothing moves under the user's fingers.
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

    /// - Parameter wraps: whether to go around at both ends or to stop there.
    public mutating func move(by steps: Int, wraps: Bool = true) {
        index += steps
        index = wraps ? (index % windows.count + windows.count) % windows.count : min(max(index, 0), windows.count - 1)
    }

    public mutating func select(_ index: Int) {
        if windows.indices.contains(index) { self.index = index }
    }

    /// Takes over new titles and drops windows that are gone. When the selected one is gone, the next one takes its place.
    /// - Returns: nil when no window is left.
    public func updated(from current: [AppWindow]) -> Selection? {
        let current = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
        var result = self
        result.windows = windows.compactMap { current[$0.id] }
        guard !result.windows.isEmpty else { return nil }
        let before = windows[..<index].count { current[$0.id] != nil }
        result.index = min(before, result.windows.count - 1)
        return result
    }
}
