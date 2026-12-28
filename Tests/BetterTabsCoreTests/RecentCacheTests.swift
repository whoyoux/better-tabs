import Testing
@testable import BetterTabsCore

@Suite struct RecentCacheTests {
    @Test func forgetsTheOldestAboveTheLimit() {
        var cache = RecentCache<Int, String>(limit: 10)
        cache.store("a", for: 1, cost: 4)
        cache.store("b", for: 2, cost: 4)
        cache.store("a again", for: 1, cost: 4)
        cache.store("c", for: 3, cost: 4)
        #expect(cache[2] == nil)
        #expect(cache[1] == "a again")
        #expect(cache[3] == "c")
    }

    @Test func neverKeepsMoreThanTheLimit() {
        var cache = RecentCache<Int, String>(limit: 10)
        cache.store("huge", for: 1, cost: 11)
        #expect(cache[1] == nil)
        cache.store("fits", for: 2, cost: 10)
        #expect(cache[2] == "fits")
    }

    @Test func dropsWhatIsNotWanted() {
        var cache = RecentCache<Int, String>(limit: 10)
        for key in 1...3 { cache.store("x", for: key, cost: 3) }
        cache.removeAll { $0 != 2 }
        #expect(cache[1] == nil && cache[2] == "x" && cache[3] == nil)
        cache.store("y", for: 4, cost: 7)
        #expect(cache[2] == "x" && cache[4] == "y")
    }
}
