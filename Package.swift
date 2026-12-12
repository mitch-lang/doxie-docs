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
        .package(url: "https://github.com/jpsim/Yams", from: "6.0.0"),
        .package(url: "https://github.com/hummingbird-project/swift-mustache", from: "2.1.0"),
    ],
    targets: [
        .target(name: "DoxieDocsCore", dependencies: [
            .product(name: "SwiftParser", package: "swift-syntax"),
            .product(name: "SwiftSyntax", package: "swift-syntax"),
        ]),
        .target(
            name: "DoxieDocsSite",
            dependencies: [
                "DoxieDocsCore",
                .product(name: "Mustache", package: "swift-mustache"),
                .product(name: "SwiftIDEUtils", package: "swift-syntax"),
                .product(name: "SwiftParser", package: "swift-syntax"),
                .product(name: "Yams", package: "Yams"),
            ],
            // Part of the executable, so that 'dxd' is a single file.
            resources: [.embedInCode("Resources")]
        ),
        .executableTarget(name: "dxd", dependencies: [
            "DoxieDocsCore",
            "DoxieDocsSite",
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
        .testTarget(name: "DoxieDocsSiteTests", dependencies: ["DoxieDocsSite"]),
    ]
)
