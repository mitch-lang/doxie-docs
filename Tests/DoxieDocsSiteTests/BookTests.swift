import DoxieDocsCore
@testable import DoxieDocsSite
import Foundation
import Testing
#if canImport(PDFKit)
import PDFKit
#endif

// These tests build documentation with the installed DocC. Pandoc and Mermaid's tool are scripts that do what the real ones
// do with the files, except in the tests at the end, which need the real ones.

private func svg(_ color: String) -> String { "<svg xmlns='http://www.w3.org/2000/svg' width='10' height='10'><rect width='10' height='10' fill='\(color)'/></svg>" }

/// Three articles, one with a diagram and a picture in light and dark.
private func guide(_ files: [String: String] = [:]) -> [String: String] {
    [
        "Guide.docc/Guide.md": """
        # The Guide

        @Metadata {
           @TechnologyRoot
        }

        All about books.

        ## Overview

        ![A picture](picture)

        ```mermaid
        graph LR
          a --> b
        ```

        ## Topics

        - <doc:Middle>
        """,
        "Guide.docc/Middle.md": "# Middle & more\n\nThe middle.\n\n## A heading\n\nSee <doc:Deep#Größe-C++> and <doc:Guide>.\n\n## Topics\n\n- <doc:Deep>\n",
        "Guide.docc/Deep.md": "# Deep\n\nFar down.\n\n## Größe C++\n\nBack to <doc:Middle#A-heading>.\n\n```swift\nlet a =\t1 // one\n```\n",
        "Guide.docc/picture.svg": svg("white"), "Guide.docc/picture~dark.svg": svg("black"),
    ].merging(files) { $1 }
}

/// Writes `<name>-<number>.png` for each diagram in Markdown, as Mermaid's tool does, with the theme inside. For a diagram on
/// its own, it writes the picture with the theme and the diagram inside.
private let mmdc = #"""
while [ $# -gt 0 ]; do
  case "$1" in --output) output="$2"; shift;; --theme) theme="$2"; shift;; --input) input="$2"; shift;; esac
  shift
done
case "$input" in *.mmd) { echo "$theme"; cat "$input"; } > "$output"; exit;; esac
count=$(grep -c '^```mermaid' "$input")
number=1
while [ $number -le $count ]; do echo "$theme" > "${output%.md}-$number.png"; number=$((number + 1)); done
"""#

private func buildBook(
    _ root: URL, _ yaml: String = "docs:\n  - catalog: Guide.docc\n", options: SiteBuilder.BookOptions = .init(), path: String? = nil,
    strict: Bool = true
) throws -> SiteBuilder.Outcome {
    // Tests in a container run as root.
    try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: The <Book>\n" + yaml))
        .buildBook(to: root.appendingPathComponent("book"), strict: strict, options: options, path: path ?? tools(["mmdc": mmdc]), isRoot: false)
}

/// The links inside the book that lead nowhere.
private func brokenLinks(in markdown: String) -> [String] {
    let ids = Set(markdown.matches(of: /\{#([^}]+)\}/).map { String($0.1) })
    return markdown.matches(of: /\]\(#([^)]+)\)/).map { String($0.1) }.filter { !ids.contains($0) }
}

@Test func bookOfArticles() throws {
    let root = try directory(guide())
    let outcome = try buildBook(root)
    #expect(outcome.errors + outcome.warnings == [])
    #expect(outcome.pages == 3)

    let book = root.appendingPathComponent("book")
    #expect(try files(in: book) == [
        ".doxiedocs", "book.md", "book.css", "book.lua", "images/Guide/picture.svg", "images/Guide/picture~dark.svg",
        "diagrams/diagram-1.png", "diagrams/diagram-1-dark.png",
    ])
    #expect(try text(book.appendingPathComponent("diagrams/diagram-1.png")) == "default\n")
    #expect(try text(book.appendingPathComponent("diagrams/diagram-1-dark.png")) == "dark\n")
    #expect(try text(book.appendingPathComponent("book.css")).contains("@media (prefers-color-scheme: dark)"))

    let markdown = try text(book.appendingPathComponent("book.md"))
    #expect(markdown.hasPrefix("---\ntitle: \"The \\\\<Book>\"\nlang: en\ncss: book.css\nlinkcolor: \"#1a5fb4\"\nheader-includes: |\n  ```{=typst}\n  #show table.cell: set par(justify: false)\n  #show figure.where(kind: table): set block(breakable: true)\n  #show raw.line: it => if it.text.contains(regex(\"\\S{40,}\")) { show regex(\"\\S\"): c => box(c.text); it } else { it }\n  ```\n---\n\n# The Guide {#guide}\n"))
    // The order of the topic groups.
    #expect(markdown.matches(of: /\n# (.+) \{#/).map(\.1) == ["The Guide", "Middle \\& more", "Deep"])
    #expect(brokenLinks(in: markdown) == [])
    #expect(markdown.contains("See [Größe C++](#guide-deep--gr-e-c) and [The Guide](#guide)."))
    #expect(markdown.contains("## Größe C++ {#guide-deep--gr-e-c}"))
    #expect(markdown.contains(#"![A picture](images/Guide/picture.svg){.light-only}`<img src="images/Guide/picture~dark.svg" alt="A picture" class="dark-only" />`{=html}"#))
    #expect(markdown.contains("![Diagram](diagrams/diagram-1.png){.light-only}"))
}

@Test func linksToTheWebsite() throws {
    let root = try directory(guide(["Guide.docc/Deep.md": "# Deep\n\nFar down.\n\n## Größe C++\n\nBack to <doc:Middle#A-heading>.\n\n@Metadata {\n  @PageKind(sampleCode)\n}\n"]))
    // An article that is not in a topic group still gets a chapter, at the end.
    try write("# Loose\n\nNowhere.\n", to: root.appendingPathComponent("Guide.docc/Loose.md"))
    let outcome = try buildBook(root, "site_url: https://example.org/guide\ndocs:\n  - catalog: Guide.docc\n")
    #expect(outcome.errors + outcome.warnings == [])
    let markdown = try text(root.appendingPathComponent("book/book.md"))
    #expect(markdown.contains("identifier: \"https://example.org/guide/\"\n"))
    #expect(markdown.matches(of: /\n# (.+) \{#/).map(\.1) == ["The Guide", "Middle \\& more", "Deep", "Loose"])
}

/// The next build would read the Markdown of a book in a catalog, or in an archive.
@Test(arguments: ["Guide.docc/book", "Sources/Kit/Kit.docc/book", "Guide.doccarchive/book"])
func booksOutsideTheDocumentation(output: String) throws {
    let root = try directory(guide([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [.target(name: \"Kit\")])\n",
        "Sources/Kit/Kit.swift": "public struct Box {}\n", "Sources/Kit/Kit.docc/Kit.md": "# ``Kit``\n\nKit.\n",
    ]))
    let yaml = "site_name: S\ndocs:\n  - catalog: Guide.docc\n  - target: Kit\n  - archive: Guide.doccarchive\n"
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: yaml))
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: root.appendingPathComponent(output), strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    #expect("\(try #require(error))".contains("dxd reads the files in"))
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(output).path))
}

/// A target finds its catalog anywhere in its directory, also in an earlier book.
@Test func booksDoNotReplaceCatalogs() throws {
    let root = try directory(guide([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [.target(name: \"Kit\")])\n",
        "Sources/Kit/Kit.swift": "public struct Box {}\n",
        "Sources/Kit/book/.doxiedocs": "dxd created this directory, and replaces it with each build.\n",
        "Sources/Kit/book/Kit.docc/Kit.md": "# ``Kit``\n\nKit.\n",
    ]))
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n  - target: Kit\n"))
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: root.appendingPathComponent("Sources/Kit/book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    #expect("\(try #require(error))".contains("would delete"))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources/Kit/book/Kit.docc/Kit.md").path))
}

/// A build reads the file of a snippet, and then would delete it with the book of before.
@Test func booksDoNotReplaceSnippets() throws {
    let root = try directory(guide([
        "Guide.docc/Shown.md": "# Shown\n\n@Snippet(path: \"book/example.swift\")\n",
        "book/.doxiedocs": "dxd created this directory, and replaces it with each build.\n",
        "book/example.swift": "let a = 1\n",
    ]))
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n  - catalog: Guide.docc\n"))
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: root.appendingPathComponent("book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    #expect("\(try #require(error))".contains("would delete \(root.appendingPathComponent("book/example.swift").path)"))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("book/example.swift").path))
}

/// The code of a target can be in an earlier book, if that is in the directory of the target.
@Test func booksDoNotReplaceCode() throws {
    let root = try directory(guide([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [.target(name: \"Kit\")])\n",
        "Sources/Kit/Kit.swift": "public struct Box {}\n",
        "Sources/Kit/book/.doxiedocs": "dxd created this directory, and replaces it with each build.\n",
        "Sources/Kit/book/files/Example.swift": "public let example = 1\n",
    ]))
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n  - target: Kit\n  - catalog: Guide.docc\n"))
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: root.appendingPathComponent("Sources/Kit/book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    #expect("\(try #require(error))".contains("would delete \(root.appendingPathComponent("Sources/Kit/book/files/Example.swift").path)"))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources/Kit/book/files/Example.swift").path))
}

/// A symbolic link in an earlier book would lead nowhere without it.
@Test func booksDoNotReplaceLinksToInputs() throws {
    let root = try directory(guide([
        "Docs/cover.png": "PNG",
        "book/.doxiedocs": "dxd created this directory, and replaces it with each build.\n",
    ]))
    try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("book/art.png").path, withDestinationPath: "../Docs/cover.png")
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\nbook:\n  cover: book/art.png\ndocs:\n  - catalog: Guide.docc\n"))
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: root.appendingPathComponent("book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    #expect("\(try #require(error))".contains("would delete \(root.appendingPathComponent("book/art.png").path)"))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("book/art.png").path))
}

/// DocC follows a symbolic link in a catalog, which can lead into an earlier book.
@Test func booksDoNotReplaceLinksInCatalogs() throws {
    let root = try directory(guide([
        "book/.doxiedocs": "dxd created this directory, and replaces it with each build.\n",
        "book/Chapter.md": "# Chapter\n\nThe only copy.\n",
    ]))
    try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("Guide.docc/Chapter.md").path, withDestinationPath: "../book/Chapter.md")
    let error = #expect(throws: (any Error).self) { try buildBook(root, path: tools([:]), strict: false) }
    #expect("\(try #require(error))".contains(/would delete \S*\/Guide\.docc\/Chapter\.md;/))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("book/Chapter.md").path))
}

/// SwiftPM copies or processes the resources of a target, which can be in an earlier book in its directory, also where the
/// documentation does not need the package.
@Test(arguments: [true, false]) func booksDoNotReplaceResources(documentsTarget: Bool) throws {
    let root = try directory(guide([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [.target(name: \"Kit\", resources: [.copy(\"book/data.json\")])])\n",
        "Sources/Kit/Kit.swift": "public struct Box {}\n",
        "Sources/Kit/book/.doxiedocs": "dxd created this directory, and replaces it with each build.\n",
        "Sources/Kit/book/data.json": "{}\n",
    ]))
    let documented = documentsTarget ? "  - target: Kit\n" : ""
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n\(documented)  - catalog: Guide.docc\n"))
    #expect(builder.needsPackage == documentsTarget)
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: root.appendingPathComponent("Sources/Kit/book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    #expect("\(try #require(error))".contains(/would delete \S*\/Sources\/Kit\/book\/data\.json;/))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources/Kit/book/data.json").path))
}

/// SwiftPM takes the files in a directory of resources, which the next build would read: the whole directory that a target copies,
/// or each file of one that it processes, also of a target that is the whole package.
@Test(arguments: ["copy", "process"], ["Sources/Kit", "."]) func booksOutsideResources(rule: String, target: String) throws {
    let manifest = "let package = Package(name: \"P\", targets: [.target(name: \"Kit\", path: \"\(target)\", sources: [\"Kit.swift\"], resources: [.\(rule)(\"Assets/Images\")])])"
    let root = try directory(guide([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\n\(manifest)\n",
        "\(target)/Kit.swift": "public struct Box {}\n",
        "\(target)/Assets/Images/Logos/logo.txt": "Logo\n",
    ]))
    // A target that is the whole package has the catalog itself.
    let catalog = target == "." ? "" : "  - catalog: Guide.docc\n"
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n  - target: Kit\n" + catalog))
    let output = root.appendingPathComponent(target).appendingPathComponent("Assets/Images/book")
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: output, strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    let message = "\(try #require(error))"
    if target == "." {
        #expect(message.contains(/SwiftPM builds the files in \S*\/Assets\/Images into the package, so dxd cannot write/))
    } else {
        #expect(message.contains(/dxd reads the files in \S*\/Sources\/Kit, so it cannot write/))
    }
    #expect(!FileManager.default.fileExists(atPath: output.path))
    // Next to the resources is fine, where they are not in the directory of a target.
    if target == "." {
        let outcome = try builder.buildBook(to: root.appendingPathComponent("Assets/book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
        #expect(outcome.errors == [])
        #expect(outcome.pages > 0)
    }
}

/// SwiftPM leaves out what a target excludes from a directory that it processes, but copies all of one that it copies. It builds
/// them into the package, also where the documentation does not need it.
@Test(arguments: ["copy", "process"], [true, false]) func booksInExcludedResources(rule: String, documentsTarget: Bool) throws {
    let target = ".target(name: \"Kit\", exclude: [\"Assets/book\"], resources: [.\(rule)(\"Assets\")])"
    let root = try directory(guide([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [\(target)])\n",
        "Sources/Kit/Kit.swift": "public struct Box {}\n",
        "Sources/Kit/Assets/logo.txt": "Logo\n",
    ]))
    let documented = documentsTarget ? "  - target: Kit\n" : ""
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n\(documented)  - catalog: Guide.docc\n"))
    #expect(builder.needsPackage == documentsTarget)
    let output = root.appendingPathComponent("Sources/Kit/Assets/book")
    if rule == "process" {
        #expect(try builder.buildBook(to: output, strict: false, options: .init(), path: tools([:]), isRoot: false).errors == [])
        #expect(FileManager.default.fileExists(atPath: output.appendingPathComponent("book.md").path))
    } else {
        let error = #expect(throws: (any Error).self) {
            try builder.buildBook(to: output, strict: false, options: .init(), path: tools([:]), isRoot: false)
        }
        #expect("\(try #require(error))".contains(/SwiftPM builds the files in \S*\/Sources\/Kit\/Assets into the package, so dxd cannot write/))
    }
}

/// A symbolic link in a directory that a target excludes can lead to one that it does not.
@Test(arguments: [true, false]) func booksThroughLinksInExcludedDirectories(documentsTarget: Bool) throws {
    let target = ".target(name: \"Kit\", exclude: [\"Excluded\"], resources: [.process(\"Assets\")])"
    let root = try directory(guide([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [\(target)])\n",
        "Sources/Kit/Kit.swift": "public struct Box {}\n",
        "Sources/Kit/Assets/logo.txt": "Logo\n",
        "Sources/Kit/Excluded/notes.txt": "Notes\n",
    ]))
    try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("Sources/Kit/Excluded/link").path, withDestinationPath: "../Assets")
    let documented = documentsTarget ? "  - target: Kit\n" : ""
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n\(documented)  - catalog: Guide.docc\n"))
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: root.appendingPathComponent("Sources/Kit/Excluded/link/book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    let message = "\(try #require(error))"
    if documentsTarget {
        #expect(message.contains(/dxd reads the files in \S*\/Sources\/Kit, so it cannot write/))
    } else {
        #expect(message.contains(/SwiftPM builds the files in \S*\/Sources\/Kit\/Assets into the package/))
    }
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources/Kit/Assets/book").path))
}

/// dxd replaces a symbolic link with a directory, where the link is, which can be in resources that the place it leads to is not.
@Test(arguments: [true, false]) func booksInPlaceOfLinksToExcludedDirectories(documentsTarget: Bool) throws {
    let target = ".target(name: \"Kit\", exclude: [\"Excluded\"], resources: [.process(\"Assets\")])"
    let root = try directory(guide([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [\(target)])\n",
        "Sources/Kit/Kit.swift": "public struct Box {}\n",
        "Sources/Kit/Assets/logo.txt": "Logo\n",
        "Sources/Kit/Excluded/notes.txt": "Notes\n",
    ]))
    try FileManager.default.createDirectory(at: root.appendingPathComponent("Sources/Kit/Excluded/empty"), withIntermediateDirectories: false)
    try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("Sources/Kit/Assets/book").path, withDestinationPath: "../Excluded/empty")
    let documented = documentsTarget ? "  - target: Kit\n" : ""
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n\(documented)  - catalog: Guide.docc\n"))
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: root.appendingPathComponent("Sources/Kit/Assets/book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    let message = "\(try #require(error))"
    if documentsTarget {
        #expect(message.contains(/dxd reads the files in \S*\/Sources\/Kit, so it cannot write/))
    } else {
        #expect(message.contains(/SwiftPM builds the files in \S*\/Sources\/Kit\/Assets into the package/))
    }
    #expect(root.appendingPathComponent("Sources/Kit/Assets/book").isSymbolicLink)
}

/// Without the resources of the package, dxd cannot tell whether an output in it is one of them.
@Test func booksInPackagesThatSwiftPMCannotRead() throws {
    let root = try directory(guide(["Package.swift": "// swift-tools-version: 6.0\nThis is not Swift.\n"]))
    let error = #expect(throws: (any Error).self) { try buildBook(root) }
    #expect("\(try #require(error))".contains(/dxd cannot tell whether \S*\/book is in the resources of a target, as SwiftPM cannot read Package.swift/))
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("book").path))
    // Outside the package, it cannot be.
    let outside = try directory(["notes.txt": "Notes\n"]).appendingPathComponent("book")
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n  - catalog: Guide.docc\n"))
    #expect(try builder.buildBook(to: outside, strict: true, options: .init(), path: tools(["mmdc": mmdc]), isRoot: false).pages == 3)
}

/// A book is new in dxd 0.3, so an output with a marker from before, which does not list what dxd wrote, is a website, to which
/// somebody may have added files.
@Test func booksDoNotReplaceOutputsFromBefore() throws {
    let root = try directory(guide(["book/.doxiedocs": "dxd created this directory, and replaces it with each build.\n", "book/notes.txt": "Notes\n"]))
    let error = #expect(throws: (any Error).self) { try buildBook(root) }
    #expect("\(try #require(error))".contains("book is from a dxd before 0.3, which did not list the files that it wrote"))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("book/notes.txt").path))
    // A website replaces it, as before.
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n  - catalog: Guide.docc\n"))
    #expect(try builder.build(to: root.appendingPathComponent("book"), strict: false).pages == 3)
}

/// SwiftPM finds the only target of a kind also right in `Sources`, without a directory of its own.
@Test func booksInResourcesOfALoneTarget() throws {
    let root = try directory(guide([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [.target(name: \"Kit\", resources: [.copy(\"Assets\")])])\n",
        "Sources/Kit.swift": "public struct Box {}\n",
        "Sources/Assets/logo.txt": "Logo\n",
    ]))
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n  - catalog: Guide.docc\n"))
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: root.appendingPathComponent("Sources/Assets/book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    #expect("\(try #require(error))".contains(/SwiftPM builds the files in \S*\/Sources\/Assets into the package, so dxd cannot write/))
}

/// dxd would replace a symbolic link that leads to the output with a directory, where the link is.
@Test func booksOutsideTargetsThroughLinks() throws {
    let root = try directory(guide([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [.target(name: \"Kit\")])\n",
        "Sources/Kit/Kit.swift": "public struct Box {}\n",
        "elsewhere/.keep": "",
    ]))
    try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("Sources/Kit/book").path, withDestinationPath: "../../elsewhere")
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n  - target: Kit\n  - catalog: Guide.docc\n"))
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: root.appendingPathComponent("Sources/Kit/book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    #expect("\(try #require(error))".contains(/dxd reads the files in \S*\/Sources\/Kit, so it cannot write/))
    #expect(root.appendingPathComponent("Sources/Kit/book").isSymbolicLink)
}

/// dxd does not delete what somebody put in an earlier book, also when the build does not need the package that it belongs to.
@Test func booksKeepWhatSomebodyAdded() throws {
    let root = try directory(guide([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [.target(name: \"Kit\")])\n",
        "Sources/Kit/Kit.swift": "public struct Box {}\n",
    ]))
    let book = root.appendingPathComponent("Sources/Kit/book")
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n  - catalog: Guide.docc\n"))
    func build() throws -> SiteBuilder.Outcome { try builder.buildBook(to: book, strict: false, options: .init(), path: tools([:]), isRoot: false) }
    #expect(try build().errors == [])
    let marker = try text(book.appendingPathComponent(".doxiedocs"))
    let list = try #require(marker.range(of: "\nThe files that it wrote:\n"))
    let written = try JSONDecoder().decode([String].self, from: Data(marker[list.upperBound...].utf8))
    #expect(Set(["book.css", "book.lua", "book.md"]).isSubset(of: written) && !written.contains(".doxiedocs"))
    try write("public let example = 1\n", to: book.appendingPathComponent("Example.swift"))
    let error = #expect(throws: (any Error).self) { try build() }
    #expect("\(try #require(error))".contains(/dxd did not write \S*\/Sources\/Kit\/book\/Example\.swift, which it would delete/))
    #expect(FileManager.default.fileExists(atPath: book.appendingPathComponent("Example.swift").path))
    // What dxd wrote can change.
    try FileManager.default.removeItem(at: book.appendingPathComponent("Example.swift"))
    try write("Changed.\n", to: book.appendingPathComponent("book.md"))
    #expect(try build().errors == [])
    #expect(try text(book.appendingPathComponent("book.md")) != "Changed.\n")
    // Finder adds a file to a folder that somebody opens in it, but somebody can also add a folder with that name.
    try write("x", to: book.appendingPathComponent(".DS_Store"))
    #expect(try build().errors == [])
    try write("x", to: book.appendingPathComponent(".DS_Store/kept.txt"))
    let kept = #expect(throws: (any Error).self) { try build() }
    #expect("\(try #require(kept))".contains(/dxd did not write \S*\/book\/\.DS_Store\/kept\.txt/))
}

/// SwiftPM does not read a directory that the target excludes.
@Test func booksInExcludedDirectories() throws {
    let manifest = "let package = Package(name: \"P\", targets: [.target(name: \"Kit\", exclude: [\"book\"])])"
    let root = try directory(guide([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\n\(manifest)\n",
        "Sources/Kit/Kit.swift": "public struct Box {}\n",
    ]))
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n  - target: Kit\n  - catalog: Guide.docc\n"))
    let outcome = try builder.buildBook(to: root.appendingPathComponent("Sources/Kit/book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
    #expect(outcome.errors == [])
    #expect(outcome.pages > 0)
}

/// Pandoc names code blocks and their lines in an EPUB, which a chapter must not take.
@Test func namesOfCodeInAnEPUB() throws {
    let pages = ["/documentation/cb1", "/documentation/cbx"]
    let configuration = try Configuration(yaml: "site_name: S\ndocs:\n  - catalog: Guide.docc\n")
    let index = BookIndex(chapters: pages, pages: pages, configuration: configuration, root: URL(fileURLWithPath: "/project"), drawsDiagrams: false)
    #expect(index.heading(on: "/documentation/cb1", anchor: nil) == "pcb1")
    #expect(index.heading(on: "/documentation/cbx", anchor: nil) == "cbx")
}

/// Whether the disk of temporary files ignores case, as a Mac's usually does.
private let ignoresCase = FileManager.default.fileExists(atPath: FileManager.default.temporaryDirectory.path.uppercased())

/// A name in another case can lead into an earlier book.
@Test(.enabled(if: ignoresCase)) func booksDoNotReplaceInputsInAnotherCase() throws {
    let root = try directory(guide([
        "book/.doxiedocs": "dxd created this directory, and replaces it with each build.\n",
        "book/art.png": "PNG",
    ]))
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\nbook:\n  cover: Book/art.png\ndocs:\n  - catalog: Guide.docc\n"))
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: root.appendingPathComponent("book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    #expect("\(try #require(error))".contains("would delete \(root.appendingPathComponent("Book/art.png").path)"))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("book/art.png").path))
}

/// A symbolic link on the way to an input can lead through an earlier book to somewhere else.
@Test func booksDoNotReplaceLinksOnTheWay() throws {
    let root = try directory(guide([
        "Docs/original.png": "PNG",
        "book/.doxiedocs": "dxd created this directory, and replaces it with each build.\n",
    ]))
    try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("book/art.png").path, withDestinationPath: "../Docs/original.png")
    try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("Docs/cover.png").path, withDestinationPath: "../book/art.png")
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\nbook:\n  cover: Docs/cover.png\ndocs:\n  - catalog: Guide.docc\n"))
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: root.appendingPathComponent("book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    #expect("\(try #require(error))".contains("would delete \(root.appendingPathComponent("Docs/cover.png").path)"))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("book/art.png").path))
}

/// The manifest of the package can be a symbolic link too, also if the build does not need the package.
@Test(arguments: ["  - target: Kit\n", ""]) func booksDoNotReplaceTheManifest(target: String) throws {
    let root = try directory(guide([
        "book/.doxiedocs": "dxd created this directory, and replaces it with each build.\n",
        "book/Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [.target(name: \"Kit\")])\n",
        "Sources/Kit/Kit.swift": "public struct Box {}\n",
    ]))
    try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("Package.swift").path, withDestinationPath: "book/Package.swift")
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n\(target)  - catalog: Guide.docc\n"))
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: root.appendingPathComponent("book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    #expect("\(try #require(error))".contains("would delete \(root.appendingPathComponent("Package.swift").path)"))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("book/Package.swift").path))
}

/// The website writes some files itself, as its settings say.
@Test func filesThatTheWebsiteWrites() throws {
    let root = try directory(["theme/custom.css": "", "theme/other.css": "", "styles/more.css": "", "styles/folder.css/a.css": ""])
    func index(_ yaml: String) throws -> BookIndex {
        let configuration = try Configuration(yaml: "site_name: S\ndocs:\n  - catalog: Guide.docc\n" + yaml)
        return BookIndex(chapters: [], pages: [], configuration: configuration, root: root, drawsDiagrams: false)
    }
    let styled = try index("extra_css: [theme/custom.css, styles/more.css, \(root.path)/theme/other.css]\ntheme:\n  custom_dir: theme\n")
    #expect(styled.isWrittenBySite("assets/more.css"))
    // The website is not built with a style sheet that is missing, or a directory.
    #expect(try !index("extra_css: [styles/more.css, styles/missing.css]\n").isWrittenBySite("assets/more.css"))
    #expect(try !index("extra_css: [styles/folder.css]\n").isWrittenBySite("assets/folder.css"))
    // Files of the theme, which stay where they are in it.
    #expect(!styled.isWrittenBySite("assets/custom.css"))
    #expect(!styled.isWrittenBySite("assets/other.css"))
    #expect(styled.isWrittenBySite("pagefind/pagefind.js"))
    #expect(try !index("search: false\n").isWrittenBySite("pagefind/pagefind.js"))
}

/// dxd reads the files of an archive, which can be symbolic links into an earlier book.
@Test func booksDoNotReplaceLinksInArchives() throws {
    let root = try directory(guide(["book/.doxiedocs": "dxd created this directory, and replaces it with each build.\n"]))
    try run(doccCommand() + ["convert", "Guide.docc", "--output-dir", "Guide.doccarchive"], in: root, log: .standardError)
    let index = root.appendingPathComponent("Guide.doccarchive/index/index.json")
    try FileManager.default.moveItem(at: index, to: root.appendingPathComponent("book/index.json"))
    try FileManager.default.createSymbolicLink(atPath: index.path, withDestinationPath: "../../book/index.json")
    let error = #expect(throws: (any Error).self) { try buildBook(root, "docs:\n  - archive: Guide.doccarchive\n", path: tools([:]), strict: false) }
    #expect("\(try #require(error))".contains(/would delete \S*\/Guide\.doccarchive\/index\/index\.json;/))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("book/index.json").path))
}

/// The configuration can be a symbolic link too.
@Test func booksDoNotReplaceTheConfiguration() throws {
    let root = try directory(guide([
        "book/.doxiedocs": "dxd created this directory, and replaces it with each build.\n",
        "book/doxie.yml": "site_name: S\ndocs:\n  - catalog: Guide.docc\n",
    ]))
    let configuration = root.appendingPathComponent("doxie.yml")
    try FileManager.default.createSymbolicLink(atPath: configuration.path, withDestinationPath: "book/doxie.yml")
    let builder = SiteBuilder(root: root, configuration: try Configuration(contentsOf: configuration), configurationFile: configuration)
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: root.appendingPathComponent("book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    #expect("\(try #require(error))".contains("would delete \(configuration.path)"))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("book/doxie.yml").path))
}

/// The theme of the website can have files that an article links to.
@Test func linksToFilesOfTheTheme() throws {
    let root = try guideWithoutDiagrams([
        "Guide.docc/Files.md": "# Files\n\nGet [the example](/downloads/example.zip), or [nothing](/downloads/missing.zip), or [a link](/linked.pdf).\n",
        "theme/downloads/example.zip": "ZIP",
        "Docs/linked.pdf": "PDF",
    ])
    // The website leaves out a symbolic link.
    try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("theme/linked.pdf").path, withDestinationPath: "../Docs/linked.pdf")
    let yaml = "site_url: https://example.org/kit\ntheme:\n  custom_dir: theme\ndocs:\n  - catalog: Guide.docc\n"
    let outcome = try buildBook(root, yaml, path: tools([:]), strict: false)
    #expect(outcome.warnings.filter { $0.contains("example.zip") } == [])
    #expect(outcome.warnings.contains { $0.contains("missing.zip") })
    #expect(outcome.warnings.contains { $0.contains("the website has no file linked.pdf") })
    let markdown = try text(root.appendingPathComponent("book/book.md"))
    #expect(markdown.contains("[the example](https://example.org/kit/downloads/example.zip)"))
}

/// Without a package, `@Snippet` finds code in all Swift files of a module, also in an earlier book.
@Test(arguments: ["modules:\n  Kit: Sources/Kit\n", ""])
func booksDoNotReplaceCodeOfModules(modules: String) throws {
    let root = try directory(guide([
        "Sources/Kit/Kit.swift": "public struct Box {}\n",
        "Sources/Kit/book/.doxiedocs": "dxd created this directory, and replaces it with each build.\n",
        "Sources/Kit/book/Example.swift": "public let example = 1\n",
    ]))
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\ndocs:\n  - catalog: Guide.docc\n" + modules))
    let error = #expect(throws: (any Error).self) {
        try builder.buildBook(to: root.appendingPathComponent("Sources/Kit/book"), strict: false, options: .init(), path: tools([:]), isRoot: false)
    }
    // Where the system resolves symbolic links in the path of the directory.
    #expect("\(try #require(error))".contains(/would delete \S*\/Sources\/Kit\/book\/Example\.swift;/))
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources/Kit/book/Example.swift").path))
}

/// A page can be in several topic groups, with other pages below it in each.
@Test func chaptersBelowARepeatedPage() throws {
    let root = try directory(guide(["Guide.docc/Loose.md": "# Loose\n\nNobody lists this.\n"]))
    try run(doccCommand() + ["convert", "Guide.docc", "--output-dir", "Guide.doccarchive"], in: root, log: .standardError)
    let index = root.appendingPathComponent("Guide.doccarchive/index/index.json")
    func node(_ name: String, _ children: [[String: Any]]? = nil) -> [String: Any] {
        ["path": "/documentation/guide" + (name.isEmpty ? "" : "/" + name), "title": name, "type": "article"].merging(children.map { ["children": $0] } ?? [:]) { $1 }
    }
    var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: index)) as? [String: Any])
    json["interfaceLanguages"] = ["swift": [node("", [node("middle"), node("middle", [node("loose"), node("deep")])])]]
    try JSONSerialization.data(withJSONObject: json).write(to: index)
    #expect(try buildBook(root, "docs:\n  - archive: Guide.doccarchive\n", path: tools([:]), strict: false).pages == 4)
    let markdown = try text(root.appendingPathComponent("book/book.md"))
    #expect(markdown.matches(of: /\n# (.+) \{#/).map(\.1) == ["The Guide", "Middle \\& more", "Loose", "Deep"])
}

/// DocC lists articles that no group lists in a group of its own. Pages that its index leaves out come at the end of the book,
/// after those of all documentation sets.
@Test func chaptersOfSeveralCatalogs() throws {
    let root = try directory(guide([
        "Guide.docc/Loose.md": "# Loose\n\nNobody lists this.\n",
        "Other.docc/Other.md": "# Other\n\n@Metadata {\n   @TechnologyRoot\n}\n\nMore.\n",
    ]))
    try run(doccCommand() + ["convert", "Guide.docc", "--output-dir", "Guide.doccarchive"], in: root, log: .standardError)
    let index = root.appendingPathComponent("Guide.doccarchive/index/index.json")
    func leaveOut(_ node: Any) -> Any? {
        if let list = node as? [Any] { return list.compactMap(leaveOut) }
        guard var object = node as? [String: Any] else { return node }
        if object["path"] as? String == "/documentation/guide/loose" { return nil }
        for (key, value) in object { object[key] = leaveOut(value) }
        return object
    }
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: index))
    try JSONSerialization.data(withJSONObject: leaveOut(json)!).write(to: index)
    #expect(try text(index).contains("/documentation/guide/loose") == false)

    #expect(try buildBook(root, "docs:\n  - archive: Guide.doccarchive\n  - catalog: Other.docc\n", path: tools([:]), strict: false).pages == 5)
    let markdown = try text(root.appendingPathComponent("book/book.md"))
    #expect(markdown.matches(of: /\n# (.+) \{#/).map(\.1) == ["The Guide", "Middle \\& more", "Deep", "Other", "Loose"])
}

@Test func withoutMermaidsTool() throws {
    let root = try directory(guide())
    let empty = try directory([:]).path
    let outcome = try buildBook(root, path: empty)
    #expect(outcome.pages == 0)
    #expect(outcome.warnings == ["the diagrams stay Mermaid code, because drawing them needs 'mmdc' from Mermaid's command-line tool, or 'npx' from Node.js"])
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("book").path))

    #expect(try buildBook(root, path: empty, strict: false).pages == 3)
    let markdown = try text(root.appendingPathComponent("book/book.md"))
    #expect(markdown.contains("```mermaid\ngraph LR\n  a --> b\n```"))
    #expect(try !files(in: root.appendingPathComponent("book")).contains { $0.hasPrefix("diagrams/") })
}

@Test func toolsForEPUBAndPDF() throws {
    let root = try directory(guide())
    let log = root.appendingPathComponent("pandoc.log").path
    let pandoc = #"""
    echo "$(basename "$0") $*" >> '\#(log)'
    for argument; do
      case "$argument" in
        --output=*) touch "${argument#--output=}";;
        --pdf-engine=typst) echo "typst: $(command -v typst)" >> '\#(log)';;
      esac
    done
    """#
    let path = try tools(["mmdc": mmdc, "pandoc": pandoc, "typst": "exit 1"])
    #expect(try buildBook(root, options: .init(epub: true, pdf: true), path: path).pages == 3)
    #expect(try files(in: root.appendingPathComponent("book")).isSuperset(of: ["book.epub", "book.pdf"]))
    #expect(try buildBook(root, options: .init(epub: true), path: path, strict: false).pages == 3)
    // With --strict, a warning from Pandoc, such as about a missing picture, fails the build too.
    #expect(try text(URL(fileURLWithPath: log)) == """
    pandoc book.md --from=markdown --toc --toc-depth=2 --columns=10000 --preserve-tabs --lua-filter=book.lua --fail-if-warnings --output=book.epub
    pandoc book.md --from=markdown --toc --toc-depth=2 --columns=10000 --preserve-tabs --lua-filter=book.lua --fail-if-warnings --pdf-engine=typst --output=book.pdf
    typst: \(path)/typst
    pandoc book.md --from=markdown --toc --toc-depth=2 --columns=10000 --preserve-tabs --lua-filter=book.lua --output=book.epub

    """)

    // A missing program stops the build before it starts.
    try FileManager.default.removeItem(at: root.appendingPathComponent("book"))
    let withoutTypst = try tools(["pandoc": pandoc])
    var error = #expect(throws: (any Error).self) { try buildBook(root, options: .init(pdf: true), path: withoutTypst) }
    #expect("\(try #require(error))".contains("PDF files need Typst"))
    #expect(try buildBook(root, options: .init(epub: true), path: withoutTypst + ":" + tools(["mmdc": mmdc])).pages == 3)
    error = #expect(throws: (any Error).self) { try buildBook(root, options: .init(epub: true), path: try tools(["mmdc": mmdc])) }
    #expect("\(try #require(error))".contains("EPUB and PDF files need Pandoc"))

    // A failure leaves the previous book.
    let failing = try tools(["mmdc": mmdc, "pandoc": "exit 1"])
    error = #expect(throws: (any Error).self) { try buildBook(root, options: .init(epub: true), path: failing) }
    #expect("\(try #require(error))" == "'pandoc book.md' failed; see its messages above")
    #expect(try files(in: root.appendingPathComponent("book")).contains("book.epub"))
}

/// The diagrams can come from somebody else, so the browser that draws them keeps its sandbox, which it cannot as root.
@Test func diagramsAsRoot() throws {
    let root = try directory(guide())
    let outcome = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: A\ndocs:\n  - catalog: Guide.docc\n"))
        .buildBook(to: root.appendingPathComponent("book"), strict: false, options: .init(), path: tools(["mmdc": mmdc]), isRoot: true)
    #expect(outcome.warnings == ["the diagrams stay Mermaid code, because the browser that draws them only runs as root without its sandbox; run dxd as another user"])
    #expect(try text(root.appendingPathComponent("book/book.md")).contains("```mermaid\ngraph LR"))
}

@Test func failedDiagrams() throws {
    let root = try directory(guide())
    let error = #expect(throws: (any Error).self) { try buildBook(root, path: tools(["mmdc": "true"])) }
    #expect("\(try #require(error))" == "Mermaid's command-line tool did not draw diagram 1 in the theme 'default'")
}

@Test func bookSettings() throws {
    let root = try directory(guide(["cover.PNG": "picture"]))
    let yaml = "book:\n  title: \"1. Book\"\n  author: A \"B\" C\n  cover: cover.PNG\ndocs:\n  - catalog: Guide.docc\n"
    #expect(try buildBook(root, yaml).pages == 3)
    let markdown = try text(root.appendingPathComponent("book/book.md"))
    #expect(markdown.hasPrefix("---\ntitle: \"1\\\\. Book\"\nauthor: \"A \\\"B\\\" C\"\nlang: en\ncss: book.css\nlinkcolor: \"#1a5fb4\"\nheader-includes: |\n  ```{=typst}\n  #show table.cell: set par(justify: false)\n  #show figure.where(kind: table): set block(breakable: true)\n  #show raw.line: it => if it.text.contains(regex(\"\\S{40,}\")) { show regex(\"\\S\"): c => box(c.text); it } else { it }\n  ```\ncover-image: \"cover.png\"\n---\n"))
    #expect(try text(root.appendingPathComponent("book/cover.png")) == "picture")

    // Moved into the book, a relative symbolic link would lead nowhere.
    try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("link.png").path, withDestinationPath: "cover.PNG")
    #expect(try buildBook(root, "book:\n  cover: link.png\ndocs:\n  - catalog: Guide.docc\n").pages == 3)
    #expect(try text(root.appendingPathComponent("book/cover.png")) == "picture")
    #expect(!root.appendingPathComponent("book/cover.png").isSymbolicLink)

    let error = #expect(throws: (any Error).self) { try buildBook(root, "book:\n  cover: nothing.png\ndocs:\n  - catalog: Guide.docc\n") }
    #expect("\(try #require(error))".contains("'book': there is no file "))
}

/// An archive can come from somebody else. A symbolic link in it could lead to private files, which Pandoc would put into the
/// book.
@Test func symbolicLinksInArchives() throws {
    let root = try directory(guide(["private/picture.svg": svg("red"), "private/picture~dark.svg": svg("red")]))
    try run(doccCommand() + ["convert", "Guide.docc", "--output-dir", "Guide.doccarchive"], in: root, log: .standardError)
    let images = root.appendingPathComponent("Guide.doccarchive/images/Guide")
    try FileManager.default.removeItem(at: images)
    try FileManager.default.createSymbolicLink(at: images, withDestinationURL: root.appendingPathComponent("private"))
    let outcome = try buildBook(root, "docs:\n  - archive: Guide.doccarchive\n", path: tools([:]), strict: false)
    // Both variants, as the book would show the dark one without the other.
    #expect(outcome.warnings.filter { $0.contains("picture") } == [
        "/documentation/guide: the file images/Guide/picture.svg is missing", "/documentation/guide: the file images/Guide/picture~dark.svg is missing",
    ])
    #expect(try !files(in: root.appendingPathComponent("book")).contains { $0.hasPrefix("images/") })
    #expect(try !text(root.appendingPathComponent("book/book.md")).contains("images/"))
}

/// A link cannot tell apart files whose names differ only in their Unicode form, but the website has both.
@Test(.enabled(if: tellsEncodingsApart)) func filesInTwoUnicodeForms() throws {
    let root = try directory(guide())
    try run(doccCommand() + ["convert", "Guide.docc", "--output-dir", "Guide.doccarchive"], in: root, log: .standardError)
    let images = root.appendingPathComponent("Guide.doccarchive/images")
    try write("composed", to: images.appendingPathComponent("caf\u{E9}.txt"))
    try write("decomposed", to: images.appendingPathComponent("cafe\u{301}.txt"))
    let yaml = "docs:\n  - archive: Guide.doccarchive\n"
    let outcome = try buildBook(root, yaml, path: tools([:]), strict: false)
    #expect(outcome.warnings.contains { $0.hasSuffix("/Guide.doccarchive has more than one file named images/caf\u{E9}.txt, in different Unicode forms; the book leaves them out") })
    let site = root.appendingPathComponent("site")
    _ = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: S\nsearch: false\n" + yaml)).build(to: site, strict: false)
    let copied = try FileManager.default.contentsOfDirectory(atPath: site.appendingPathComponent("images").path).filter { $0.hasSuffix(".txt") }
    #expect(Set(copied.map { Array($0.utf8) }) == [Array("caf\u{E9}.txt".utf8), Array("cafe\u{301}.txt".utf8)])
}

/// In Markdown, Mermaid's tool ends a diagram at a line that ends with three of ` and :, so it gets those diagrams alone.
@Test func diagramsWithEndsOfFences() throws {
    let diagram = "graph LR\n  a --> b\n  %% marker :::\n  c --> d"
    let deep = guide()["Guide.docc/Deep.md"]! + "\n```mermaid\n\(diagram)\n```\n\n```mermaid\ngraph TD\n  e --> f\n```\n"
    let root = try directory(guide(["Guide.docc/Deep.md": deep]))
    #expect(try buildBook(root).errors == [])
    let book = root.appendingPathComponent("book/diagrams")
    #expect(try text(book.appendingPathComponent("diagram-1.png")) == "default\n")
    #expect(try text(book.appendingPathComponent("diagram-2.png")) == "default\n" + diagram)
    #expect(try text(book.appendingPathComponent("diagram-2-dark.png")) == "dark\n" + diagram)
    #expect(try text(book.appendingPathComponent("diagram-3-dark.png")) == "dark\n")
}

/// The website leaves out a symbolic link, and has the file of a later archive there instead.
@Test func linksInAnEarlierArchive() throws {
    let root = try guideWithoutDiagrams([
        "Guide.docc/Deep.md": "# Deep\n\nSee [the file](/downloads/a.zip).\n",
        "Other.docc/Other.md": "# Other\n\nMore.\n",
    ])
    for name in ["Guide", "Other"] {
        try run(doccCommand() + ["convert", "\(name).docc", "--output-dir", "\(name).doccarchive"], in: root, log: .standardError)
    }
    try write("zip", to: root.appendingPathComponent("Other.doccarchive/downloads/a.zip"))
    try write("elsewhere", to: root.appendingPathComponent("elsewhere.zip"))
    try FileManager.default.createDirectory(at: root.appendingPathComponent("Guide.doccarchive/downloads"), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(atPath: root.appendingPathComponent("Guide.doccarchive/downloads/a.zip").path, withDestinationPath: "../../elsewhere.zip")
    let yaml = "site_url: https://example.org/kit\ndocs:\n  - archive: Guide.doccarchive\n  - archive: Other.doccarchive\n"
    let outcome = try buildBook(root, yaml, path: tools([:]), strict: false)
    #expect(outcome.errors + outcome.warnings == [])
    #expect(try text(root.appendingPathComponent("book/book.md")).contains("See [the file](https://example.org/kit/downloads/a.zip)."))
}

/// Without the website, dxd cannot check a heading on a page that only the website has.
@Test func headingsOnPagesOfABrokenWebsite() throws {
    let root = try directory([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"Kit\", targets: [.target(name: \"Kit\")])\n",
        "Sources/Kit/Kit.swift": "/// A box.\npublic struct Box {}\n",
        "Sources/Kit/Kit.docc/Kit.md": "# ``Kit``\n\nThe module.\n\n## Topics\n\n- <doc:Article>\n- ``Box``\n",
        "Sources/Kit/Kit.docc/Article.md": "# Article\n\nAn article.\n\nSee [its methods](/documentation/kit/box#topics).\n",
    ])
    let outcome = try buildBook(root, "site_url: https://example.org/kit\ntheme:\n  custom_dir: missing\ndocs:\n  - target: Kit\n", strict: false)
    let warnings = outcome.errors + outcome.warnings
    #expect(warnings.count == 1 && warnings[0].contains(/^\/documentation\/kit\/article: dxd cannot tell whether \/documentation\/kit\/box has the heading 'topics': 'custom_dir': there is no directory \S*\/missing$/))
}

/// A file of the theme can take the place of a page on the website, with other headings.
@Test func headingsOnPagesOfTheTheme() throws {
    let root = try directory([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"Kit\", targets: [.target(name: \"Kit\")])\n",
        "Sources/Kit/Kit.swift": "/// A box.\npublic struct Box {\n    /// Opens it.\n    public func open() {}\n}\n",
        "Sources/Kit/Kit.docc/Kit.md": "# ``Kit``\n\nThe module.\n\n## Topics\n\n- <doc:Article>\n- ``Box``\n",
        "Sources/Kit/Kit.docc/Article.md": """
        # Article

        An article.

        See [its own](/documentation/kit/box#own) and [its methods](/documentation/kit/box#topics).

        Also [one](/examples.html#one), [two](/examples.html?a=b#two), [three](/more#three) and [four](/more#four).

        And [five](/404.html#dxd-main), [six](/404.html#six) and [seven](/index.html#seven).
        """,
        "theme/documentation/kit/box/index.html": "<h1 id=\"own\">Box</h1>\n",
        "theme/examples.html": "<h1 id=\"one\">Examples</h1>\n",
        "theme/more/index.html": "<h1 id=\"three\">More</h1>\n",
    ])
    let outcome = try buildBook(root, "site_url: https://example.org/kit\ntheme:\n  custom_dir: theme\ndocs:\n  - target: Kit\n", strict: false)
    #expect(outcome.errors + outcome.warnings == [
        "/documentation/kit/article: there is no heading 'topics' on /documentation/kit/box",
        "/documentation/kit/article: there is no heading 'two' on /examples.html",
        "/documentation/kit/article: there is no heading 'four' on /more/index.html",
        "/documentation/kit/article: there is no heading 'six' on /404.html",
        "/documentation/kit/article: there is no heading 'seven' on /index.html",
    ])
    let markdown = try text(root.appendingPathComponent("book/book.md"))
    #expect(markdown.contains("See [its own](https://example.org/kit/documentation/kit/box/#own) and [its methods](https://example.org/kit/documentation/kit/box/)."))
    #expect(markdown.contains("""
        Also [one](https://example.org/kit/examples.html#one), [two](https://example.org/kit/examples.html?a=b), \
        [three](https://example.org/kit/more#three) and [four](https://example.org/kit/more).
        """.replacingOccurrences(of: "\\\n", with: "")))
    #expect(markdown.contains("""
        And [five](https://example.org/kit/404.html#dxd-main), [six](https://example.org/kit/404.html) and \
        [seven](https://example.org/kit/index.html).
        """.replacingOccurrences(of: "\\\n", with: "")))
}

/// Pages of symbols are only chapters if asked for. Otherwise, links to them lead to the website.
@Test func symbols() throws {
    let root = try directory([
        "Package.swift": """
        // swift-tools-version: 6.0
        import PackageDescription
        let package = Package(name: "Kit", targets: [.target(name: "Kit")])
        """,
        "Sources/Kit/Kit.swift": """
        /// A box.
        public struct Box {
            /// Opens the box.
            /// - Parameter force: How hard.
            public func open(force: Int) {}
        }
        """,
        "Sources/Kit/Kit.docc/Kit.md": "# ``Kit``\n\nThe module.\n\n## Topics\n\n- <doc:Article>\n- ``Box``\n",
        "Sources/Kit/Kit.docc/Article.md": "# Article\n\nAbout ``Box/open(force:)``.\n\nSee [its methods](/documentation/kit/box#topics), [its content](/documentation/kit/box#dxd-main) and [nothing](/documentation/kit/box#Missing).\n",
    ])
    let yaml = "site_url: https://example.org/kit\ndocs:\n  - target: Kit\n"
    let missing = "/documentation/kit/article: there is no heading 'Missing' on /documentation/kit/box"
    var outcome = try buildBook(root, yaml, strict: false)
    #expect(outcome.errors + outcome.warnings == [missing])
    var markdown = try text(root.appendingPathComponent("book/book.md"))
    #expect(markdown.matches(of: /\n# (.+) \{#/).map(\.1) == ["Kit", "Article"])
    #expect(markdown.contains("About [`open(force:)`](https://example.org/kit/documentation/kit/box/open%28force%3A%29/)."))
    // The website has the heading, or else a link to the page.
    // Also one that a template has.
    let links = "See [its methods](https://example.org/kit/documentation/kit/box/#topics), [its content](https://example.org/kit/documentation/kit/box/#dxd-main)"
    #expect(markdown.contains(links + " and [nothing](https://example.org/kit/documentation/kit/box/)."))
    #expect(brokenLinks(in: markdown) == [])

    outcome = try buildBook(root, yaml, options: .init(symbols: true), strict: false)
    // The book has no templates.
    #expect(outcome.errors + outcome.warnings == [missing, "/documentation/kit/article: there is no heading 'dxd-main' on /documentation/kit/box"])
    markdown = try text(root.appendingPathComponent("book/book.md"))
    #expect(markdown.matches(of: /\n# (.+) \{#/).map(\.1) == ["Kit", "Article", "`Box`", "`open(force:)`"])
    #expect(markdown.contains("About [`open(force:)`](#kit-box-open-force)."))
    #expect(markdown.contains("## Parameters {#kit-box-open-force--parameters}\n\n`force`\n\n:   How hard."))
    #expect(brokenLinks(in: markdown) == [])
}

// MARK: - With the real programs

private let path = ProcessInfo.processInfo.environment["PATH"]
private let hasPandoc = executable("pandoc", path: path) != nil
/// Typst, and a Pandoc that writes for it, which older versions do not.
private let hasTypst = executable("typst", path: path) != nil && hasTypstWriter
private let hasTypstWriter = executable("pandoc", path: path).flatMap { pandoc in
    try? output(of: [pandoc.path, "--list-output-formats"], in: FileManager.default.temporaryDirectory, log: .standardError)
}?.split(whereSeparator: \.isNewline).contains("typst") ?? false

/// Pandoc reads a checkbox in front of code with the code as text, unless it is in a paragraph of its own.
@Test(.enabled(if: hasPandoc)) func checkboxesInFrontOfCode() throws {
    let json = try pandoc("-   [x]\n\n    ```swift\n    a\n    b\n    ```\n")
    #expect(json.contains(#"{"t":"CodeBlock","c":[["",["swift"],[]],"a\nb"]}"#))
    #expect(json.contains("☒"))
}

/// Pandoc reads the text of a subscript or a superscript twice: first for its end, and then as Markdown.
@Test(.enabled(if: hasPandoc, "Pandoc is not installed"), arguments: ["^", "~"]) func literalSubscriptsAndSuperscripts(delimiter: String) throws {
    let text = #"Array<Int> *a* _b_ `c` [d](e) $f$ \g @h &amp; ~i^ --j <!-- k --> l!"#
    let json = try pandoc("x" + MarkdownRenderer.wrap(MarkdownRenderer.spaceless(text), in: delimiter) + "\n")
    let blocks = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])["blocks"] as? [[String: Any]]
    let inlines = try #require(blocks?.first?["c"] as? [[String: Any]])
    let style = delimiter == "^" ? "Superscript" : "Subscript"
    let styled = try #require(inlines.first { $0["t"] as? String == style }?["c"] as? [[String: Any]])
    #expect(styled.allSatisfy { ["Str", "Space"].contains($0["t"] as? String) })
    let literal = styled.map { $0["t"] as? String == "Space" ? " " : $0["c"] as? String ?? "" }.joined()
    #expect(literal.replacing("\u{a0}", with: " ") == text)
}

/// Pandoc reads `[x]` at the start of an item as a checkbox, even with backslashes, unless something is in front of it.
@Test(.enabled(if: hasPandoc)) func literalCheckboxes() throws {
    #expect(try pandoc("-   \\[x\\] is an array\n").contains("☒"))
    let json = try pandoc("-   []{}\\[x\\] is an array\n")
    #expect(!json.contains("☒") && json.contains(#"{"t":"Str","c":"[x]"}"#))
    // Also in a definition.
    #expect(try pandoc("a\n\n:   \\[x\\] is an array\n").contains("☒"))
    let definition = try pandoc("a\n\n:   []{}\\[x\\] is an array\n")
    #expect(!definition.contains("☒") && definition.contains(#"{"t":"Str","c":"[x]"}"#))
}

/// What Pandoc makes of Markdown, as its JSON.
private func pandoc(_ markdown: String, to format: String = "json") throws -> String {
    let directory = try directory(["in.md": markdown])
    try run([executable("pandoc", path: path)!.path, "in.md", "--from=markdown", "--to=\(format)", "--output=out"], in: directory, log: .standardError)
    return try text(directory.appendingPathComponent("out"))
}

/// Addresses that Pandoc reads as they are, also in a table.
@Test(.enabled(if: hasPandoc, "Pandoc is not installed"), arguments: [
    "https://example.org/?p=hi&copy;=2&a=b", "https://example.org/a|b", "https://example.org/(a)b", #"https://example.org/a b\c"d<e>"#,
])
func addressesStayAddresses(url: String) throws {
    let markdown = "| a | b |\n|---|---|\n| [x](\(MarkdownRenderer.destination(url))) | c |\n"
    let json = try JSONSerialization.jsonObject(with: Data(pandoc(markdown).utf8))
    var targets: [String] = []
    var texts: [String] = []
    func visit(_ node: Any) {
        if let list = node as? [Any] { list.forEach(visit) }
        guard let object = node as? [String: Any] else { return }
        if object["t"] as? String == "Link", let content = object["c"] as? [Any], let target = content[2] as? [Any] { targets.append(target[0] as! String) }
        if object["t"] as? String == "Str", let text = object["c"] as? String { texts.append(text) }
        object.values.forEach(visit)
    }
    visit(json)
    #expect(targets.map { $0.removingPercentEncoding } == [url], "\(markdown)")
    #expect(texts == ["a", "b", "x", "c"], "\(markdown)")
}

/// Text that Pandoc reads as nothing but the same text.
@Test(.enabled(if: hasPandoc, "Pandoc is not installed"), arguments: [
    #"a*b*c _d_ `e` [f](g) <h> {i} $j$ @k ^l^ ~m~ n|o &amp; p\q ![r](s) "t" 'u'"#,
    "1. a", "1) a", "a. b", "iv. c", "# a", "> a", "- a", "+ a", "* a", ": a", "~ a", "(1) a", "(@) a", "=== a", "% a", "| a |", "#. a",
    "a--b---c...d", "a\\", "<!-- a -->", "[^1]: a", "[a]: b", "^[a]", "a  ", "```", "~~~", ":::", "---", "***", "<div>", "&copy;", "\\(a\\)",
])
func textStaysText(text: String) throws {
    let markdown = MarkdownRenderer.guarded(MarkdownRenderer.escape(text))
    let json = try JSONSerialization.jsonObject(with: Data(pandoc(markdown).utf8)) as! [String: Any]
    /// The text, or `nil` if there is anything else.
    func plain(_ inlines: [Any]) -> String? {
        var text = ""
        for case let inline as [String: Any] in inlines {
            switch inline["t"] as? String {
            case "Str": text += inline["c"] as! String
            case "Space", "SoftBreak": text += " "
            case "Quoted":
                let content = inline["c"] as! [Any]
                let quote = (content[0] as! [String: Any])["t"] as! String == "DoubleQuote" ? "\"" : "'"
                guard let quoted = plain(content[1] as! [Any]) else { return nil }
                text += quote + quoted + quote
            default: return nil
            }
        }
        return text
    }
    let blocks = json["blocks"] as! [[String: Any]]
    #expect(blocks.count == 1 && blocks[0]["t"] as? String == "Para", "\(markdown)")
    #expect(plain(blocks.first?["c"] as? [Any] ?? []) == text.trimmingCharacters(in: .whitespaces), "\(markdown)")
}

/// A guide without diagrams, because the tool for them is not real here.
/// Mermaid's tool is not needed, which would download a browser.
private func guideWithoutDiagrams(_ files: [String: String] = [:]) throws -> URL {
    try directory(guide(files.merging(["Guide.docc/Guide.md": guide()["Guide.docc/Guide.md"]!.replacing(/```mermaid[^`]*```\n/, with: "")]) { $1 }))
}

/// Pandoc makes an EPUB with both variants of the picture.
@Test(.enabled(if: hasPandoc, "Pandoc is not installed"))
func epub() throws {
    let root = try guideWithoutDiagrams()
    let outcome = try buildBook(root, options: .init(epub: true), path: path)
    #expect(outcome.errors + outcome.warnings == [])
    let book = root.appendingPathComponent("book")
    let epub = book.appendingPathComponent("book.epub").path
    let files = try output(of: ["unzip", "-Z1", epub], in: book, log: .standardError).split(separator: "\n").map(String.init)
    let xhtml = try files.filter { $0.hasSuffix(".xhtml") }.map { try output(of: ["unzip", "-p", epub, $0], in: book, log: .standardError) }.joined()
    #expect(xhtml.contains(#"class="light-only""#) && xhtml.contains(#"class="dark-only""#))
    // Pandoc renames the pictures, and has both.
    #expect(files.filter { $0.contains("/media/") }.count == 2)
    let css = try files.filter { $0.hasSuffix(".css") }.map { try output(of: ["unzip", "-p", epub, $0], in: book, log: .standardError) }.joined()
    #expect(css.contains("prefers-color-scheme: dark"))
    // Browsers would join the spaces in code.
    #expect(css.contains("pre, code, pre > code.sourceCode {\n  white-space: pre-wrap;\n  overflow-wrap: anywhere;"))
    // Pandoc would turn the tab in the code into spaces.
    #expect(xhtml.contains("\t<span"))
    // Pandoc's colors for code are unreadable in dark mode, so the style sheet replaces all of them.
    let colored = Set(xhtml.matches(of: /code span\.([a-z]+) \{ color:/).map { String($0.1) })
    let dark = Set(css.matches(of: /code span\.([a-z]+)/).map { String($0.1) })
    #expect(!colored.isEmpty && colored.isSubset(of: dark), "\(colored.subtracting(dark))")

    // For example, EPUBCHECK=~/Downloads/epubcheck-5.4.0/epubcheck.jar
    if let epubcheck = ProcessInfo.processInfo.environment["EPUBCHECK"] {
        try run(["java", "-jar", epubcheck, epub], in: book, log: .standardError)
    }
}

/// Pandoc's Markdown reader starts a list inside a list item at 1, which the book's filter changes, and drops spaces at the ends of
/// code.
@Test(.enabled(if: hasPandoc, "Pandoc is not installed"))
func numbersAndSpaces() throws {
    let deep = "# Deep\n\nFar down.\n\n- a\n\n  3. c\n  4. d\n\n- b\n\n  3. ```\n     x\n     ```\n\n- e\n\n  1. f\n\n- g\n\n  1. h\n\n  7) i\n\n1. j\n2. k\n\n1) l\n\nStyles: _red_*blue* and __bold__**more**.\n\nCode: ` foo`, `a  ` and ` \"\\`.\n\n- term Alone: The definition.\n\n| A | B |\n| - | - |\n| 1 | 2 |\n\ntable: after\n"
    let root = try guideWithoutDiagrams(["Guide.docc/Deep.md": deep])
    #expect(try buildBook(root, path: path, strict: false).errors == [])
    let book = root.appendingPathComponent("book")
    func convert(_ format: String) throws -> String {
        try run([executable("pandoc", path: path)!.path, "book.md", "--from=markdown", "--lua-filter=book.lua", "--wrap=none", "--to=\(format)", "--output=out"], in: book, log: .standardError)
        return try text(book.appendingPathComponent("out"))
    }
    // What Pandoc reads, which all formats get.
    let json = try JSONSerialization.jsonObject(with: Data(convert("json").utf8))
    var starts: [Int] = []
    var codes: [String] = []
    var spans: [Any] = []
    var styles: [String] = []
    func visit(_ node: Any) {
        if let list = node as? [Any] { list.forEach(visit) }
        guard let object = node as? [String: Any] else { return }
        let content = object["c"] as? [Any]
        switch object["t"] as? String {
        case "OrderedList": starts.append((content![0] as! [Any])[0] as! Int)
        case "Code": codes.append(content![1] as! String)
        case "Span": spans.append(object)
        case "Emph", "Strong": styles.append(object["t"] as! String)
        default: break
        }
        object.values.forEach(visit)
    }
    visit(json)
    #expect(starts == [3, 3, 1, 1, 7, 1, 1])
    #expect(codes.filter { $0.first == " " || $0.last == " " } == [" foo", "a  ", #" "\"#])
    #expect(spans.isEmpty)
    // Emphasis that follows emphasis stays apart, with nothing in between.
    #expect(styles == ["Emph", "Emph", "Strong", "Strong"])
    // Typst would make one list of two, without anything between.
    if hasTypstWriter { #expect(try convert("typst").contains("+ k\n\n#v(0pt)\n#set enum(start: 1)\n+ l")) }
    // Not the caption of the table.
    let html = try convert("html")
    #expect(html.contains("<dt>Alone</dt>\n<dd>\n<p>The definition.</p>"))
    #expect(!html.contains("<caption>"))
    #expect(html.contains("<p>table: after</p>"))
    // Nothing is left of the span in the first item of a list that starts with code.
    #expect(try convert("html").contains("<ol start=\"3\" type=\"1\">\n<li><pre><code>x</code></pre></li>"))
}

/// Typst takes the language of code only up to a character other than a letter, a digit, - or _, and the rest as code.
@Test(.enabled(if: hasPandoc && hasTypst, "Pandoc or Typst is not installed"))
func languagesOfCode() throws {
    let languages = ["objective-c++", "c++17", "C#", "swift.5", "3d", "shell-session"]
    let deep = "# Deep\n\nCode.\n\n" + languages.map { "```\($0)\nin \($0)\n```\n\n" }.joined()
    let root = try guideWithoutDiagrams(["Guide.docc/Deep.md": deep])
    #expect(try buildBook(root, path: path, strict: false).errors == [])
    let book = root.appendingPathComponent("book")
    try run([executable("pandoc", path: path)!.path, "book.md", "--from=markdown", "--lua-filter=book.lua", "--to=typst", "--output=book.typ"], in: book, log: .standardError)
    let query = "query(raw.where(block: true)).filter(r => r.text.starts-with(\"in \")).map(r => (r.text, r.lang))"
    let json = try output(of: [executable("typst", path: path)!.path, "eval", query, "--in", "book.typ", "--format", "json"], in: book, log: .standardError)
    let blocks = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[Any]])
    #expect(blocks.map { $0[0] as? String } == languages.map { "in \($0)" })
    #expect(blocks.map { $0[1] as? String } == ["objective-cpp", "cpp17", "csharp", "swift5", nil, "shell-session"])
    // Other formats keep the language, which Pandoc colors.
    try run([executable("pandoc", path: path)!.path, "book.md", "--from=markdown", "--lua-filter=book.lua", "--to=html", "--output=book.html"], in: book, log: .standardError)
    #expect(try text(book.appendingPathComponent("book.html")).contains(#"class="sourceCode objective-c++"><code class="sourceCode objectivecpp">"#))
}

/// A list inside a list that does not start at 1 starts at 1 in Typst too, and one after it where it should.
@Test(.enabled(if: hasPandoc && hasTypst, "Pandoc or Typst is not installed"))
func numbersOfListsInLists() throws {
    let deep = "# Deep\n\nLists.\n\n3. a\n\n   1. b\n   2. c\n\n4. d\n\n   - e\n\n     1. f\n\n   7. g\n\n      1. h\n\nAfter.\n\n1. i\n"
    let root = try guideWithoutDiagrams(["Guide.docc/Deep.md": deep])
    #expect(try buildBook(root, path: path, strict: false).errors == [])
    let book = root.appendingPathComponent("book")
    try run([executable("pandoc", path: path)!.path, "book.md", "--from=markdown", "--lua-filter=book.lua", "--to=typst", "--output=book.typ"], in: book, log: .standardError)
    let json = try output(of: [executable("typst", path: path)!.path, "eval", "query(enum).map(e => e.start)", "--in", "book.typ", "--format", "json"], in: book, log: .standardError)
    #expect(try JSONDecoder().decode([Int].self, from: Data(json.utf8)) == [3, 1, 1, 7, 1, 1])
}

/// Typst breaks lines of code only at spaces, so that a long word would leave the page.
@Test(.enabled(if: hasPandoc && hasTypst, "Pandoc or Typst is not installed"))
func longWordsInCode() throws {
    #if canImport(PDFKit)
    let word = String(repeating: "x", count: 150)
    let root = try guideWithoutDiagrams(["Guide.docc/Deep.md": "# Deep\n\nCode.\n\n```swift\nlet s = \"\(word)\"\n```\n\nIn a line: `\(word)`.\n"])
    #expect(try buildBook(root, options: .init(pdf: true), path: path, strict: false).errors == [])
    let document = try #require(PDFDocument(url: root.appendingPathComponent("book/book.pdf")))
    var outside = 0
    for index in 0..<document.pageCount {
        let page = try #require(document.page(at: index))
        let width = page.bounds(for: .mediaBox).maxX
        outside += (0..<page.numberOfCharacters).filter { page.characterBounds(at: $0).maxX > width }.count
    }
    #expect(outside == 0)
    // A copy of the code has no other characters.
    #expect(document.string?.replacing("\n", with: "").contains(word) == true)
    #endif
}

/// Pandoc puts a table into a figure, which Typst keeps on one page, unless the book says otherwise. The rows on the next pages
/// would be drawn on top of each other.
@Test(.enabled(if: hasPandoc && hasTypst, "Pandoc or Typst is not installed"))
func longTables() throws {
    func pages(rows: Int) throws -> Int {
        let table = "| a | b |\n|---|---|\n" + (1...rows).map { "| row \($0) | value \($0) |\n" }.joined()
        let root = try guideWithoutDiagrams(["Guide.docc/Deep.md": "# Deep\n\nA table.\n\n" + table])
        #expect(try buildBook(root, options: .init(pdf: true), path: path, strict: false).errors == [])
        let pdf = String(decoding: try Data(contentsOf: root.appendingPathComponent("book/book.pdf")), as: UTF8.self)
        return pdf.matches(of: /\/Type\s*\/Page\b/).count
    }
    // About 30 rows fit on a page.
    #expect(try pages(rows: 100) - pages(rows: 3) >= 3)
}

/// Typst makes a PDF with the light variant of the picture.
@Test(.enabled(if: hasPandoc && hasTypst, "Pandoc or Typst is not installed"))
func pdf() throws {
    let root = try guideWithoutDiagrams()
    let outcome = try buildBook(root, options: .init(pdf: true), path: path)
    #expect(outcome.errors + outcome.warnings == [])
    #expect(try Data(contentsOf: root.appendingPathComponent("book/book.pdf")).starts(with: Data("%PDF".utf8)))

    // Typst fails on a link to a heading that it does not have. DocC does not check this link.
    let deep = root.appendingPathComponent("Guide.docc/Deep.md")
    try write(text(deep) + "\nSee [nothing](/documentation/guide/middle#Nothing).\n", to: deep)
    let broken = try buildBook(root, options: .init(pdf: true), path: path, strict: false)
    #expect(broken.warnings == ["/documentation/guide/deep: there is no heading 'Nothing' on /documentation/guide/middle"])
    #expect(try text(root.appendingPathComponent("book/book.md")).contains("See [nothing](#guide-middle)."))
    #expect(try Data(contentsOf: root.appendingPathComponent("book/book.pdf")).starts(with: Data("%PDF".utf8)))

    // Typst fails on a missing picture too. DocC copies a symbolic link as it is.
    let picture = root.appendingPathComponent("Guide.docc/picture.svg")
    try FileManager.default.moveItem(at: picture, to: root.appendingPathComponent("picture.svg"))
    try FileManager.default.createSymbolicLink(at: picture, withDestinationURL: root.appendingPathComponent("picture.svg"))
    let linked = try buildBook(root, options: .init(pdf: true), path: path, strict: false)
    #expect(linked.warnings.contains("/documentation/guide: images/Guide/picture.svg is a symbolic link, which is left out; replace it with the file itself"))
    #expect(try Data(contentsOf: root.appendingPathComponent("book/book.pdf")).starts(with: Data("%PDF".utf8)))

    // A picture missing from an archive.
    try FileManager.default.removeItem(at: picture)
    try FileManager.default.moveItem(at: root.appendingPathComponent("picture.svg"), to: picture)
    try run(doccCommand() + ["convert", "Guide.docc", "--output-dir", "Guide.doccarchive"], in: root, log: .standardError)
    try FileManager.default.removeItem(at: root.appendingPathComponent("Guide.doccarchive/images/Guide/picture.svg"))
    let missing = try buildBook(root, "docs:\n  - archive: Guide.doccarchive\n", options: .init(pdf: true), path: path, strict: false)
    #expect(missing.warnings.contains("/documentation/guide: the file images/Guide/picture.svg is missing"))
    #expect(try Data(contentsOf: root.appendingPathComponent("book/book.pdf")).starts(with: Data("%PDF".utf8)))
}
