import AppKit
import ApplicationServices
import Observation

/// The one permission the app cannot work without. Reports when it is given or taken away.
@Observable final class AccessibilityPermission: NSObject {
    private(set) var isGranted: Bool
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private var hasAsked = false

    /// - Parameter sample: a made-up state for the snapshots.
    init(sample: Bool? = nil) {
        isGranted = sample ?? AXIsProcessTrusted()
        super.init()
        // Not documented, but sent on every change in System Settings, for any app.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(listChanged), name: Notification.Name("com.apple.accessibility.api"), object: nil,
            suspensionBehavior: .deliverImmediately
        )
    }

    /// The first time, macOS shows its own question and puts the app on the list in System Settings, switched off.
    /// Without that the user would have to find the app with the + button. After that, this opens the list.
    func request() {
        if hasAsked {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        } else {
            hasAsked = true
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
    }

    func check() {
        let granted = AXIsProcessTrusted()
        guard granted != isGranted else { return }
        isGranted = granted
        onChange()
    }

    @objc private func listChanged() {
        check()
        // The answer can still be the old one while the notification arrives.
        for delay in [0.2, 1] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.check() }
        }
    }
}
