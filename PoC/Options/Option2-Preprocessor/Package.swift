// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Option2-Preprocessor",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "EmbedCore", targets: ["EmbedCore"]),
        .executable(name: "embed-source", targets: ["embed-source"]),
    ],
    targets: [
        .target(name: "EmbedCore"),
        .executableTarget(name: "embed-source", dependencies: ["EmbedCore"]),
        .testTarget(name: "EmbedCoreTests", dependencies: ["EmbedCore"]),
    ]
)
