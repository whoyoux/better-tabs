import AppKit

/// What the tiles show about an app. Read ahead of time, because it comes from the disk.
nonisolated struct AppDescription: @unchecked Sendable { // CGImage never changes
    /// Everything the app may call itself in its window titles. The first one is for the user.
    let names: [String]
    let icon: CGImage?

    init(_ app: NSRunningApplication) {
        let bundle = app.bundleURL.flatMap(Bundle.init)
        let candidates = [
            app.localizedName,
            bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
            bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String,
            app.bundleURL?.deletingPathExtension().lastPathComponent,
        ]
        names = candidates.compactMap(\.self).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        icon = app.icon.flatMap(AppIcon.draw)
    }
}
