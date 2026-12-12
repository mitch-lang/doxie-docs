import EmbedCore
import Foundation
import Markdown
import Testing

private struct Finder: MarkupWalker {
    let name: String
    var found: [String] = []
    mutating func visitBlockDirective(_ directive: BlockDirective) {
        if directive.name == name, let line = directive.nameLocation?.line ?? directive.range?.lowerBound.line {
            let arguments = directive.argumentText.parseNameValueArguments().map { "\($0.name)=\($0.value)" }.sorted()
            found.append("\(line): \(arguments)")
        }
        descendInto(directive)
    }
}

private func oracle(_ text: String, _ name: String) -> [String] {
    var finder = Finder(name: name)
    finder.visit(Document(parsing: text, options: .parseBlockDirectives))
    return finder.found
}

private func scanner(_ text: String, _ name: String) -> [String] {
    findDirectives(named: name, in: text.components(separatedBy: "\n")).compactMap { line, result in
        (try? result.get()).map { "\(line + 1): \($0.arguments.map { "\($0.key)=\($0.value)" }.sorted())" }
    }
}

private let d = #"@Source(path: "a.swift")"#

@Test(arguments: [
    ("top level", "x\n\n\(d)\n"),
    ("multiline", "@Source(\n    path: \"a.swift\",\n    slice: \"b\"\n)"),
    ("trailing comma", "@Source(path: \"a\",)"),
    ("directly after text", "text\n\(d)\ntext"),
    ("backtick fence", "```\n\(d)\n```\n\(d)"),
    ("tilde fence", "~~~\n\(d)\n~~~"),
    ("longer fence", "````\n```\n\(d)\n```\n````"),
    ("fence with info string", "```swift\n\(d)\n```"),
    ("HTML comment", "<!--\n\(d)\n-->\n\n\(d)"),
    ("nested in directives", "@Row {\n    @Column {\n        \(d)\n    }\n}"),
    ("fence in directive", "@Column {\n    ```\n    \(d)\n    ```\n}"),
    ("inline code", "Use `\(d)` here"),
    ("indented four spaces", "para\n\n    \(d)\n"),
    ("list item continuation", "- item\n\n  \(d)\n"),
    ("other name", "@Sourcery(path: \"a\")"),
])
func matchesSwiftMarkdown(name: String, text: String) {
    // swift-markdown closes a ```` fence at an inner ``` and reads directives in HTML comments; the scanner does neither.
    // The scanner, in turn, does not recognize code that is only marked by a four-space indentation.
    let known = ["longer fence", "HTML comment", "indented four spaces"]
    withKnownIssue {
        #expect(scanner(text, "Source") == oracle(text, "Source"), "\(name)")
    } when: { known.contains(name) }
}

@Test func realArticles() throws {
    let options = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../Options").standardizedFileURL
    var compared = 0
    for path in try FileManager.default.subpathsOfDirectory(atPath: options.path) where path.contains("overlay/") && path.hasSuffix(".md") {
        let text = try String(contentsOf: options.appendingPathComponent(path), encoding: .utf8)
        for name in ["Source", "Snippet"] {
            #expect(scanner(text, name) == oracle(text, name), "\(path)")
            compared += oracle(text, name).count
        }
    }
    #expect(compared > 30)
}
