import AppKit
import BetterTabsCore

/// What one tile shows.
struct Tile {
    var icon: CGImage?
    /// A picture of the window. Only with thumbnails turned on, and it can come later.
    var thumbnail: CGImage?
    var title: String
    var appName: String
    var state: State = .normal

    /// What the title does not say. A window without a title is shown with the app's name already.
    var details: String { [title == appName ? nil : appName, state.word].compactMap(\.self).joined(separator: ", ") }
    /// For VoiceOver.
    var spoken: String { details.isEmpty ? title : title + ", " + details }

    enum State {
        case normal, minimized, hidden

        var symbol: String? {
            switch self {
            case .normal: nil
            case .minimized: "minus.circle.fill"
            case .hidden: "eye.slash.circle.fill"
            }
        }

        var word: String? {
            switch self {
            case .normal: nil
            case .minimized: "minimized"
            case .hidden: "hidden"
            }
        }
    }
}

/// The content of the panel: tiles, a highlight and the title of the selected window. Its views are kept and used again.
final class SwitcherView: NSView {
    var onHover: ((Int) -> Void)?
    var onClick: ((Int) -> Void)?
    /// Where the pointer was when the panel opened. Nil once it has moved.
    var restingPointer: CGPoint?

    private(set) var layout = PanelLayout(count: 0, in: .zero)
    private var tiles: [Tile] = []
    private var tileViews: [TileView] = []
    private let highlight = HighlightView()
    private let footer = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        footer.alignment = .center
        footer.lineBreakMode = .byTruncatingMiddle
        addSubview(highlight)
        addSubview(footer)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(_ tiles: [Tile], layout: PanelLayout, selected: Int) {
        self.tiles = tiles
        self.layout = layout
        while tileViews.count < tiles.count {
            let view = TileView(), index = tileViews.count
            view.onPress = { [weak self] in self?.onClick?(index) }
            tileViews.append(view)
            addSubview(view)
        }
        for (index, view) in tileViews.enumerated() {
            view.isHidden = index >= tiles.count
            guard index < tiles.count else { continue }
            view.frame = layout.tiles[index]
            view.show(tiles[index], in: layout)
        }
        footer.frame = layout.footer
        select(selected)
    }

    func setThumbnail(_ image: CGImage, at index: Int) {
        guard tiles.indices.contains(index) else { return }
        let isFirst = tiles[index].thumbnail == nil
        tiles[index].thumbnail = image
        tileViews[index].show(tiles[index], in: layout, fades: isFirst)
    }

    func select(_ index: Int) {
        guard tiles.indices.contains(index) else { return }
        highlight.frame = layout.tiles[index]
        for (place, view) in tileViews.enumerated() { view.isSelected = place == index }
        let tile = tiles[index]
        let text = NSMutableAttributedString(string: tile.title, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.labelColor,
        ])
        if !tile.details.isEmpty {
            text.append(NSAttributedString(string: "   " + tile.details, attributes: [
                .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor,
            ]))
        }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingMiddle
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        footer.attributedStringValue = text
    }

    // MARK: - Accessibility

    /// The mouse goes to this view and not to the tiles, so by itself macOS would not find them either.
    nonisolated override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        let tile: NSView? = MainActor.assumeIsolated {
            guard let window else { return nil }
            return layout.tile(at: convert(window.convertPoint(fromScreen: point), from: nil)).map { tileViews[$0] }
        }
        return tile ?? super.accessibilityHitTest(point)
    }

    // MARK: - Mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }

    /// The panel can open right under the pointer, so only a pointer that moves selects anything.
    override func mouseMoved(with event: NSEvent) {
        if let start = restingPointer {
            let place = NSEvent.mouseLocation
            guard hypot(place.x - start.x, place.y - start.y) > 3 else { return }
            restingPointer = nil
        }
        if let index = tile(under: event) { onHover?(index) }
    }

    override func mouseDown(with event: NSEvent) {} // Otherwise mouseUp would not come.

    override func mouseUp(with event: NSEvent) {
        if let index = tile(under: event) { onClick?(index) }
    }

    private func tile(under event: NSEvent) -> Int? { layout.tile(at: convert(event.locationInWindow, from: nil)) }
}

private final class TileView: NSView {
    var onPress: (() -> Void)?
    var isSelected = false
    private var spoken = ""
    private let thumbnail = CALayer()
    private let icon = CALayer()
    private let badge = NSImageView()
    private let title = NSTextField(wrappingLabelWithString: "")

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for picture in [thumbnail, icon] {
            picture.contentsGravity = .resizeAspect
            picture.minificationFilter = .trilinear
            // Changes are immediate. Core Animation would otherwise fade from one icon to the next.
            picture.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "opacity": NSNull(), "hidden": NSNull()]
            layer?.addSublayer(picture)
        }
        thumbnail.cornerRadius = 6
        thumbnail.cornerCurve = .continuous
        thumbnail.masksToBounds = true
        title.font = .systemFont(ofSize: 11)
        title.alignment = .center
        title.maximumNumberOfLines = 2
        title.cell?.truncatesLastVisibleLine = true
        title.isSelectable = false
        badge.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
            .applying(.init(paletteColors: [.white, .darkGray]))
        addSubview(title)
        addSubview(badge)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(_ tile: Tile, in layout: PanelLayout, fades: Bool = false) {
        let area = CGRect(origin: CGPoint(x: ((bounds.width - layout.picture.width) / 2).rounded(), y: 12), size: layout.picture)
        let opacity: Float = tile.state == .normal ? 1 : 0.55
        thumbnail.isHidden = tile.thumbnail == nil
        thumbnail.contents = tile.thumbnail
        thumbnail.opacity = opacity
        icon.contents = tile.icon
        if let image = tile.thumbnail {
            let scale = min(area.width / CGFloat(image.width), area.height / CGFloat(image.height))
            let size = CGSize(width: (CGFloat(image.width) * scale).rounded(), height: (CGFloat(image.height) * scale).rounded())
            thumbnail.frame = CGRect(
                x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(), width: size.width, height: size.height
            )
            // In the corner of the picture, a little outside, so it covers less of the window.
            let side = min(40, (area.height * 0.4).rounded())
            icon.frame = CGRect(x: thumbnail.frame.maxX - side * 0.75, y: thumbnail.frame.maxY - side * 0.8, width: side, height: side)
            icon.opacity = 1
        } else {
            let side = min(72, area.width, area.height)
            icon.frame = CGRect(x: (area.midX - side / 2).rounded(), y: (area.midY - side / 2).rounded(), width: side, height: side)
            icon.opacity = opacity
        }
        if fades, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            for picture in [thumbnail, icon] {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0
                fade.duration = 0.12
                picture.add(fade, forKey: "fade")
            }
        }
        spoken = tile.spoken
        title.stringValue = tile.title
        title.frame = CGRect(x: 4, y: area.maxY + 8, width: bounds.width - 8, height: PanelLayout.titleHeight)
        badge.isHidden = tile.state == .normal
        if let symbol = tile.state.symbol { badge.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tile.state.word) }
        badge.frame = CGRect(x: icon.frame.maxX - 18, y: icon.frame.maxY - 18, width: 20, height: 20)
    }

    // MARK: - Accessibility

    // Answers only when asked, so it costs nothing without VoiceOver. A tile is one button, not a picture and a text.
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { spoken }
    override func isAccessibilitySelected() -> Bool { isSelected }
    override func accessibilityChildren() -> [Any]? { [] }
    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }
}

/// The mark behind the selected tile.
private final class HighlightView: NSView {
    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.cornerCurve = .continuous
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    /// Also called when the appearance changes, which layers do not notice by themselves.
    override func updateLayer() {
        let strong = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
        layer?.borderColor = NSColor.labelColor.cgColor
        layer?.borderWidth = strong ? 2 : 0
    }
}
