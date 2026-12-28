import Foundation
import ServiceManagement
import Testing
@testable import BetterTabsCore

@MainActor @Suite final class LoginItemTests {
    /// Stands in for macOS, so nothing is added to the login items of this Mac.
    private final class FakeService: LoginService {
        struct Refused: LocalizedError { var errorDescription: String? { "Refused" } }

        var status: SMAppService.Status
        var refuses = false
        var calls: [String] = []

        init(_ status: SMAppService.Status) { self.status = status }

        func register() throws {
            calls.append("register")
            if refuses || status == .requiresApproval { throw Refused() }
            status = .enabled
        }

        func unregister() throws {
            calls.append("unregister")
            if refuses { throw Refused() }
            status = .notRegistered
        }
    }

    private let suite = "BetterTabsTests-\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suite))
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    private func item(_ service: FakeService, isInstalled: Bool = true) -> LoginItem {
        LoginItem(service: service, isInstalled: isInstalled, defaults: defaults)
    }

    @Test func firstLaunchTurnsItOn() {
        let service = FakeService(.notFound)
        let item = item(service)
        item.setUpOnce()
        #expect(item.state == .on)
        #expect(service.calls == ["register"])
    }

    @Test func laterLaunchesLeaveTheChoiceToTheUser() {
        let service = FakeService(.notRegistered)
        let first = item(service)
        first.setUpOnce()
        first.setOn(false)
        #expect(first.state == .off)

        let second = item(service)
        second.setUpOnce()
        second.refresh()
        #expect(second.state == .off)
        #expect(service.calls == ["register", "unregister"])
    }

    @Test func firstLaunchRespectsSystemSettings() {
        let service = FakeService(.requiresApproval)
        let item = item(service)
        item.setUpOnce()
        #expect(item.state == .notAllowed)
        #expect(service.calls.isEmpty)
    }

    @Test func developmentBuildIsNeverRegistered() {
        let service = FakeService(.notFound)
        let build = item(service, isInstalled: false)
        build.setUpOnce()
        build.setOn(true)
        build.refresh()
        #expect(build.state == .notInstalled)
        #expect(service.calls.isEmpty)

        // The first launch after moving the app to Applications still counts as the first one.
        let installed = item(service)
        installed.setUpOnce()
        #expect(installed.state == .on)
    }

    @Test func changesInSystemSettingsAreNoticed() {
        let service = FakeService(.enabled)
        let item = item(service)
        item.refresh()
        #expect(item.state == .on)
        service.status = .requiresApproval
        item.refresh()
        #expect(item.state == .notAllowed)
        // Turning it on in the app is not enough then, and the state says why.
        item.setOn(true)
        #expect(item.state == .notAllowed)
        #expect(item.problem == nil)
    }

    @Test func refusalIsReported() {
        let service = FakeService(.notRegistered)
        let item = item(service)
        service.refuses = true
        item.setOn(true)
        #expect(item.state == .off)
        #expect(item.problem == "Refused")
        service.refuses = false
        item.setOn(true)
        #expect(item.state == .on)
        #expect(item.problem == nil)
    }

    @Test(arguments: [
        ("/Applications/Better Tabs.app", true),
        ("/Applications/Utilities/Better Tabs.app", true),
        ("/Users/someone/Applications/Better Tabs.app", true),
        ("/Users/someone/Downloads/Better Tabs.app", false),
        ("/private/var/folders/x/AppTranslocation/1/d/Better Tabs.app", false),
        ("/Users/someone/better-tabs/.build/debug", false),
        ("/Applications", false),
        ("/Applications Old/Better Tabs.app", false),
    ])
    func installedOnlyInApplications(path: String, expected: Bool) {
        let applications = ["/Applications", "/Users/someone/Applications"].map { URL(filePath: $0, directoryHint: .isDirectory) }
        #expect(LoginItem.isInstalled(URL(filePath: path, directoryHint: .isDirectory), applications: applications) == expected)
    }
}
