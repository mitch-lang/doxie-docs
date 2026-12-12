// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Hybrid-SnippetGraph",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(path: "../Option2-Preprocessor"),
        .package(path: "../Option3-SwiftSyntax"),
    ],
    targets: [
        .target(name: "SnippetGraph", dependencies: [
            .product(name: "EmbedCore", package: "Option2-Preprocessor"),
            .product(name: "SymbolIndex", package: "Option3-SwiftSyntax"),
        ]),
        .executableTarget(name: "generate-snippets", dependencies: ["SnippetGraph"]),
        .testTarget(name: "SnippetGraphTests", dependencies: ["SnippetGraph"]),
    ]
)
