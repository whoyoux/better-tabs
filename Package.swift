// swift-tools-version:6.3
import PackageDescription

let package = Package(
    name: "BetterTabs",
    platforms: [.macOS(.v15)],
    targets: [
        // Order, filters, selection, layout and titles. No UI frameworks here.
        .target(name: "BetterTabsCore"),
        .executableTarget(
            name: "BetterTabs",
            dependencies: ["BetterTabsCore"],
            // The app target is UI code, so it lives on the main actor unless it opts out.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "BetterTabsCoreTests", dependencies: ["BetterTabsCore"]),
    ]
)
