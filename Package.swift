// swift-tools-version: 6.0
import PackageDescription

let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "ClaudeDeck",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ClaudeDeck", targets: ["ClaudeDeck"]),
        .executable(name: "deck", targets: ["deck"]),
    ],
    targets: [
        .target(name: "DeckCore", swiftSettings: v5),
        .executableTarget(name: "ClaudeDeck", dependencies: ["DeckCore"], swiftSettings: v5),
        .executableTarget(name: "deck", dependencies: ["DeckCore"], swiftSettings: v5),
        .testTarget(name: "DeckCoreTests", dependencies: ["DeckCore"], swiftSettings: v5),
    ]
)
