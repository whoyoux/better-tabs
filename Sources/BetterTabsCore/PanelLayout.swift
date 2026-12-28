import CoreGraphics

/// Where everything in the panel goes. The origin is the top left corner.
public struct PanelLayout: Equatable, Sendable {
    public enum TileSize: String, CaseIterable, Sendable {
        case small, medium, large

        var icon: CGFloat {
            switch self {
            case .small: 48
            case .medium: 72
            case .large: 96
            }
        }
    }

    public static let titleHeight: CGFloat = 28 // two lines
    static let footerHeight: CGFloat = 20
    static let margin: CGFloat = 16
    static let gap: CGFloat = 4
    /// Narrower than this, the title of the selected window would not fit at the bottom.
    static let minimumWidth: CGFloat = 380

    public let iconSide: CGFloat
    public let tiles: [CGRect]
    /// Where the full title of the selected window goes.
    public let footer: CGRect
    public let size: CGSize

    /// Uses as few rows as possible, with about the same number of tiles in each. Tiles get smaller only when the rows
    /// do not fit.
    public init(count: Int, in available: CGSize, tileSize: TileSize = .medium) {
        var layout = Self(count: count, in: available, icon: tileSize.icon)
        for icon in [CGFloat(64), 56, 48, 40, 32, 24] where icon < tileSize.icon && layout.size.height > available.height {
            layout = Self(count: count, in: available, icon: icon)
        }
        self = layout
    }

    private init(count: Int, in available: CGSize, icon: CGFloat) {
        let tile = CGSize(width: max(icon + 60, 96), height: icon + Self.titleHeight + 30)
        let columnsThatFit = max(1, Int((available.width - 2 * Self.margin + Self.gap) / (tile.width + Self.gap)))
        let rows = max(1, Int((Double(count) / Double(columnsThatFit)).rounded(.up)))
        let columns = max(1, Int((Double(count) / Double(rows)).rounded(.up)))

        func width(of tiles: Int) -> CGFloat { CGFloat(tiles) * (tile.width + Self.gap) - Self.gap }
        let innerWidth = max(width(of: columns), Self.minimumWidth - 2 * Self.margin)
        iconSide = icon
        tiles = (0..<count).map { index in
            let row = index / columns
            let inThisRow = min(columns, count - row * columns)
            let left = Self.margin + (innerWidth - width(of: inThisRow)) / 2
            return CGRect(
                x: (left + CGFloat(index % columns) * (tile.width + Self.gap)).rounded(),
                y: Self.margin + CGFloat(row) * (tile.height + Self.gap), width: tile.width, height: tile.height
            )
        }
        let bottom = Self.margin + CGFloat(rows) * (tile.height + Self.gap) - Self.gap
        footer = CGRect(x: Self.margin, y: bottom + 10, width: innerWidth, height: Self.footerHeight)
        size = CGSize(width: innerWidth + 2 * Self.margin, height: footer.maxY + 12)
    }

    public func tile(at point: CGPoint) -> Int? { tiles.firstIndex { $0.contains(point) } }

    /// The closest tile in the row above or below. Goes around at the top and the bottom.
    public func tile(from index: Int, rows: Int) -> Int {
        let tops = Set(tiles.map(\.minY)).sorted()
        guard tops.count > 1, let row = tops.firstIndex(of: tiles[index].minY) else { return index }
        let top = tops[((row + rows) % tops.count + tops.count) % tops.count]
        return tiles.indices.filter { tiles[$0].minY == top }.min {
            abs(tiles[$0].midX - tiles[index].midX) < abs(tiles[$1].midX - tiles[index].midX)
        } ?? index
    }
}
