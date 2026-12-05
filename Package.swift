// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ChessTrainer",
    platforms: [
        .iOS(.v26),
        .macOS(.v26)
    ],
    products: [
        .library(
            name: "ChessTrainerCore",
            targets: ["ChessTrainerCore"]
        ),
        .executable(
            name: "ChessTrainerApp",
            targets: ["ChessTrainerApp"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/chesskit-app/chesskit-swift.git", from: "0.17.0"),
        .package(url: "https://github.com/chesskit-app/chesskit-engine.git", from: "0.7.0")
    ],
    targets: [
        .target(
            name: "ChessTrainerCore",
            dependencies: [
                .product(name: "ChessKit", package: "chesskit-swift"),
                .product(name: "ChessKitEngine", package: "chesskit-engine")
            ],
            resources: [
                .copy("Resources/Openings"),
                .copy("Resources/NNUE"),
                .copy("Resources/Playbook")
            ]
        ),
        .executableTarget(
            name: "ChessTrainerApp",
            dependencies: ["ChessTrainerCore"],
            resources: [
                .process("Assets.xcassets")
            ]
        ),
        .executableTarget(
            name: "ChessTrainerTestsCLI",
            dependencies: ["ChessTrainerCore"]
        ),
        .testTarget(
            name: "ChessTrainerCoreTests",
            dependencies: ["ChessTrainerCore"]
        )
    ]
)
