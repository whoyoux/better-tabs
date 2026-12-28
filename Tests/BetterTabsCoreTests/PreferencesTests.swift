import Foundation
import Testing
@testable import BetterTabsCore

@MainActor @Suite final class PreferencesTests {
    private let suite = "BetterTabsTests-\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suite))
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    @Test func defaultValues() {
        let preferences = Preferences(defaults: defaults)
        #expect(preferences.shortcut.holdKey == .command)
        #expect(preferences.tileSize == .medium)
        #expect(!preferences.showsThumbnails)
        #expect(preferences.filter == WindowFilter(minimized: true, otherSpaces: true, hiddenApps: true))
    }

    @Test func changesSurviveARestart() {
        let preferences = Preferences(defaults: defaults)
        preferences.shortcut = .option
        preferences.tileSize = .large
        preferences.showsThumbnails = true
        preferences.filter.otherSpaces = false

        let next = Preferences(defaults: defaults)
        #expect(next.shortcut.holdKey == .option)
        #expect(next.tileSize == .large)
        #expect(next.showsThumbnails)
        #expect(next.filter == WindowFilter(minimized: true, otherSpaces: false, hiddenApps: true))
    }

    /// The saved names are a promise: another name would lose the user's choice.
    @Test func readsSavedNames() {
        defaults.set("option", forKey: "shortcut")
        defaults.set("small", forKey: "tileSize")
        defaults.set(false, forKey: "showsMinimized")
        defaults.set(false, forKey: "showsHiddenApps")
        let preferences = Preferences(defaults: defaults)
        #expect(preferences.shortcut == .option)
        #expect(preferences.tileSize == .small)
        #expect(preferences.filter == WindowFilter(minimized: false, otherSpaces: true, hiddenApps: false))
    }

    @Test func unknownValuesBecomeDefaults() {
        defaults.set("control", forKey: "shortcut")
        defaults.set("enormous", forKey: "tileSize")
        let preferences = Preferences(defaults: defaults)
        #expect(preferences.shortcut == .command)
        #expect(preferences.tileSize == .medium)
    }
}
