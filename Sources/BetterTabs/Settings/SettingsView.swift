import AppKit
import BetterTabsCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var preferences: Preferences
    let loginItem: LoginItem
    let permission: AccessibilityPermission
    let capturePermission: CapturePermission

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding { loginItem.state == .on } set: { loginItem.setOn($0) }) {
                    Text("Launch at login")
                    // Right under the name, because a switch that cannot be used looks broken without a reason next to it.
                    if let loginHint { Text(loginHint) }
                }
                .disabled(loginItem.state == .notInstalled || loginItem.state == .notAllowed)
                if loginItem.state == .notAllowed {
                    Button("Open Login Items in System Settings…") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            Section {
                Picker("Shortcut", selection: $preferences.shortcut) {
                    Text("⌘ Tab").tag(Preferences.Shortcut.command)
                    Text("⌥ Tab").tag(Preferences.Shortcut.option)
                }
                Picker("Size", selection: $preferences.tileSize) {
                    ForEach(PanelLayout.TileSize.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
            } footer: {
                if preferences.shortcut == .option { FooterText("⌘ Tab opens the app switcher of macOS.") }
            }
            Section {
                Toggle("Show window contents", isOn: $preferences.showsThumbnails)
                    .onChange(of: preferences.showsThumbnails) { _, isOn in if isOn { capturePermission.request() } }
                if preferences.showsThumbnails, !capturePermission.isGranted {
                    Button("Open System Settings…") { NSWorkspace.shared.open(Self.capturePermission) }
                }
            } footer: {
                FooterText(
                    preferences.showsThumbnails && !capturePermission.isGranted
                        ? "macOS does not allow this yet. Turn on Better Tabs in System Settings, then open it again."
                        : "Needs one more permission. Pictures are taken only while the switcher is open, and never leave your Mac."
                )
            }
            Section("Also show") {
                Toggle("Minimized windows", isOn: $preferences.filter.minimized)
                Toggle("Windows in other Spaces and in full screen", isOn: $preferences.filter.otherSpaces)
                Toggle("Windows of hidden apps", isOn: $preferences.filter.hiddenApps)
            }
            Section {
                LabeledContent("Permission to switch windows") {
                    if permission.isGranted {
                        Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Open System Settings…", action: permission.request)
                    }
                }
                LabeledContent("Version", value: Self.version).textSelection(.enabled)
                Link("Source code and new versions on GitHub", destination: Self.repository)
            } footer: {
                FooterText("Better Tabs never connects to the internet, so it does not look for updates by itself.")
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        // The user may come back from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
            capturePermission.refresh()
        }
    }

    private var loginHint: String? {
        switch loginItem.state {
        case .notInstalled: "Move Better Tabs to the Applications folder to launch it at login."
        case .notAllowed: "Turned off in System Settings. Allow Better Tabs there to launch it at login."
        case .off, .on: loginItem.problem.map { "macOS refused the change: \($0)" }
        }
    }

    private static let capturePermission = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
    private static let repository = URL(string: "https://github.com/whoyoux/better-tabs")!

    private static var version: String {
        let info = Bundle.main.infoDictionary
        guard let version = info?["CFBundleShortVersionString"] as? String else { return "Development build" }
        return "\(version) (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }
}

private struct FooterText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}
