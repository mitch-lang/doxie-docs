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
    try git("init", "--quiet", "--initial-branch=trunk", in: root)
    try git("remote", "add", "origin", "git@github.com:Acme/Kit.git", in: root)
    #expect(try Starter(root: root).create() == [".gitignore", Starter.workflowFile, "doxie.yml"])
    #expect(try text(root.appendingPathComponent(Starter.workflowFile)) == Starter.workflow(branch: "trunk", buildsTargets: false))
    #expect(try text(root.appendingPathComponent(".gitignore")) == ".build/\n/site/\n/book/\nDoxieDocs.symbols.json\n")
    #expect(try Configuration(contentsOf: root.appendingPathComponent("doxie.yml")).siteURL == "https://acme.github.io/Kit/")

    // In a directory of a repository that ignores one of them already.
    let part = root.appendingPathComponent("part")
    try write("", to: part.appendingPathComponent("Docs.docc/Docs.md"))
    try write("*.symbols.json\n", to: root.appendingPathComponent(".gitignore"))
    #expect(try Starter(root: part).create() == [".gitignore", "doxie.yml"])
    #expect(try text(part.appendingPathComponent(".gitignore")) == "/site/\n/book/\n")
    #expect(isIgnored("book/book.md", in: part) == true)
    #expect(isIgnored("site/index.html", in: part) == true)
    #expect(isIgnored("Sources/site/S.swift", in: part) == false)
}

/// A rule for some of the files in an output is not enough.
@Test func rulesForSomeFiles() throws {
    let rules = "*.html\n*.css\n*.md\n*.symbols.json\n"
    let root = try directory(["Docs.docc/Docs.md": "", ".gitignore": rules])
    try git("init", "--quiet", in: root)
    #expect(try Starter(root: root).create() == [".gitignore", "doxie.yml"])
    #expect(try text(root.appendingPathComponent(".gitignore")) == rules + "/site/\n/book/\n")
}

/// So could an output in which somebody put something since dxd wrote it.
@Test func documentationAddedToAnOutput() throws {
    let marker = "dxd created this directory, and replaces it with each build.\n\nThe files that it wrote:\n[\"book.md\"]\n"
    let written = try directory(["Docs.docc/Docs.md": "", "book/.doxiedocs": marker, "book/book.md": ""])
    try git("init", "--quiet", in: written)
    _ = try Starter(root: written).create()
    #expect(try text(written.appendingPathComponent(".gitignore")) == "/site/\n/book/\nDoxieDocs.symbols.json\n")
    let added = try directory(["book/.doxiedocs": marker, "book/book.md": "", "book/Guide.docc/Guide.md": ""])
    try git("init", "--quiet", in: added)
    _ = try Starter(root: added).create()
    #expect(try text(added.appendingPathComponent(".gitignore")) == "/site/\nDoxieDocs.symbols.json\n")
    #expect(try Configuration(contentsOf: added.appendingPathComponent("doxie.yml")).sources == [.catalog("book/Guide.docc")])
    // A marker from before dxd 0.3 does not say what dxd wrote.
    let legacy = try directory(["book/.doxiedocs": "dxd created this directory, and replaces it with each build.\n", "book/Guide.docc/Guide.md": ""])
    try git("init", "--quiet", in: legacy)
    _ = try Starter(root: legacy).create()
    #expect(try text(legacy.appendingPathComponent(".gitignore")) == "/site/\nDoxieDocs.symbols.json\n")
}

/// A directory with the name of an output, which dxd did not make, could contain documentation.
@Test func documentationInADirectoryNamedBook() throws {
    let root = try directory(["book/Guide.docc/Guide.md": ""])
    try git("init", "--quiet", in: root)
    #expect(try Starter(root: root).create() == [".gitignore", "doxie.yml"])
    #expect(try text(root.appendingPathComponent(".gitignore")) == "/site/\nDoxieDocs.symbols.json\n")
    #expect(try Configuration(contentsOf: root.appendingPathComponent("doxie.yml")).sources == [.catalog("book/Guide.docc")])
}

@Test func filesThatTheStarterFinds() throws {
    // This catalog is not in the list, because it belongs to another package.
    let root = try directory(["Docs/Package.swift": "", "Docs/Guide.docc/Guide.md": "mine"])
    #expect(try Starter(root: root).create() == ["doxie.yml"])
    #expect(try files(in: root) == ["Docs/Package.swift", "Docs/Guide.docc/Guide.md", "doxie.yml"])
    #expect(try text(root.appendingPathComponent("Docs/Guide.docc/Guide.md")) == "mine")
    #expect(try Configuration(contentsOf: root.appendingPathComponent("doxie.yml")).sources == [.catalog("Docs/Guide.docc")])

    // This is not UTF-8.
    let old = Data("secret\n# gel".utf8) + [0xF6] + Data("scht\n".utf8)
    for content in [old, Data(), Data("secret\r\n".utf8), Data("secret".utf8)] {
        let root = try directory(["Docs.docc/Docs.md": ""])
        let ignored = root.appendingPathComponent(".gitignore")
        try git("init", "--quiet", in: root)
        try content.write(to: ignored)
        #expect(try Starter(root: root).create() == [".gitignore", "doxie.yml"])
        let end = content.isEmpty || content.last == 10 ? "" : "\n"
        #expect(try Data(contentsOf: ignored) == content + Data("\(end)/site/\n/book/\nDoxieDocs.symbols.json\n".utf8))
    }

    // The administrator, as whom tests run in a container, can read everything.
    if geteuid() != 0 {
        let root = try directory([".gitignore": "secret\n"])
        let ignored = root.appendingPathComponent(".gitignore")
        try git("init", "--quiet", in: root)
        try FileManager.default.setAttributes([.posixPermissions: 0o200], ofItemAtPath: ignored.path)
        #expect(throws: (any Error).self) { try Starter(root: root).create() }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: ignored.path)
        #expect(try text(ignored) == "secret\n")
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("doxie.yml").path))
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Docs").path))
    }
}

@Test func workflowForGitHubPages() throws {
    let workflow = Starter.workflow(branch: "main")
    #expect(workflow.contains("    branches: [\"main\"]\n") && workflow.contains("      - uses: mitch-lang/doxie-docs@\(doxieDocsVersion)\n"))
    // Only a target has to compile, which can need macOS.
    #expect(workflow.contains("    runs-on: macos-latest\n"))
    #expect(Starter.workflow(branch: "main", buildsTargets: false).contains("    runs-on: ubuntu-latest\n"))
    #expect(Starter.workflow(branch: "a: b").contains("    branches: [\"a: b\"]\n"))
    // Git allows characters that GitHub reads as a pattern. In YAML, each backslash is written twice.
    #expect(Starter.workflow(branch: "!docs").contains("    branches: [\"\\\\!docs\"]\n"))
    #expect(Starter.workflow(branch: "release+1]").contains("    branches: [\"release\\\\+1]\"]\n"))
    #expect(Starter.workflow(branch: "a!b").contains("    branches: [\"a!b\"]\n"))
    // Without quotes, YAML would read a number, or nothing.
    #expect(Starter.workflow(branch: "1.10").contains("    branches: [\"1.10\"]\n"))
    #expect(Starter.workflow(branch: "null").contains("    branches: [\"null\"]\n"))
    // The documentation shows the same.
    let article = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../Docs/DoxieDocs.docc/PublishingOnGitHubPages.md").standardized
    #expect(try text(article).contains("```yaml\n" + workflow + "```\n"))

    // Not if there is one, or if the site is in a directory of the repository.
    let root = try directory(["Docs.docc/Docs.md": "", "part/Docs.docc/Docs.md": "", Starter.workflowFile: "mine"])
    try git("init", "--quiet", in: root)
    try git("remote", "add", "origin", "https://github.com/Acme/Kit", in: root)
    #expect(try Starter(root: root.appendingPathComponent("part")).create() == [".gitignore", "doxie.yml"])
    var warnings: [String] = []
    #expect(try Starter(root: root).create { warnings.append($0) } == [".gitignore", "doxie.yml"])
    #expect(try text(root.appendingPathComponent(Starter.workflowFile)) == "mine")
    #expect(warnings == ["there is no workflow for GitHub Pages, because \(Starter.workflowFile) is there for something else; see \(Starter.publishingURL)"])

    // Not if another workflow publishes on GitHub Pages.
    let others = [
        "pages.yml": (true, "on: push\njobs:\n  a:\n    steps:\n      - uses: actions/deploy-pages@v4\n"),
        "site.yaml": (true, "jobs:\n  a: {steps: [run: make]}\n  b:\n    steps:\n      - { name: Publish, uses: \"JamesIves/github-pages-deploy-action@v4\" }\n"),
        // Mentions of Pages, and another service for websites.
        "tests.yml": (false, """
            on:
              push:
                branches-ignore: [gh-pages]
            permissions:
              pages: write
            jobs:
              a:
                steps:
                  # - uses: actions/deploy-pages@v4
                  - uses: cloudflare/pages-action@v1
            """),
        "broken.yml": (false, "jobs: [\n"),
        "link.yml": (false, ""),
    ]
    for (name, (publishes, text)) in others {
        let other = try directory(["Docs.docc/Docs.md": "", ".github/workflows/\(name)": text])
        if name == "link.yml" {
            // GitHub would not run it.
            try FileManager.default.removeItem(at: other.appendingPathComponent(".github/workflows/link.yml"))
            try Data(others["pages.yml"]!.1.utf8).write(to: other.appendingPathComponent("shared.yml"))
            try FileManager.default.createSymbolicLink(atPath: other.appendingPathComponent(".github/workflows/link.yml").path, withDestinationPath: "../../shared.yml")
        }
        try git("init", "--quiet", in: other)
        try git("remote", "add", "origin", "https://github.com/Acme/Kit", in: other)
        #expect(Starter(root: other).pagesWorkflow() == (publishes ? ".github/workflows/\(name)" : nil), "\(name)")
        let files = try Starter(root: other).create()
        #expect(files.contains(Starter.workflowFile) == !publishes, "\(name)")
    }
}

/// Older versions of Git do not record the first branch of 'origin' when they fetch it.
@Test func branchOfTheWorkflow() throws {
    let root = try directory(["Docs.docc/Docs.md": ""])
    try git("init", "--quiet", "--initial-branch=feature", in: root)
    try git("remote", "add", "origin", "https://github.com/Acme/Kit", in: root)
    #expect(Starter(root: root).branch == "feature")
    try git("-c", "user.name=A", "-c", "user.email=a@example.org", "-c", "commit.gpgsign=false", "commit", "--quiet", "--allow-empty", "-m", "A", in: root)
    // A tag of the same name does not change it.
    try git("tag", "feature", in: root)
    #expect(Starter(root: root).branch == "feature")
    try git("update-ref", "refs/remotes/origin/master", "HEAD", in: root)
    #expect(Starter(root: root).branch == "master")
    try git("update-ref", "refs/remotes/origin/main", "HEAD", in: root)
    #expect(Starter(root: root).branch == "main")
    // Not one that is gone.
    try git("symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/gone", in: root)
    #expect(Starter(root: root).branch == "main")
    try git("symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/master", in: root)
    #expect(Starter(root: root).branch == "master")
    _ = try Starter(root: root).create()
    #expect(try text(root.appendingPathComponent(Starter.workflowFile)) == Starter.workflow(branch: "master", buildsTargets: false))
}

/// A symbolic link could lead to another project.
@Test func filesBehindSymbolicLinks() throws {
    let root = try directory(["elsewhere/.keep": "", "project/Docs.docc/Docs.md": ""])
    let project = root.appendingPathComponent("project")
    try git("init", "--quiet", in: project)
    try git("remote", "add", "origin", "https://github.com/Acme/Kit", in: project)
    try FileManager.default.createSymbolicLink(atPath: project.appendingPathComponent(".github").path, withDestinationPath: "../elsewhere")
    #expect(try Starter(root: project).create() == [".gitignore", "doxie.yml"])
    #expect(try files(in: root.appendingPathComponent("elsewhere")) == [".keep"])

    // Not even to another directory of the repository, because GitHub would not find the workflow.
    for link in [".github", ".github/workflows"] {
        let inside = try directory(["Docs.docc/Docs.md": "", "other/.keep": "", ".github/.keep": ""])
        try git("init", "--quiet", in: inside)
        try git("remote", "add", "origin", "https://github.com/Acme/Kit", in: inside)
        if link == ".github" { try FileManager.default.removeItem(at: inside.appendingPathComponent(".github")) }
        try FileManager.default.createSymbolicLink(atPath: inside.appendingPathComponent(link).path, withDestinationPath: link == ".github" ? "other" : "../other")
        #expect(try Starter(root: inside).create() == [".gitignore", "doxie.yml"], "\(link)")
        #expect(try files(in: inside.appendingPathComponent("other")) == [".keep"], "\(link)")
    }
}

/// The workflow is optional, so a problem with it does not stop the rest.
@Test func placesWhereNoWorkflowFits() throws {
    // But a doxie.yml that leads nowhere stops everything, before any change.
    let nowhere = try directory(["Docs.docc/Docs.md": ""])
    try git("init", "--quiet", in: nowhere)
    try git("remote", "add", "origin", "https://github.com/Acme/Kit", in: nowhere)
    try FileManager.default.createSymbolicLink(atPath: nowhere.appendingPathComponent("doxie.yml").path, withDestinationPath: "gone.yml")
    #expect(throws: (any Error).self) { try Starter(root: nowhere).create() }
    #expect(try FileManager.default.contentsOfDirectory(atPath: nowhere.path).sorted() == [".git", "Docs.docc", "doxie.yml"])

    for file in [".github", ".github/workflows"] {
        let root = try directory(["Docs.docc/Docs.md": "", file: "a file"])
        try git("init", "--quiet", in: root)
        try git("remote", "add", "origin", "https://github.com/Acme/Kit", in: root)
        #expect(try Starter(root: root).create() == [".gitignore", "doxie.yml"], "\(file)")
    }

    // Or a branch whose name GitHub would read as an expression.
    let expression = try directory(["Docs.docc/Docs.md": ""])
    try git("init", "--quiet", "--initial-branch=a-${{b}}", in: expression)
    try git("remote", "add", "origin", "https://github.com/Acme/Kit", in: expression)
    var warnings: [String] = []
    #expect(try Starter(root: expression).create { warnings.append($0) } == [".gitignore", "doxie.yml"])
    #expect(warnings == ["there is no workflow for GitHub Pages, because the name of the branch 'a-${{b}}' contains '${{'"])

    // Or a directory that cannot be changed. Unless the tests run as root, who can change anything.
    let locked = try directory(["Docs.docc/Docs.md": "", ".github/workflows/tests.yml": "on: push\n"])
    try git("init", "--quiet", in: locked)
    try git("remote", "add", "origin", "https://github.com/Acme/Kit", in: locked)
    let workflows = locked.appendingPathComponent(".github/workflows").path
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: workflows)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: workflows) }
    if !FileManager.default.isWritableFile(atPath: workflows) {
        warnings = []
        #expect(try Starter(root: locked).create { warnings.append($0) } == [".gitignore", "doxie.yml"])
        #expect(warnings.count == 1 && warnings[0].hasPrefix("there is no workflow for GitHub Pages, because \(Starter.workflowFile) could not be written"))
    }

    // A workflow that cannot be read could publish on GitHub Pages.
    let root = try directory(["Docs.docc/Docs.md": "", ".github/workflows/secret.yml": "jobs: {}\n"])
    try git("init", "--quiet", in: root)
    try git("remote", "add", "origin", "https://github.com/Acme/Kit", in: root)
    let secret = root.appendingPathComponent(".github/workflows/secret.yml").path
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: secret)
    // Unless the tests run as root, who can read anything.
    if !FileManager.default.isReadableFile(atPath: secret) {
        #expect(Starter(root: root).pagesWorkflow() == ".github/workflows/secret.yml")
        #expect(try Starter(root: root).create() == [".gitignore", "doxie.yml"])
    }

    // The guide too, and then nothing changes.
    let empty = try directory(["elsewhere/.keep": "", "project/.gitignore": "a\n"])
    try git("init", "--quiet", in: empty.appendingPathComponent("project"))
    try FileManager.default.createSymbolicLink(atPath: empty.appendingPathComponent("project/Docs").path, withDestinationPath: "../elsewhere")
    #expect(throws: (any Error).self) { try Starter(root: empty.appendingPathComponent("project")).create() }
    #expect(try files(in: empty.appendingPathComponent("elsewhere")) == [".keep"])
    #expect(try FileManager.default.contentsOfDirectory(atPath: empty.appendingPathComponent("project").path).sorted() == [".git", ".gitignore", "Docs"])
    #expect(try text(empty.appendingPathComponent("project/.gitignore")) == "a\n")

    // A .gitignore elsewhere is fine, as long as nothing has to be added.
    let shared = try directory(["elsewhere/ignore": "a\n", "project/Docs.docc/Docs.md": ""])
    try FileManager.default.createSymbolicLink(atPath: shared.appendingPathComponent("project/.gitignore").path, withDestinationPath: "../elsewhere/ignore")
    #expect(try Starter(root: shared.appendingPathComponent("project")).create() == ["doxie.yml"])
    try git("init", "--quiet", in: shared.appendingPathComponent("project"))
    try FileManager.default.removeItem(at: shared.appendingPathComponent("project/doxie.yml"))
    #expect(throws: (any Error).self) { try Starter(root: shared.appendingPathComponent("project")).create() }
    #expect(try text(shared.appendingPathComponent("elsewhere/ignore")) == "a\n")
}

@Test func linkToTheSettings() throws {
    let yaml = Starter.yaml(name: "A", siteURL: nil, sources: [.catalog("A.docc")])
    #expect(yaml.hasPrefix("# All settings: \(Starter.settingsURL)\n"))
    // The article is in the documentation of DoxieDocs.
    let catalog = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../Docs/DoxieDocs.docc").standardized
    let articles = try FileManager.default.contentsOfDirectory(atPath: catalog.path).map { $0.lowercased() }
    #expect(articles.contains(URL(string: Starter.settingsURL)!.lastPathComponent + ".md"))
    #expect(articles.contains(URL(string: Starter.publishingURL)!.lastPathComponent + ".md"))
    // It shows the doxie.yml of DoxieDocs too.
    let article = try text(catalog.appendingPathComponent("BuildingAWebsite.md"))
    #expect(article.contains("@Snippet(path: \"./doxie.yml\")"))
    let text = try article + text(catalog.appendingPathComponent("../../doxie.yml").standardized)
    for key in ["site_name", "site_url", "docs", "modules", "link_format", "directory_urls", "search", "theme", "extra_css", "book"] {
        #expect(text.contains("`\(key)") || text.contains("\n\(key):"), "\(key)")
    }
}

@Test func addressesOnGitHubPages() {
    #expect(Starter.pagesURL("Acme/Kit") == "https://acme.github.io/Kit")
    #expect(Starter.pagesURL("Acme/Acme.github.io") == "https://acme.github.io")
}
