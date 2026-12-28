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

        /// The width of a thumbnail.
        var thumbnail: CGFloat {
            switch self {
            case .small: 150
            case .medium: 200
            case .large: 280
            }
        }
    }

    public static let titleHeight: CGFloat = 28 // two lines
    static let footerHeight: CGFloat = 20
    static let margin: CGFloat = 16
    static let gap: CGFloat = 4
    /// Narrower than this, the title of the selected window would not fit at the bottom.
    static let minimumWidth: CGFloat = 380

    /// The part of a tile for the icon or the thumbnail.
    public let picture: CGSize
    public let tiles: [CGRect]
    /// Where the full title of the selected window goes.
    public let footer: CGRect
    public let size: CGSize

    /// Uses as few rows as possible, with about the same number of tiles in each. Tiles get smaller only when the rows
    /// do not fit.
    public init(count: Int, in available: CGSize, tileSize: TileSize = .medium, thumbnails: Bool = false) {
        let wanted = thumbnails ? tileSize.thumbnail : tileSize.icon
        let smaller: [CGFloat] = thumbnails ? [240, 200, 170, 150, 130, 110, 90, 70] : [64, 56, 48, 40, 32, 24]
        var layout = Self(count: count, in: available, pictureWidth: wanted, thumbnails: thumbnails)
        for width in smaller where width < wanted && layout.size.height > available.height {
            layout = Self(count: count, in: available, pictureWidth: width, thumbnails: thumbnails)
        }
        self = layout
    }

    private init(count: Int, in available: CGSize, pictureWidth: CGFloat, thumbnails: Bool) {
        // Thumbnails have the shape of a display. Icons are narrower than their titles.
        let picture = CGSize(width: pictureWidth, height: thumbnails ? (pictureWidth / 1.6).rounded() : pictureWidth)
        let tile = CGSize(width: max(pictureWidth + (thumbnails ? 24 : 60), 96), height: picture.height + Self.titleHeight + 30)
        let columnsThatFit = max(1, Int((available.width - 2 * Self.margin + Self.gap) / (tile.width + Self.gap)))
        let rows = max(1, Int((Double(count) / Double(columnsThatFit)).rounded(.up)))
        let columns = max(1, Int((Double(count) / Double(rows)).rounded(.up)))

        func width(of tiles: Int) -> CGFloat { CGFloat(tiles) * (tile.width + Self.gap) - Self.gap }
        let innerWidth = max(width(of: columns), Self.minimumWidth - 2 * Self.margin)
        self.picture = picture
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
