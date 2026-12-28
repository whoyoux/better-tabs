import Testing
@testable import BetterTabsCore

@Suite struct WindowTitleTests {
    @Test(arguments: [
        ("GitHub - Google Chrome", "GitHub"),
        ("GitHub - Google Chrome – Work", "GitHub"),
        ("Tips - Tricks - Google Chrome", "Tips - Tricks"),
        ("  GitHub  ", "GitHub"),
    ])
    func cutsTheAppName(title: String, expected: String) {
        #expect(WindowTitle.short(title, appNames: ["Google Chrome"]) == expected)
    }

    @Test func triesEveryName() {
        #expect(WindowTitle.short("main.swift — better-tabs — Visual Studio Code", appNames: ["Code", "Visual Studio Code"])
            == "main.swift — better-tabs")
    }

    @Test(arguments: [
        "Google Chrome tips",
        "Reviews - Google Chromebook",
        "main.swift — better-tabs",
    ])
    func keepsOtherTitles(title: String) {
        #expect(WindowTitle.short(title, appNames: ["Google Chrome"]) == title)
    }

    @Test(arguments: ["", "   ", " - Google Chrome", "Google Chrome"])
    func usesTheAppNameWhenNothingIsLeft(title: String) {
        #expect(WindowTitle.short(title, appNames: ["Google Chrome"]) == "Google Chrome")
    }
}
