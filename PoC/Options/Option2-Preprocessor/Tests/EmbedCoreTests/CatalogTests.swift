import EmbedCore
import Foundation
import Testing

private func embedder(code: [String] = ["code()"], sourceURL: String? = nil) -> CatalogEmbedder {
    CatalogEmbedder(sourceURL: sourceURL) { arguments throws(EmbedError) in
        if arguments["path"] == "missing" { throw EmbedError("cannot read 'missing'") }
        return try Excerpt(path: "Sources/A+B.swift", rawLines: code[...])
    }
}

@Test func replacesSingleAndMultilineDirectives() {
    let article = """
    # Title
    @Source(path: "a")
    Text
    @Source(
        path: "a",
        slice: "b"
    )
    End
    """
    let (text, problems) = embedder().process(article)
    #expect(problems.isEmpty)
    #expect(text == "# Title\n```swift\ncode()\n```\nText\n```swift\ncode()\n```\nEnd")
}

@Test func keepsTheIndentationOfEnclosingDirectives() {
    let (text, _) = embedder(code: ["a", "", "b"]).process("@Row {\n    @Source(path: \"a\")\n}")
    #expect(text == "@Row {\n    ```swift\n    a\n\n    b\n    ```\n}")
}

@Test func leavesExamplesAndOtherDirectivesAlone() {
    let article = """
    ````markdown
    ```
    @Source(path: "a")
    ```
    ````
    <!--
    @Source(path: "a")
    -->
    Inline `@Source(path: "a")` and @Sourcery(x: "y")
    @Snippet(path: "a")
    @Metadata {
        @PageKind(article)
    }
    """
    let (text, problems) = embedder().process(article)
    #expect(text == article)
    #expect(problems.isEmpty)
}

@Test func fenceIsLongerThanAnyFenceInTheCode() {
    let (text, _) = embedder(code: ["/// ```", "/// x", "/// ```"]).process("@Source(path: \"a\")")
    #expect(text == "````swift\n/// ```\n/// x\n/// ```\n````")
}

@Test func addsAPinnedLink() {
    let (text, _) = embedder(sourceURL: "https://github.com/o/r/blob/abc").process("@Source(path: \"a\")")
    #expect(text.hasSuffix("[A+B.swift, lines 1–1](https://github.com/o/r/blob/abc/Sources/A+B.swift#L1-L1)"))
}

@Test func reportsEveryProblemWithItsLine() {
    let (_, problems) = embedder().process("@Source(path: \"missing\")\n\n@Source(path: a)\n@Source(path: \"a\") x\n@Source(path: \"a\", path: \"b\")")
    #expect(problems.map(\.line) == [1, 3, 4, 5])
    #expect(problems[0].message == "cannot read 'missing'")
    #expect(problems[1].message.contains("malformed"))
    #expect(problems[3].message.contains("twice"))
}

@Test func copiesTheCatalogAndLeavesTheOriginalUntouched() throws {
    let root = try temporaryDirectory(["In.docc/A.md": "@Source(path: \"a\")", "In.docc/Resources/i.svg": "<svg/>", "In.docc/T.tutorial": "x"])
    let (input, output) = (root.appendingPathComponent("In.docc"), root.appendingPathComponent("Out.docc"))
    #expect(try embedder().embed(catalog: input, into: output) == [])
    let read = { (url: URL) in try String(contentsOf: url, encoding: .utf8) }
    #expect(try read(output.appendingPathComponent("A.md")) == "```swift\ncode()\n```")
    #expect(try read(output.appendingPathComponent("Resources/i.svg")) == "<svg/>")
    #expect(try read(input.appendingPathComponent("A.md")) == "@Source(path: \"a\")")
}

@Test func writesNothingWhenAnythingFails() throws {
    let root = try temporaryDirectory(["In.docc/A.md": "@Source(path: \"missing\")"])
    let output = root.appendingPathComponent("Out.docc")
    let diagnostics = try embedder().embed(catalog: root.appendingPathComponent("In.docc"), into: output)
    #expect(diagnostics == ["\(root.path)/In.docc/A.md:1: error: cannot read 'missing'"])
    #expect(!FileManager.default.fileExists(atPath: output.path))
    #expect(throws: EmbedError.self) { try embedder().embed(catalog: output, into: output) }
}
