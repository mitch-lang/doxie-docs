// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AcmeKit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "AcmeNetworking", targets: ["AcmeNetworking"]),
        .library(name: "AcmeAuth", targets: ["AcmeAuth"]),
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-docc-plugin", exact: "1.5.0"),
    ],
    targets: [
        .target(name: "AcmeNetworking"),
        .target(name: "AcmeAuth", dependencies: ["AcmeNetworking"]),
        .testTarget(name: "AcmeNetworkingTests", dependencies: ["AcmeNetworking"]),
        .testTarget(name: "AcmeAuthTests", dependencies: ["AcmeAuth", "AcmeNetworking"]),
    ]
)
