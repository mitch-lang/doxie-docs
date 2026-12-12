import EmbedCore
import Foundation
import SnippetGraph
import SymbolIndex
import Testing

private func generate(_ article: String) throws -> (snippets: [String: [String]], explanations: [String], diagnostics: [String], exists: Bool) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("graph-\(UUID().uuidString)")
    let catalog = root.appendingPathComponent("A.docc")
    let sources = root.appendingPathComponent("Sources/M")
    for directory in [catalog, sources] { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
    try article.write(to: catalog.appendingPathComponent("A.md"), atomically: true, encoding: .utf8)
    try "struct S {\n    // snippet.f\n    func f() {\n        1\n    }\n    // snippet.end\n}\n"
        .write(to: sources.appendingPathComponent("S.swift"), atomically: true, encoding: .utf8)

    let output = catalog.appendingPathComponent("snippets.symbols.json")
    try "stale".write(to: output, atomically: true, encoding: .utf8)
    let graph = SnippetGraph(files: FileSource(root: root), sourceURL: "https://example.com/blob/abc") {
        try SymbolIndex(root: root, modules: SymbolIndex.packageModules(root: root))
    }
    let diagnostics = try graph.write(for: catalog, to: output)
    guard let data = try? Data(contentsOf: output) else { return ([:], [], diagnostics, false) }
    let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let symbols = try #require(json["symbols"] as? [[String: Any]])
    var snippets: [String: [String]] = [:]
    for symbol in symbols {
        let path = (symbol["pathComponents"] as! [String]).dropFirst().joined(separator: "/")
        snippets[path] = ((symbol["snippet"] as! [String: Any])["lines"] as! [String])
    }
    let explanations = symbols.flatMap { (($0["docComment"] as! [String: Any])["lines"] as! [[String: String]]).map { $0["text"]! } }
    return (snippets, explanations, diagnostics, true)
}

@Test func everyAddressingModeSharesOneDirective() throws {
    let paths = ["Sources/M/S.swift", "Sources/M/S.swift#f", "Sources/M/S.swift#L3-L4", "S.f()", "S.f()#body", "S.f()#signature"]
    let result = try generate(paths.map { "@Snippet(path: \"\($0)\")" }.joined(separator: "\n"))
    #expect(result.diagnostics.isEmpty)
    #expect(Set(result.snippets.keys) == Set(paths))
    #expect(result.snippets["Sources/M/S.swift"]?.count == 5)
    #expect(result.snippets["Sources/M/S.swift#f"] == ["func f() {", "    1", "}"])
    #expect(result.snippets["Sources/M/S.swift#L3-L4"] == ["func f() {", "    1"])
    #expect(result.snippets["S.f()"] == ["func f() {", "    1", "}"])
    #expect(result.snippets["S.f()#body"] == ["1"])
    #expect(result.snippets["S.f()#signature"] == ["func f()"])
    #expect(result.explanations.contains("[S.swift, lines 3–5](https://example.com/blob/abc/Sources/M/S.swift#L3-L5)"))
}

@Test func failuresRemoveTheStaleGraph() throws {
    let result = try generate("x\n@Snippet(path: \"S.g()\")\n@Snippet(path: \"S.f()\", slice: \"body\")")
    #expect(!result.exists)
    #expect(result.diagnostics.count == 2)
    #expect(result.diagnostics[0].contains("A.md:2: error: no declaration matches 'S.g()'"))
    #expect(result.diagnostics[1].contains("write 'S.f()#body'"))
}
