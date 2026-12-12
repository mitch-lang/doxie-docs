@testable import DoxieDocsCore
import Foundation
import Testing

#if os(macOS)
private let docc = ["xcrun", "docc"]
#else
private let docc = ["docc"]
#endif

#if compiler(>=6.2.1)  // Earlier versions of DocC look up snippets differently.
/// The JSON that describes snippets is not a published format. This test builds documentation with the installed DocC,
/// and fails if a new version no longer finds the snippets or shows them differently.
@Test func docCShowsTheGeneratedSnippets() throws {
    let article = """
    # Article

    @Snippet(path: "S.f(x: Int) -> Int#body")

    @Row {
        @Column {
            @Snippet(path: "Sources/Snippets/B.swift#b")
        }
    }

    @Snippet(path: "./config.yml")
    """
    let root = try temporaryDirectory([
        "Sources/M/S.swift": "struct S {\n    func f(x: Int) -> Int {\n        let y = x\n        return y\n    }\n}\n",
        "Sources/Snippets/B.swift": "// snippet.b\nlet b = \"```\"\n// snippet.end\nlet c = 1\n",
        "Sources/M/M.docc/A.md": article, "config.yml": "key: value\n",
    ])
    try run("git", "init", "-q", in: root)
    try run("git", "remote", "add", "origin", "https://github.com/o/r", in: root)
    try run("git", "add", "-A", in: root)
    try run("git", "-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false", "commit", "-q", "-m", "Fixture", in: root)

    let generator = try Generator(root: root, modules: Generator.packageModules(root: root), links: SourceLinks(root: root, format: nil))
    let catalog = try #require(generator.catalogs().first)
    #expect(try generator.generate(for: catalog).errors == [])

    let archive = root.appendingPathComponent("M.doccarchive")
    let command = docc + ["convert", catalog.path, "--output-dir", archive.path, "--fallback-display-name", "M",
                          "--fallback-bundle-identifier", "org.example.m", "--warnings-as-errors"]
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = command
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)

    let pages = contents(of: archive.appendingPathComponent("data")).files
    let page = try #require(pages.first { $0.lastPathComponent == "a.json" })
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: page))
    var code: [String] = []
    var links: [String] = []
    func visit(_ value: Any) {
        if let object = value as? [String: Any] {
            if object["type"] as? String == "codeListing" { code.append("\(object["syntax"] ?? "-"): \((object["code"] as? [String] ?? []).joined(separator: "|"))") }
            if object["type"] as? String == "link", let url = object["url"] as? String { links.append(String(url.split(separator: "/").last!)) }
            object.keys.sorted().forEach { visit(object[$0]!) }
        } else if let array = value as? [Any] { array.forEach(visit) }
    }
    visit(json)
    #expect(code == ["swift: let y = x|return y", "swift: let b = \"```\"", "yml: key: value"])
    #expect(Set(links) == ["S.swift#L3-L4", "B.swift#L2-L2", "config.yml#L1-L1"])
}
#endif
