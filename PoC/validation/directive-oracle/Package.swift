// swift-tools-version: 6.2
import PackageDescription

// Compares EmbedCore's hand-written directive scanner with swift-markdown, the parser DocC itself uses.
let package = Package(
    name: "directive-oracle",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(path: "../../Options/Option2-Preprocessor"),
        .package(url: "https://github.com/swiftlang/swift-markdown", exact: "0.9.0"),
    ],
    targets: [
        .testTarget(name: "DirectiveOracleTests", dependencies: [
            .product(name: "EmbedCore", package: "Option2-Preprocessor"),
            .product(name: "Markdown", package: "swift-markdown"),
        ]),
    ]
)
