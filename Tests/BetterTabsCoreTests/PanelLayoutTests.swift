import CoreGraphics
import Testing
@testable import BetterTabsCore

@Suite struct PanelLayoutTests {
    private let screen = CGSize(width: 1512, height: 800)

    @Test(arguments: PanelLayout.TileSize.allCases, [1, 2, 7, 15, 40, 90])
    func everythingFits(size: PanelLayout.TileSize, count: Int) {
        everythingFits(PanelLayout(count: count, in: screen, tileSize: size), count: count)
        everythingFits(PanelLayout(count: count, in: screen, tileSize: size, thumbnails: true), count: count)
    }

    private func everythingFits(_ layout: PanelLayout, count: Int) {
        #expect(layout.tiles.count == count)
        #expect(layout.size.width <= screen.width)
        #expect(layout.size.height <= screen.height)
        let panel = CGRect(origin: .zero, size: layout.size)
        #expect(layout.tiles.allSatisfy(panel.contains))
        #expect(panel.contains(layout.footer))
        for (index, tile) in layout.tiles.enumerated() {
            #expect(!layout.footer.intersects(tile))
            #expect(layout.tiles[(index + 1)...].allSatisfy { !$0.intersects(tile) })
        }
    }

    @Test func usesOneRowWhenItFits() {
        let layout = PanelLayout(count: 7, in: screen)
        #expect(Set(layout.tiles.map(\.minY)).count == 1)
        #expect(layout.picture.width == 72)
    }

    @Test func thumbnailsHaveTheShapeOfADisplay() {
        let layout = PanelLayout(count: 7, in: screen, thumbnails: true)
        #expect(layout.picture == CGSize(width: 200, height: 125))
        #expect(PanelLayout(count: 40, in: screen, thumbnails: true).picture.width < 200)
    }

    @Test func rowsAreAboutEqual() {
        let layout = PanelLayout(count: 15, in: screen)
        let rows = Dictionary(grouping: layout.tiles, by: \.minY).values.map(\.count).sorted()
        #expect(rows == [7, 8])
    }

    @Test func shrinksOnlyWhenItHasTo() {
        #expect(PanelLayout(count: 40, in: screen).picture.width == 72)
        #expect(PanelLayout(count: 90, in: screen).picture.width < 72)
    }

    @Test func findsTheTileUnderThePointer() {
        let layout = PanelLayout(count: 3, in: screen)
        #expect(layout.tile(at: CGPoint(x: layout.tiles[1].midX, y: layout.tiles[1].midY)) == 1)
        #expect(layout.tile(at: CGPoint(x: 1, y: 1)) == nil)
    }

    @Test func upAndDown() {
        let layout = PanelLayout(count: 15, in: screen) // 8 and 7
        #expect(layout.tile(from: 0, rows: 1) == 8)
        #expect(layout.tile(from: 7, rows: 1) == 14)
        #expect(layout.tile(from: 8, rows: 1) < 2)
        #expect(layout.tile(from: 3, rows: -1) >= 8)
        #expect(PanelLayout(count: 5, in: screen).tile(from: 2, rows: 1) == 2)
    }
}
