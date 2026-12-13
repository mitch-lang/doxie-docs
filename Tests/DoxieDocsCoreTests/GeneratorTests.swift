@testable import DoxieDocsCore
import Foundation
import Testing

private let source = "struct S {\n    // snippet.f\n    func f() {\n        1\n    }\n    // snippet.end\n}\n"

/// A package with one module `M`, whose catalog contains `article`.
private func makePackage(_ article: String, _ others: [String: String] = [:]) throws -> URL {
    try temporaryDirectory(["Sources/M/S.swift": source, "Sources/M/M.docc/A.md": article].merging(others) { $1 })
}

private func generate(
    _ root: URL, links: SourceLinks? = nil, style: SnippetStyle = SnippetStyle()
) throws -> (outcome: Generator.Outcome, code: [String: [String]]?, text: [String: String]) {
    let generator = try Generator(root: root, modules: Generator.packageModules(root: root), links: links, style: style)
    let catalog = try #require(generator.catalogs().first)
    let outcome = try generator.generate(for: catalog)
    guard let data = try? Data(contentsOf: catalog.appendingPathComponent("DoxieDocs.symbols.json")) else { return (outcome, nil, [:]) }
    let graph = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var code: [String: [String]] = [:]
    var text: [String: String] = [:]
    for symbol in try #require(graph["symbols"] as? [[String: Any]]) {
        let path = try #require(symbol["pathComponents"] as? [String]).dropFirst().joined(separator: "/")
        code[path] = try #require((symbol["snippet"] as? [String: Any])?["lines"] as? [String])
        text[path] = ((symbol["docComment"] as? [String: Any])?["lines"] as? [[String: String]])?.first?["text"]
    }
    return (outcome, code, text)
}

private func snippets(_ paths: [String]) -> String { paths.map { "@Snippet(path: \"\($0)\")" }.joined(separator: "\n") }

@Test func everyKindOfReference() throws {
    let root = try makePackage(snippets(["Sources/M/S.swift", "Sources/M/S.swift#f", "Sources/M/S.swift#L3-L4", "S.f()", "S.f()#body", "M.S.f()#signature", "S.f()"]))
    let result = try generate(root)
    #expect(result.outcome.errors == [])
    #expect(result.outcome.snippets == 6)
    #expect(result.code == [
        "Sources/M/S.swift": ["struct S {", "    func f() {", "        1", "    }", "}"],
        "Sources/M/S.swift#f": ["func f() {", "    1", "}"],
        "Sources/M/S.swift#L3-L4": ["func f() {", "    1"],
        "S.f()": ["func f() {", "    1", "}"],
        "S.f()#body": ["1"],
        "M.S.f()#signature": ["func f()"],
    ])
}

@Test func failuresAreReportedWithTheirLineAndRemoveOldCode() throws {
    let root = try makePackage("@Snippet(path: \"S\")\n@Snippet(path: \"S.g()\")\n@Snippet(path: \"S.f()\", slice: \"body\")\n@Snippet(slice: \"f\")\n@Snippet(path: \"S\", lines: \"1\")")
    try write("old", to: root.appendingPathComponent("Sources/M/M.docc/DoxieDocs.symbols.json"))
    let result = try generate(root)
    #expect(result.code == nil)
    try #require(result.outcome.errors.count == 4)
    #expect(result.outcome.errors[0].contains("/Sources/M/M.docc/A.md:2: error: no declaration matches 'S.g()'"))
    #expect(result.outcome.errors[1].contains("A.md:3: error: write 'S.f()#body' instead"))
    #expect(result.outcome.errors[2].contains("A.md:4: error: missing argument 'path'"))
    #expect(result.outcome.errors[3].contains("A.md:5: error: unknown argument 'lines'"))
}

@Test func removingTheLastReferenceRemovesTheFile() throws {
    let root = try makePackage(snippets(["S"]))
    #expect(try generate(root).code != nil)
    try write("no code", to: root.appendingPathComponent("Sources/M/M.docc/A.md"))
    #expect(try generate(root).code == nil)
}

@Test func anUnchangedResultIsNotWrittenAgain() throws {
    let root = try makePackage(snippets(["S"]))
    let output = root.appendingPathComponent("Sources/M/M.docc/DoxieDocs.symbols.json")
    let old = Date(timeIntervalSince1970: 1_000_000)
    let modified = { try FileManager.default.attributesOfItem(atPath: output.path)[.modificationDate] as? Date }
    _ = try generate(root)
    try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: output.path)
    _ = try generate(root)
    #expect(try modified() == old)
    try write("struct S { let new = 1 }", to: root.appendingPathComponent("Sources/M/S.swift"))
    _ = try generate(root)
    #expect(try modified() != old)
}

@Test func ordinaryPackageSnippetsAreLeftToThePlugin() throws {
    let article = "@Snippet(path: \"Usage\")\n@Snippet(path: \"Pack/Snippets/Deep/Usage\", slice: \"a\")\n@Snippet(path: \"S\")"
    let result = try generate(makePackage(article, ["Snippets/Usage.swift": "", "Snippets/Deep/Usage.swift": ""]))
    #expect(result.outcome.errors == [])
    #expect(result.code.map { Array($0.keys) } == ["S"])
}

@Test func aNameThatIsBothASnippetAndASymbolIsAnError() throws {
    let result = try generate(makePackage(snippets(["S"]), ["Snippets/S.swift": ""]))
    #expect(result.outcome.errors.first?.contains("both a file in 'Snippets' and a declaration; write 'M.S'") == true)
}

/// DocC drops a leading `Snippets/`, also if it is the name of a module.
@Test func snippetsAsDirectoryName() throws {
    #expect(snippetName("Package/Snippets/A") == "A")
    #expect(snippetName("a//b/Snippets/c") == "a/b/Snippets/c")
    #expect(snippetName("Snippets") == "Snippets")
    let files = ["Sources/Snippets/A.swift": "let a = 1", "Tests/Snippets/A.swift": "let a = 2"]
    #expect(try generate(makePackage(snippets(["Sources/Snippets/A.swift"]), files)).code == ["A.swift": ["let a = 1"]])
    let clash = try generate(makePackage(snippets(["Sources/Snippets/A.swift", "Tests/Snippets/A.swift"]), files))
    #expect(clash.outcome.errors.first?.contains("cannot tell") == true)
}

@Test func modules() throws {
    let root = try makePackage(snippets(["App.S"]), ["Sources/main.swift": ""])
    #expect(Generator.packageModules(root: root) == ["M": "Sources/M"])
    let catalog = root.appendingPathComponent("Sources/M/M.docc")
    #expect(try Generator(root: root, modules: ["App": "Sources/M"], links: nil).generate(for: catalog).errors == [])
    #expect(try Generator(root: root, modules: ["App": root.path + "/Sources/M"], links: nil).generate(for: catalog).errors == [])
    #expect(throws: DoxieDocsError.self) { try Generator(root: root, modules: ["App": "Sources/Nope"], links: nil) }
    #expect(throws: DoxieDocsError.self) { try Generator(root: root, modules: [:], links: nil).generate(for: root) }
}

// MARK: Links

@Test func pathsWithSymbolicLinks() throws {
    let root = try makePackage("")
    let link = root.appendingPathComponent("Link")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root.appendingPathComponent("Sources"))
    let file = root.appendingPathComponent("Sources/M/S.swift")
    #expect(path(of: file, in: root) == "Sources/M/S.swift")
    #expect(path(of: file, in: link) == "M/S.swift")
    #expect(path(of: link.appendingPathComponent("M/S.swift"), in: root) == "Link/M/S.swift")
    #expect(path(of: link, in: root) == "Link")
    #expect(path(of: root, in: link) == root.standardizedFileURL.path)
}

/// Targets can share a directory, and leave files out.
@Test func onlyTheSourcesOfAModule() throws {
    let root = try makePackage(snippets(["A.f()", "B.f()"]), [
        "Sources/Shared/A.swift": "func f() { 1 }\n", "Sources/Shared/B.swift": "func f() { 2 }\n", "Sources/Shared/Old.swift": "func old() {}\n",
    ])
    let catalog = root.appendingPathComponent("Sources/M/M.docc")
    let modules = ["A": "Sources/Shared", "B": "Sources/Shared"]
    #expect(try Generator(root: root, modules: modules, links: nil).generate(for: catalog).errors.count == 2)
    let generator = try Generator(root: root, modules: modules, sources: ["A": ["Sources/Shared/A.swift"], "B": [root.path + "/Sources/Shared/B.swift"]], links: nil)
    #expect(try generator.generate(for: catalog).errors == [])
    #expect(try generator.generate(for: makePackage(snippets(["old()"])).appendingPathComponent("Sources/M/M.docc")).errors.count == 1)
}

@Test func gitHubRemotes() {
    for remote in [
        "https://github.com/o/r.git", "https://github.com/o/r", "https://github.com/o/r/", "https://user:secret@github.com/o/r.git",
        "git@github.com:o/r.git", "ssh://git@github.com/o/r.git", "ssh://git@github.com:22/o/r",
    ] { #expect(gitHubRepository(remote) == "o/r", "\(remote)") }
    for remote in ["git@gitlab.com:o/r.git", "git@github.com-work:o/r.git", "https://github.com.example.org/o/r", "/srv/r.git", "https://github.com/o"] {
        #expect(gitHubRepository(remote) == nil, "\(remote)")
    }
}

/// A repository whose package lies in a subdirectory, as in a monorepo.
private func makeRepository(_ files: [String: String], origin: String?) throws -> (package: URL, commit: String) {
    let top = try temporaryDirectory(Dictionary(uniqueKeysWithValues: files.map { ("packages/my kit/\($0)", $1) }))
    try run("git", "init", "-q", in: top)
    if let origin { try run("git", "remote", "add", "origin", origin, in: top) }
    try run("git", "add", "-A", in: top)
    try run("git", "-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false", "commit", "-q", "-m", "Fixture", in: top)
    return (top.appendingPathComponent("packages/my kit"), try run("git", "rev-parse", "HEAD", in: top))
}

private let linked = [
    "Sources/M/S.swift": source, "Sources/M/T (old).swift": "struct T {}\nstruct U {\n}\n",
    "Sources/M/M.docc/A.md": snippets(["S.f()", "S.f()#body", "U"]),
]

@Test func linksPointAtTheCommitAndLines() throws {
    let (root, commit) = try makeRepository(linked, origin: "git@github.com:o/r.git")
    let result = try generate(root, links: SourceLinks(root: root, format: nil))
    let base = "https://github.com/o/r/blob/\(commit)/packages/my%20kit/Sources/M"
    #expect(result.outcome.notes == [])
    #expect(result.text == [
        "S.f()": "[S.swift, lines 3–5](\(base)/S.swift#L3-L5)",
        "S.f()#body": "[S.swift, line 4](\(base)/S.swift#L4-L4)",
        "U": "[T (old).swift, lines 2–3](\(base)/T%20%28old%29.swift#L2-L3)",
    ])
}

@Test func changedFilesHaveNoLink() throws {
    let (root, _) = try makeRepository(linked, origin: "git@github.com:o/r.git")
    try write("\n" + source, to: root.appendingPathComponent("Sources/M/S.swift"))
    let result = try generate(root, links: SourceLinks(root: root, format: nil))
    #expect(result.outcome.errors == [])
    #expect(Array(result.text.keys) == ["U"])
    #expect(result.outcome.notes == ["no link to Sources/M/S.swift, because it differs from the last commit"])
}

@Test func customLinkFormat() throws {
    let (root, commit) = try makeRepository(linked, origin: "git@gitlab.com:o/r.git")
    let format = "https://gitlab.com/o/r/-/blob/{commit}/{path}#L{first}-{last}"
    let result = try generate(root, links: SourceLinks(root: root, format: format))
    #expect(result.text["S.f()"] == "[S.swift, lines 3–5](https://gitlab.com/o/r/-/blob/\(commit)/packages/my%20kit/Sources/M/S.swift#L3-5)")
    #expect(throws: DoxieDocsError("'origin' is not on github.com; pass --link-format")) { try SourceLinks(root: root, format: nil) }
    #expect(throws: DoxieDocsError("the link format has no {path}")) { try SourceLinks(root: root, format: "https://example.com") }
    #expect(throws: DoxieDocsError.self) { try SourceLinks(root: temporaryDirectory([:]), format: nil) }
}

private let documented = """
/// Not shown: a blank line separates it from the declaration.

/// Stores things.
///
/// More.
package struct Store {
    // A plain comment.
    /// The count.
    package private(set) var count = 0

    /**
     Adds one.
     */
    @discardableResult
    public  func add() -> Int {
        count += 1
        return count
    }

    // snippet.reset
    /// Starts again.
    package func reset() { count = 0 }
    // snippet.end
}

"""

@Test func documentationCommentsAndHiddenAccessLevels() throws {
    let paths = ["Store", "Store.count", "Store.add()#signature", "Store.add()#body", "Sources/M/Store.swift#reset", "Sources/M/Store.swift#L9-L9"]
    let root = try makePackage(snippets(paths), ["Sources/M/Store.swift": documented])
    let style = SnippetStyle(documentationComments: true, hiddenAccessLevels: ["package", "public"])
    let result = try generate(root, style: style)
    #expect(result.outcome.errors == [])
    #expect(result.code?["Store"] == [
        "/// Stores things.", "///", "/// More.", "struct Store {", "    // A plain comment.", "    /// The count.", "    private(set) var count = 0", "",
        "    /**", "     Adds one.", "     */", "    @discardableResult", "    func add() -> Int {", "        count += 1", "        return count", "    }", "",
        "    /// Starts again.", "    func reset() { count = 0 }", "}",
    ])
    #expect(result.code?["Store.count"] == ["/// The count.", "private(set) var count = 0"])
    #expect(result.code?["Store.add()#signature"] == ["/**", " Adds one.", " */", "@discardableResult", "func add() -> Int"])
    #expect(result.code?["Store.add()#body"] == ["count += 1", "return count"])
    #expect(result.code?["Sources/M/Store.swift#reset"] == ["/// Starts again.", "func reset() { count = 0 }"])
    // Lines keep their numbers.
    #expect(result.code?["Sources/M/Store.swift#L9-L9"] == ["private(set) var count = 0"])

    let plain = try generate(root)
    #expect(plain.code?["Store.count"] == ["package private(set) var count = 0"])
    #expect(plain.code?["Store.add()#signature"] == ["@discardableResult", "public  func add() -> Int"])
}

@Test func linksIncludeTheDocumentationComment() throws {
    let root = try makePackage("", ["Sources/M/Store.swift": documented])
    let index = try SymbolIndex(modules: ["M": root.appendingPathComponent("Sources/M")], root: root)
    let style = SnippetStyle(documentationComments: true, hiddenAccessLevels: ["package"])
    #expect(try index.resolve("Store.count").excerpt(.declaration, style: style).lines == 8...9)
    #expect(try index.resolve("Store.count").excerpt(.declaration).lines == 9...9)
    #expect(try index.resolve("Store").excerpt(.declaration, style: style).lines == 3...24)
    let file = root.appendingPathComponent("Sources/M/Store.swift")
    #expect(try Excerpt(of: .region("reset"), in: file, path: "Store.swift", style: style).lines == 21...22)
    let upper = root.appendingPathComponent("Sources/M/Upper.SWIFT")
    try FileManager.default.copyItem(at: file, to: upper)
    #expect(try Excerpt(of: .region("reset"), in: upper, path: "Upper.SWIFT", style: style).code == ["/// Starts again.", "func reset() { count = 0 }"])
}

@Test func onlyAccessLevelsCanBeHidden() throws {
    #expect(try SnippetStyle.accessLevel("package") == "package")
    #expect(throws: DoxieDocsError("'static' is not an access level; use one of fileprivate, internal, open, package, private, public")) {
        try SnippetStyle.accessLevel("static")
    }
}

private let unusual = """
struct Odd {
    public private(
        set
    ) var a = 0

    /// Not shown: an indented blank line separates it from the declaration.
    \("    ")
    var b = 0

    // snippet.outer
    public // snippet.end
    func c() {}
    // snippet.end
}

"""

@Test func hidingModifiersKeepsLinesAndMarkers() throws {
    let paths = ["Odd.a", "Odd.b", "Odd.c()", "Sources/M/Odd.swift#outer", "Sources/M/Odd.swift#L4-L4"]
    let root = try makePackage(snippets(paths), ["Sources/M/Odd.swift": unusual])
    let result = try generate(root, style: SnippetStyle(documentationComments: true, hiddenAccessLevels: ["public", "private"]))
    #expect(result.outcome.errors == [])
    #expect(result.code?["Odd.a"] == ["var a = 0"])
    #expect(result.code?["Odd.b"] == ["var b = 0"])
    // The marker is part of the code, so it is shown, and does not end the region.
    #expect(result.code?["Odd.c()"] == ["// snippet.end", "func c() {}"])
    #expect(result.code?["Sources/M/Odd.swift#outer"] == ["// snippet.end", "func c() {}"])
    #expect(result.code?["Sources/M/Odd.swift#L4-L4"] == ["var a = 0"])
}

private let malformed = """
struct Broken {
    public private(set \"\"\"
        text
        \"\"\") var a = 0
    public var b = 0
}

"""

@Test func aModifierThatDoesNotParseIsShownAsItIs() throws {
    let paths = ["Broken.b", "Sources/M/Broken.swift"]
    let root = try makePackage(snippets(paths), ["Sources/M/Broken.swift": malformed])
    let result = try generate(root, style: SnippetStyle(hiddenAccessLevels: ["public", "private"]))
    #expect(result.outcome.errors == [])
    #expect(result.code?["Broken.b"] == ["var b = 0"])
    #expect(result.code?["Sources/M/Broken.swift"] == [
        "struct Broken {", "    private(set \"\"\"", "        text", "        \"\"\") var a = 0", "    var b = 0", "}",
    ])
}

@Test func eachSpellingOfAPathIsRead() throws {
    let root = try makePackage(snippets(["./Sources/M/S.swift#L1-L1", "Sources/Missing/../M/S.swift#L1-L1"]))
    let result = try generate(root)
    #expect(result.outcome.errors.count == 1)
    #expect(result.outcome.errors.first?.contains("cannot read 'Sources/Missing/../M/S.swift'") == true)
}

@Test func manyFilesAndTheFirstAgain() throws {
    let files = (0..<12).map { "Sources/M/F\($0).swift" }
    let paths = files.map { "\($0)#L1-L1" } + ["\(files[0])#L2-L2"]
    let others = Dictionary(uniqueKeysWithValues: files.enumerated().map { ($1, "package let a\($0) = 0\npackage let b\($0) = 0\n") })
    let root = try makePackage(snippets(paths), others)
    let result = try generate(root, style: SnippetStyle(hiddenAccessLevels: ["package"]))
    #expect(result.outcome.errors == [])
    #expect(result.code?["\(files[11])#L1-L1"] == ["let a11 = 0"])
    #expect(result.code?["\(files[0])#L2-L2"] == ["let b0 = 0"])
}
