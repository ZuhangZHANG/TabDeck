// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TabDeck",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "TabDeck", targets: ["TabDeck"])],
    targets: [
        .target(name: "DeckKit"),
        .executableTarget(name: "TabDeck", dependencies: ["DeckKit"]),
        .testTarget(name: "DeckKitTests", dependencies: ["DeckKit"]),
        .testTarget(name: "TabDeckTests", dependencies: ["TabDeck", "DeckKit"])
    ]
)
