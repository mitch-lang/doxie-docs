import DoxieDocsCore
@testable import DoxieDocsSite
import Foundation
import Testing

private func git(_ arguments: String..., in root: URL) throws { try run(["git"] + arguments, in: root, log: .nullDevice) }

@Test func firstSite() throws {
    let root = try directory(["a b/My \"Docs\": 1/x": ""]).appendingPathComponent("a b/My \"Docs\": 1")
    #expect(try Starter(root: root).create() == ["Docs/Guide.docc/GettingStarted.md", "Docs/Guide.docc/Guide.md", "doxie.yml"])
    let yaml = try text(root.appendingPathComponent("doxie.yml"))
    #expect(yaml.hasSuffix("\nsite_name: \"My \\\"Docs\\\": 1\"\ndocs:\n  - catalog: Docs/Guide.docc\n"))
    let configuration = try Configuration(contentsOf: root.appendingPathComponent("doxie.yml"))
    #expect(configuration.siteName == "My \"Docs\": 1")

    // What somebody sees first has no mistakes.
    let outcome = try SiteBuilder(root: root, configuration: configuration).build(to: root.appendingPathComponent("site"), strict: true)
    #expect(outcome.errors + outcome.warnings.filter { !$0.contains("the site has no search") } == [])

    let error = #expect(throws: (any Error).self) { try Starter(root: root).create() }
    #expect("\(try #require(error))".hasSuffix("/doxie.yml already exists"))
    #expect(try text(root.appendingPathComponent("doxie.yml")) == yaml)
}

@Test func existingCatalogs() throws {
    let root = try directory([
        "App/App.docc/App.md": "", "Guides/More & more.docc/More.md": "", ".hidden/No.docc/No.md": "",
        "Checkouts/Other/Package.swift": "", "Checkouts/Other/Sources/Other/Other.docc/Other.md": "",
    ])
    #expect(try Starter(root: root).create() == ["doxie.yml"])
    #expect(try Configuration(contentsOf: root.appendingPathComponent("doxie.yml")).sources == [.catalog("App/App.docc"), .catalog("Guides/More & more.docc")])
}

@Test func existingPackage() throws {
    let manifest = """
        // swift-tools-version: 6.0
        import PackageDescription
        let package = Package(name: "Kit", targets: [
            .target(name: "A"), .target(name: "B", path: "Code/B"), .executableTarget(name: "tool", dependencies: ["A"]), .testTarget(name: "ATests", dependencies: ["A"]),
        ])
        """
    let files = [
        "Package.swift": manifest, "Sources/A/A.swift": "", "Code/B/B.swift": "", "Sources/tool/main.swift": "", "Tests/ATests/T.swift": "",
        "Tests/ATests/Fixture.docc/F.md": "",
    ]
    func sources(_ others: [String: String]) throws -> [Configuration.Source] {
        let root = try directory(files.merging(others) { $1 })
        _ = try Starter(root: root).create()
        return try Configuration(contentsOf: root.appendingPathComponent("doxie.yml")).sources
    }
    // Without any articles, these are the modules that other packages use.
    #expect(try sources([:]) == [.target("A"), .target("B")])
    #expect(try sources(["Code/B/B.docc/B.md": "", "Sources/tool/tool.docc/tool.md": "", "Docs/Guide.docc/Guide.md": ""]) == [.target("B"), .target("tool"), .catalog("Docs/Guide.docc")])
}

@Test func filesThatGitIgnores() throws {
    let root = try directory(["Docs.docc/Docs.md": "", ".gitignore": ".build/"])
    try git("init", "--quiet", in: root)
    try git("remote", "add", "origin", "git@github.com:Acme/Kit.git", in: root)
    #expect(try Starter(root: root).create() == [".gitignore", "doxie.yml"])
    #expect(try text(root.appendingPathComponent(".gitignore")) == ".build/\nsite/\nDoxieDocs.symbols.json\n")
    #expect(try Configuration(contentsOf: root.appendingPathComponent("doxie.yml")).siteURL == "https://acme.github.io/Kit/")

    // In a directory of a repository that ignores one of them already.
    let part = root.appendingPathComponent("part")
    try write("", to: part.appendingPathComponent("Docs.docc/Docs.md"))
    try write("*.symbols.json\n", to: root.appendingPathComponent(".gitignore"))
    #expect(try Starter(root: part).create() == [".gitignore", "doxie.yml"])
    #expect(try text(part.appendingPathComponent(".gitignore")) == "site/\n")
}

@Test func addressesOnGitHubPages() {
    #expect(Starter.pagesURL("Acme/Kit") == "https://acme.github.io/Kit")
    #expect(Starter.pagesURL("Acme/Acme.github.io") == "https://acme.github.io")
}
