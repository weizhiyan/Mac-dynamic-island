// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DynamicIsland",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "DynamicIsland", targets: ["DynamicIsland"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", exact: "2.14.0"),
        .package(url: "https://github.com/hummingbird-project/hummingbird-websocket.git", exact: "2.1.0")
    ],
    targets: [
        .executableTarget(
            name: "DynamicIsland",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "HummingbirdCore", package: "hummingbird"),
                .product(name: "HummingbirdTLS", package: "hummingbird"),
                .product(name: "HummingbirdWebSocket", package: "hummingbird-websocket")
            ],
            path: "Sources/DynamicIsland",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "DynamicIslandTests",
            dependencies: ["DynamicIsland"],
            path: "Tests/DynamicIslandTests"
        )
    ]
)
