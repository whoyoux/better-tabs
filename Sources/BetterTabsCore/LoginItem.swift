import Foundation
import Observation
import ServiceManagement

/// The part of `SMAppService` that is used here, so that tests do not add anything to the Mac they run on.
public protocol LoginService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginService {}

/// Opens the app after logging in. macOS keeps the choice, because it can also be changed in System Settings.
@MainActor @Observable public final class LoginItem {
    public enum State: Sendable {
        /// The app runs from outside the Applications folder, for example a development build or a copy in Downloads.
        case notInstalled
        case off, on
        /// Turned off in System Settings, and only there it can be allowed again.
        case notAllowed
    }

    /// As of the last `refresh()`.
    public private(set) var state = State.notInstalled
    /// Why macOS refused the last change.
    public private(set) var problem: String?

    @ObservationIgnored private let service: any LoginService
    @ObservationIgnored private let isInstalled: Bool
    @ObservationIgnored private let defaults: UserDefaults
    private static let setUpKey = "loginItemSetUp"

    public init(
        service: any LoginService = SMAppService.mainApp, isInstalled: Bool = LoginItem.isInstalled(Bundle.main.bundleURL),
        defaults: UserDefaults = .standard
    ) {
        self.service = service
        self.isInstalled = isInstalled
        self.defaults = defaults
    }

    /// Turns the login item on at the first launch of an installed app. Later the choice belongs to the user.
    public func setUpOnce() {
        guard isInstalled, !defaults.bool(forKey: Self.setUpKey) else { return }
        defaults.set(true, forKey: Self.setUpKey)
        refresh()
        if state == .off { setOn(true) }
    }

    public func setOn(_ on: Bool) {
        guard isInstalled else { return }
        problem = nil
        do {
            if on { try service.register() } else { try service.unregister() }
            refresh()
        } catch {
            refresh()
            // When it is not allowed in System Settings, the state already says what to do.
            if state != .notAllowed, (state == .on) != on { problem = error.localizedDescription }
        }
    }

    /// Reads the state again, because it can change in System Settings at any time.
    public func refresh() {
        let new: State = if isInstalled {
            switch service.status {
            case .enabled: .on
            case .requiresApproval: .notAllowed
            // An app that was never registered is "not found".
            case .notRegistered, .notFound: .off
            @unknown default: .off
            }
        } else {
            .notInstalled
        }
        if new != state { state = new }
    }

    /// True for an app in `/Applications` or `~/Applications`, or in a folder inside them.
    public nonisolated static func isInstalled(
        _ app: URL, applications: [URL] = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
    ) -> Bool {
        let path = app.resolvingSymlinksInPath().pathComponents
        return app.pathExtension == "app"
            && applications.contains { path.dropLast().starts(with: $0.resolvingSymlinksInPath().pathComponents) }
    }
}
