import AppKit
import BetterTabsCore

/// The window with the tiles. Created once and used again, so that it opens at once.
///
/// It never gets the keyboard, so the active app does not notice that the switcher is open.
final class SwitcherPanel: NSPanel {
    let content = SwitcherView()
    private static let cornerRadius: CGFloat = 26

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        contentView = background()
        setAccessibilityLabel("Window switcher")
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// The first opening takes about 30 ms, the next ones 2 ms. So the first one happens unseen.
    func prepare() {
        alphaValue = 0
        show(Array(repeating: Tile(title: " ", appName: ""), count: 12), selected: 0, tileSize: .medium, thumbnails: false)
        CATransaction.flush()
        orderOut(nil)
        alphaValue = 1
    }

    /// Opens on the display with the active window, or changes what an open panel shows.
    func show(_ tiles: [Tile], selected: Int, tileSize: PanelLayout.TileSize, thumbnails: Bool) {
        guard let screen = isVisible ? screen : NSScreen.main ?? NSScreen.screens.first else { return }
        let area = screen.visibleFrame
        let layout = PanelLayout(
            count: tiles.count, in: CGSize(width: area.width * 0.9, height: area.height * 0.85), tileSize: tileSize, thumbnails: thumbnails
        )
        let origin = CGPoint(x: (area.midX - layout.size.width / 2).rounded(), y: (area.midY - layout.size.height / 2).rounded())
        setFrame(CGRect(origin: origin, size: layout.size), display: false)
        content.show(tiles, layout: layout, selected: selected)
        guard !isVisible else { return }
        content.restingPointer = NSEvent.mouseLocation
        orderFrontRegardless()
    }

    /// Both kinds turn solid by themselves when Reduce Transparency is on.
    private func background() -> NSView {
        content.autoresizingMask = [.width, .height]
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = Self.cornerRadius
            glass.contentView = content
            return glass
        }
        let blur = NSVisualEffectView()
        blur.material = .hudWindow
        blur.state = .active // The app itself never is.
        blur.maskImage = Self.roundedMask
        blur.addSubview(content)
        return blur
    }

    /// The blur is drawn by the system behind the window, so a layer with round corners would not cut it.
    private static var roundedMask: NSImage {
        let side = cornerRadius * 2 + 1
        let mask = NSImage(size: CGSize(width: side, height: side), flipped: false) { bounds in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
        mask.resizingMode = .stretch
        return mask
    }
}
