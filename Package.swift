// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "doxie-docs",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "doxie", targets: ["doxie"]),
        .plugin(name: "DoxiePlugin", targets: ["DoxiePlugin"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
        // A wide range, so that packages with macros can share whichever version they already use.
        .package(url: "https://github.com/swiftlang/swift-syntax", "600.0.0"..<"605.0.0"),
    ],
    targets: [
        .target(name: "DoxieCore", dependencies: [
            .product(name: "SwiftParser", package: "swift-syntax"),
            .product(name: "SwiftSyntax", package: "swift-syntax"),
        ]),
        .executableTarget(name: "doxie", dependencies: [
            "DoxieCore",
            .product(name: "ArgumentParser", package: "swift-argument-parser"),
        ]),
        .plugin(
            name: "DoxiePlugin",
            capability: .command(
                intent: .custom(verb: "doxie", description: "Generate the code that DocC articles show with @Snippet."),
                permissions: [.writeToPackageDirectory(reason: "Doxie writes doxie.symbols.json into documentation catalogs")]
            ),
            dependencies: ["doxie"]
        ),
        .testTarget(name: "DoxieCoreTests", dependencies: ["DoxieCore"]),
    ]
)
