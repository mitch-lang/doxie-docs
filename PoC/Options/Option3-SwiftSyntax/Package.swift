// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Option3-SwiftSyntax",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "SymbolIndex", targets: ["SymbolIndex"]),
        .executable(name: "embed-symbols", targets: ["embed-symbols"]),
    ],
    dependencies: [
        .package(path: "../Option2-Preprocessor"),
        // 603.x parses the Swift 6.3 grammar. Move this together with the toolchain.
        .package(url: "https://github.com/swiftlang/swift-syntax", "603.0.2"..<"604.0.0"),
    ],
    targets: [
        .target(name: "SymbolIndex", dependencies: [
            .product(name: "EmbedCore", package: "Option2-Preprocessor"),
            .product(name: "SwiftParser", package: "swift-syntax"),
            .product(name: "SwiftSyntax", package: "swift-syntax"),
        ]),
        .executableTarget(name: "embed-symbols", dependencies: ["SymbolIndex"]),
        .testTarget(name: "SymbolIndexTests", dependencies: ["SymbolIndex"]),
    ]
)
