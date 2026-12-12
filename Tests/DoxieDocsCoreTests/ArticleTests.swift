@testable import DoxieDocsCore
import Foundation
import Testing

private func paths(_ article: String) -> [String] {
    findSnippetDirectives(in: article).map { line, result in
        switch result {
        case .success(let directive): "\(line) \(directive.arguments["path"] ?? "-")"
        case .failure(let error): "\(line) \(error)"
        }
    }
}

@Test func findsDirectives() {
    #expect(paths("# Title\n@Snippet(path: \"a\")\n\n@Snippet(\n    path: \"b\",\n)\n@Snippet (path:\"c\")  \n") == ["2 a", "4 b", "7 c"])
    #expect(paths("@Row {\n    @Column {\n        @Snippet(path: \"a\")\n    }\n}") == ["3 a"])
    #expect(paths("x\r\n@Snippet(path: \"a\")\r\n") == ["2 a"])
}

@Test func ignoresExamplesAndOtherDirectives() {
    #expect(paths("```\n@Snippet(path: \"a\")\n```\n~~~\n@Snippet(path: \"a\")\n~~~\n@Snippet(path: \"b\")") == ["7 b"])
    #expect(paths("````markdown\n```\n@Snippet(path: \"a\")\n```\n````") == [])
    #expect(paths("<!--\n@Snippet(path: \"a\")\n-->\n<!-- x -->\n@Snippet(path: \"b\")") == ["5 b"])
    #expect(paths("Inline `@Snippet(path: \"a\")`\n@Snippets(path: \"a\")\n@Image(source: \"a\")") == [])
}

@Test func malformedDirectivesAreErrors() {
    for text in ["@Snippet(path: a)", "@Snippet(path: \"a\") text", "@Snippet(path: \"a\"", "@Snippet(\"a\")"] {
        #expect(paths(text).first?.contains("malformed") == true, "\(text)")
    }
    #expect(paths("@Snippet(path: \"a\", path: \"b\")") == ["1 argument 'path' appears twice"])
}

@Test func references() throws {
    #expect(try Reference("S.f()") == .symbol("S.f()", .declaration))
    #expect(try Reference("S.f()#body") == .symbol("S.f()", .body))
    #expect(try Reference("S.f(_: (Int) -> A/B)#signature") == .symbol("S.f(_: (Int) -> A/B)", .signature))
    #expect(try Reference("Sources/A.swift") == .file("Sources/A.swift", .all))
    #expect(try Reference("./Package.swift#products") == .file("./Package.swift", .region("products")))
    #expect(try Reference("Sources/A.swift#L3-L14") == .file("Sources/A.swift", .lines(3, 14)))
    for path in ["", "#body", "S.f()#", "S.f()#boddy"] { #expect(throws: DoxieDocsError.self, "\(path)") { try Reference(path) } }
}
