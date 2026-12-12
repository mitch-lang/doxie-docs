// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DoxieDocs",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "dxd", targets: ["dxd"]),
        .plugin(name: "DoxieDocsPlugin", targets: ["DoxieDocsPlugin"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
        // A wide range, so that packages with macros can share whichever version they already use.
        .package(url: "https://github.com/swiftlang/swift-syntax", "600.0.0"..<"605.0.0"),
    ],
    targets: [
        .target(name: "DoxieDocsCore", dependencies: [
            .product(name: "SwiftParser", package: "swift-syntax"),
            .product(name: "SwiftSyntax", package: "swift-syntax"),
        ]),
        .executableTarget(name: "dxd", dependencies: [
            "DoxieDocsCore",
            .product(name: "ArgumentParser", package: "swift-argument-parser"),
        ]),
        .plugin(
            name: "DoxieDocsPlugin",
            capability: .command(
                intent: .custom(verb: "dxd", description: "Generate the code that DocC articles show with @Snippet."),
                permissions: [.writeToPackageDirectory(reason: "DoxieDocs writes DoxieDocs.symbols.json into documentation catalogs")]
            ),
            dependencies: ["dxd"]
        ),
        .testTarget(name: "DoxieDocsCoreTests", dependencies: ["DoxieDocsCore"]),
    ]
)
