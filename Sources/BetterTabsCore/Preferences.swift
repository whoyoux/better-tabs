import Foundation
import Observation

/// Everything the user can change in Settings. Values are saved at once and survive a restart.
@MainActor @Observable public final class Preferences {
    /// Changing these names loses what users have saved. They also work for one launch, for example:
    /// `-shortcut option -tileSize large`
    private enum Key: String {
        case shortcut, tileSize, showsThumbnails, showsMinimized, showsOtherSpaces, showsHiddenApps
    }

    public enum Shortcut: String, CaseIterable, Sendable {
        case command, option

        public var holdKey: ShortcutState.Modifiers { self == .command ? .command : .option }
    }

    public var shortcut: Shortcut {
        didSet { if shortcut != oldValue { save(shortcut.rawValue, as: .shortcut) } }
    }
    public var tileSize: PanelLayout.TileSize {
        didSet { if tileSize != oldValue { save(tileSize.rawValue, as: .tileSize) } }
    }
    /// Whether tiles show pictures of the windows. Needs one more permission, so it is off by default.
    public var showsThumbnails: Bool {
        didSet { if showsThumbnails != oldValue { save(showsThumbnails, as: .showsThumbnails) } }
    }
    /// Which windows the switcher shows.
    public var filter: WindowFilter {
        didSet {
            guard filter != oldValue else { return }
            save(filter.minimized, as: .showsMinimized)
            save(filter.otherSpaces, as: .showsOtherSpaces)
            save(filter.hiddenApps, as: .showsHiddenApps)
        }
    }

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func bool(_ key: Key) -> Bool { defaults.object(forKey: key.rawValue) == nil || defaults.bool(forKey: key.rawValue) }
        // Anything missing or unknown, for example from a later version, becomes the default.
        shortcut = defaults.string(forKey: Key.shortcut.rawValue).flatMap(Shortcut.init) ?? .command
        tileSize = defaults.string(forKey: Key.tileSize.rawValue).flatMap(PanelLayout.TileSize.init) ?? .medium
        showsThumbnails = defaults.bool(forKey: Key.showsThumbnails.rawValue)
        filter = WindowFilter(minimized: bool(.showsMinimized), otherSpaces: bool(.showsOtherSpaces), hiddenApps: bool(.showsHiddenApps))
    }

    private func save(_ value: Any, as key: Key) { defaults.set(value, forKey: key.rawValue) }
}
