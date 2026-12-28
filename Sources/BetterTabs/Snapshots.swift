#if DEBUG
import AppKit
import BetterTabsCore
import ServiceManagement
import SwiftUI

/// Draws the interface into PNG files, to look at it without recording the screen:
/// `swift run BetterTabs -snapshot build/snapshots`
enum Snapshots {
    static func write(to folder: String) throws {
        let folder = URL(filePath: folder, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            try png(of: PermissionView(openSettings: {}), appearance: appearance)
                .write(to: folder.appending(path: "permission-\(name).png"))
            for (state, isGranted, isInstalled) in [("usual", true, true), ("development", false, false)] {
                let loginItem = LoginItem(service: SampleLoginService(), isInstalled: isInstalled)
                loginItem.refresh()
                let preferences = Preferences(defaults: UserDefaults(suiteName: "snapshots")!)
                defer { UserDefaults.standard.removePersistentDomain(forName: "snapshots") }
                preferences.showsThumbnails = !isGranted
                let view = SettingsView(
                    preferences: preferences, loginItem: loginItem,
                    permission: AccessibilityPermission(sample: isGranted), capturePermission: CapturePermission()
                )
                try png(of: view, appearance: appearance).write(to: folder.appending(path: "settings-\(state)-\(name).png"))
            }
            for count in [1, 2, 7, 15, 40] {
                let view = SwitcherView()
                let layout = PanelLayout(count: count, in: CGSize(width: 1512, height: 800))
                view.frame.size = layout.size
                view.show((0..<count).map { sampleTiles[$0 % sampleTiles.count] }, layout: layout, selected: min(1, count - 1))
                try png(of: view, appearance: appearance).write(to: folder.appending(path: "panel-\(count)-\(name).png"))
            }
            let view = SwitcherView()
            let layout = PanelLayout(count: 7, in: CGSize(width: 1512, height: 800), thumbnails: true)
            view.frame.size = layout.size
            view.show(tilesWithThumbnails, layout: layout, selected: 1)
            try png(of: view, appearance: appearance).write(to: folder.appending(path: "thumbnails-7-\(name).png"))
        }
    }

    /// Shows the real panel with sample tiles for a few seconds, because glass cannot be drawn into a file:
    /// `swift run BetterTabs -panel 7`. Prints the number of its window, for `screencapture -l`.
    static func showPanel(count: Int) {
        let panel = SwitcherPanel()
        panel.prepare()
        let tiles = (0..<count).map { sampleTiles[$0 % sampleTiles.count] }
        for _ in 1...3 {
            panel.orderOut(nil)
            let start = ContinuousClock.now
            panel.show(tiles, selected: min(1, count - 1), tileSize: .medium, thumbnails: false)
            CATransaction.flush()
            print("opened in", start.duration(to: .now))
        }
        print("window", panel.windowNumber)
        fflush(stdout)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 5))
        exit(0)
    }

    /// Shows the real panel over a plain picture, for `scripts/make-screenshots.sh`. Everything on it is made up, and it
    /// covers whatever is behind it. Prints the area to record.
    static func showForScreenshot(appearance: String) {
        NSApp.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
        let panel = SwitcherPanel()
        panel.prepare()
        panel.show(sampleTiles, selected: 1, tileSize: .medium, thumbnails: false)
        let area = panel.frame.insetBy(dx: -56, dy: -56)
        let backdrop = NSWindow(contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
        backdrop.level = NSWindow.Level(NSWindow.Level.popUpMenu.rawValue - 1)
        let picture = NSImage(size: area.size, flipped: false) { bounds in
            let colors: [NSColor] = appearance == "dark"
                ? [NSColor(red: 0.07, green: 0.05, blue: 0.17, alpha: 1), NSColor(red: 0.30, green: 0.20, blue: 0.62, alpha: 1)]
                : [NSColor(red: 0.80, green: 0.76, blue: 1.00, alpha: 1), NSColor(red: 0.97, green: 0.90, blue: 0.96, alpha: 1)]
            NSGradient(colors: colors)?.draw(in: bounds, angle: 35)
            return true
        }
        backdrop.contentView = NSImageView(image: picture)
        backdrop.orderFrontRegardless()
        let top = (NSScreen.screens.first?.frame.maxY ?? 0) - area.maxY
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
        print("\(Int(area.minX)),\(Int(top)),\(Int(area.width)),\(Int(area.height))")
        fflush(stdout)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.5))
        exit(0)
    }

    private static let sampleTiles: [Tile] = {
        func icon(_ path: String) -> CGImage? { AppIcon.draw(NSWorkspace.shared.icon(forFile: path)) }
        let apps = "/System/Applications/"
        return [
            Tile(icon: icon(apps + "Notes.app"), title: "Shopping list", appName: "Notes"),
            Tile(icon: icon(apps + "TextEdit.app"), title: "WindowTracker.swift — better-tabs", appName: "TextEdit"),
            Tile(icon: icon(apps + "TextEdit.app"), title: "README.md — a-project-with-a-rather-long-name — main", appName: "TextEdit"),
            Tile(icon: icon(apps + "Mail.app"), title: "Inbox", appName: "Mail", state: .minimized),
            Tile(icon: icon(apps + "Music.app"), title: "Music", appName: "Music", state: .hidden),
            Tile(icon: icon(apps + "Maps.app"), title: "Kraków", appName: "Maps"),
            Tile(icon: icon(apps + "Calendar.app"), title: "December 2026", appName: "Calendar"),
        ]
    }()

    /// Wide, narrow and missing pictures.
    private static let tilesWithThumbnails: [Tile] = {
        let sizes = [CGSize(width: 400, height: 250), CGSize(width: 400, height: 210), CGSize(width: 170, height: 250), nil,
                     CGSize(width: 330, height: 250), CGSize(width: 400, height: 250), nil]
        return zip(sampleTiles, sizes).map { tile, size in
            var tile = tile
            if let size { tile.thumbnail = samplePicture(size) }
            return tile
        }
    }()

    private static func samplePicture(_ size: CGSize) -> CGImage? {
        let image = NSImage(size: size, flipped: true) { bounds in
            NSColor(white: 0.97, alpha: 1).setFill()
            bounds.fill()
            NSColor(white: 0.85, alpha: 1).setFill()
            CGRect(x: 0, y: 0, width: bounds.width, height: 24).fill()
            for line in 0..<Int(bounds.height / 22) - 1 {
                CGRect(x: 16, y: 38 + CGFloat(line) * 22, width: (bounds.width - 32) * (line % 3 == 2 ? 0.55 : 1), height: 8).fill()
            }
            return true
        }
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    private static func png(of view: some View, appearance: NSAppearance.Name) throws -> Data {
        try png(of: NSHostingView(rootView: view), appearance: appearance)
    }

    private static func png(of hosting: NSView, appearance: NSAppearance.Name) throws -> Data {
        let size = hosting.fittingSize == .zero ? hosting.frame.size : hosting.fittingSize
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        // The panel's glass shows what is behind it, so a plain background stands in for it.
        let background = NSBox(frame: CGRect(origin: .zero, size: size))
        background.boxType = .custom
        background.borderWidth = 0
        background.fillColor = .windowBackgroundColor
        window.contentView = background
        hosting.frame = background.bounds
        background.addSubview(hosting)
        return try png(of: background)
    }

    private static func png(of hosting: NSView) throws -> Data {
        hosting.layoutSubtreeIfNeeded()

        let scale = 2
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(hosting.bounds.width) * scale, pixelsHigh: Int(hosting.bounds.height) * scale,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ) else { throw CocoaError(.fileWriteUnknown) }
        bitmap.size = hosting.bounds.size
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}

/// Stands in for macOS, so nothing is added to the login items of this Mac.
private struct SampleLoginService: LoginService {
    let status = SMAppService.Status.enabled
    func register() {}
    func unregister() {}
}
#endif
