import Testing
@testable import BetterTabsCore

@Suite struct WindowListTests {
    private func window(_ id: UInt32, _ app: Int32 = 1, minimized: Bool = false, otherSpace: Bool = false) -> AppWindow {
        AppWindow(id: id, app: app, title: "\(id)", isMinimized: minimized, isOnOtherSpace: otherSpace)
    }

    /// App 1 has windows 1 and 2, app 2 has window 3. Used in the order 3, 2, 1, so window 1 is in front.
    private var sample: WindowList {
        var list = WindowList()
        list.update([window(1), window(2)], of: 1)
        list.update([window(3, 2)], of: 2)
        for id: UInt32 in [3, 2, 1] { list.focus(id) }
        return list
    }

    private func order(_ list: WindowList) -> [UInt32] { list.windows.map(\.id) }

    @Test func mostRecentWindowIsFirst() {
        var list = sample
        #expect(order(list) == [1, 2, 3])
        list.focus(3)
        #expect(order(list) == [3, 1, 2])
        list.focus(3)
        #expect(order(list) == [3, 1, 2])
    }

    @Test func startsWithTheStackingOrder() {
        var list = WindowList(stackingOrder: [7, 5, 6])
        // Apps answer in any order, and window 9 is on another Space, so it is not on the screen.
        list.update([window(5), window(6), window(9)], of: 1, justOpened: false)
        list.update([window(7, 2)], of: 2, justOpened: false)
        #expect(order(list) == [7, 5, 6, 9])
    }

    @Test func newWindowsGoBehindTheOneInUse() {
        var list = sample
        list.update([window(3, 2), window(4, 2), window(5, 2)], of: 2)
        #expect(order(list) == [1, 5, 4, 2, 3])
        #expect(list.focused == 1)
    }

    @Test func minimizedWindowsGoToTheEnd() {
        var list = sample
        list.update([window(1, minimized: true), window(2)], of: 1)
        #expect(order(list) == [2, 3, 1])
        // Staying minimized changes nothing, and using the window again brings it back.
        list.update([window(1, minimized: true), window(2)], of: 1)
        #expect(order(list) == [2, 3, 1])
        list.focus(1)
        #expect(order(list) == [1, 2, 3])
    }

    @Test func forgetsClosedWindowsAndApps() {
        var list = sample
        list.update([window(2)], of: 1)
        #expect(order(list) == [2, 3])
        #expect(list.focused == nil)
        list.remove(app: 1)
        #expect(order(list) == [3])
    }

    @Test func focusOutsideTheListKeepsTheOrder() {
        var list = sample
        list.focus(99)
        #expect(list.focused == nil)
        #expect(order(list) == [1, 2, 3])
        list.focus(1)
        #expect(list.focused == 1)
    }

    @Test func updateKeepsTheOrderAndRefreshesTheRest() {
        var list = sample
        list.update([AppWindow(id: 2, app: 1, title: "new", isOnOtherSpace: true), window(1)], of: 1)
        #expect(order(list) == [1, 2, 3])
        #expect(list.windows[1].title == "new")
        #expect(list.windows[1].isOnOtherSpace)
        list.setTitle("newer", of: 2)
        #expect(list.windows[1].title == "newer")
    }

    @Test func filter() {
        var list = WindowList(stackingOrder: [1, 2, 3, 4])
        list.update([window(1), window(2, minimized: true), window(3, otherSpace: true)], of: 1, justOpened: false)
        list.update([window(4, 2)], of: 2, justOpened: false)
        list.setHidden(true, app: 2)
        #expect(list.choices().map(\.id) == [1, 2, 3, 4])
        #expect(list.choices(WindowFilter(minimized: false)).map(\.id) == [1, 3, 4])
        #expect(list.choices(WindowFilter(otherSpaces: false)).map(\.id) == [1, 2, 4])
        #expect(list.choices(WindowFilter(hiddenApps: false)).map(\.id) == [1, 2, 3])
        list.setHidden(false, app: 2)
        #expect(list.choices(WindowFilter(hiddenApps: false)).count == 4)
    }
}

@Suite struct SelectionTests {
    private let windows = (1...4).map { AppWindow(id: $0, app: 1) }

    @Test func startsAtThePreviousWindow() {
        #expect(Selection(windows, focused: 1)?.selected.id == 2)
        #expect(Selection(windows, focused: 1, backwards: true)?.selected.id == 4)
    }

    /// For example on an empty desktop, or in a window that the switcher does not list.
    @Test func startsAtTheFirstWindowWhenTheUserIsElsewhere() {
        #expect(Selection(windows, focused: nil)?.selected.id == 1)
    }

    @Test func oneWindowOrNone() {
        #expect(Selection([windows[0]], focused: 1)?.selected.id == 1)
        #expect(Selection([], focused: nil) == nil)
    }

    @Test func goesAround() {
        var selection = Selection(windows, focused: 1)!
        selection.move(by: 3)
        #expect(selection.index == 0)
        selection.move(by: -1)
        #expect(selection.index == 3)
    }

    @Test func stopsAtTheEndsWhenAsked() {
        var selection = Selection(windows, focused: 1)!
        selection.move(by: 5, wraps: false)
        #expect(selection.index == 3)
        selection.move(by: -5, wraps: false)
        #expect(selection.index == 0)
    }

    @Test func nextWindowTakesThePlaceOfAClosedOne() {
        var selection = Selection(windows, focused: 1)!
        selection.select(2)
        #expect(selection.updated(from: windows.filter { $0.id != 3 })?.selected.id == 4)
        #expect(selection.updated(from: windows.filter { $0.id != 1 })?.selected.id == 3)
        #expect(selection.updated(from: [windows[0], windows[1]])?.selected.id == 2)
        #expect(selection.updated(from: []) == nil)
    }

    @Test func keepsItsOrderAndTakesNewTitles() {
        let selection = Selection(windows, focused: 1)!
        let current = [AppWindow(id: 9, app: 1), AppWindow(id: 2, app: 1, title: "new")] + windows.filter { $0.id != 2 }
        let updated = selection.updated(from: current)
        #expect(updated?.windows.map(\.id) == [1, 2, 3, 4])
        #expect(updated?.selected.title == "new")
    }
}
