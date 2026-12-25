// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Deck",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "Deck", path: "Sources/Deck"),
        .testTarget(name: "DeckTests", dependencies: ["Deck"], path: "Tests/DeckTests"),
    ]
)
