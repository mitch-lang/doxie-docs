@testable import EmbedCore
import Foundation
import Testing

/// Writes `files` to a fresh temporary directory.
func temporaryDirectory(_ files: [String: String]) throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("embed-\(UUID().uuidString)")
    for (path, text) in files {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
    return root
}

private let sample = """
struct Sample {
    // snippet.first
    func first() {
        work()

        rest()
    }
    // snippet.end

    // snippet.end-session
    func second() {}
    // snippet.end
}

"""

private func excerpt(_ arguments: [String: String], of text: String = sample) throws -> Excerpt {
    let root = try temporaryDirectory(["A.swift": text])
    return try FileSource(root: root).excerpt(for: arguments.merging(["path": "A.swift"]) { $1 })
}

private func message(_ arguments: [String: String], of text: String = sample) -> String {
    do { _ = try excerpt(arguments, of: text); return "no error" } catch { return "\(error)" }
}

@Test func wholeFileDropsMarkers() throws {
    let result = try excerpt([:])
    #expect(result.code.first == "struct Sample {")
    #expect(result.code.last == "}")
    #expect(!result.code.contains { $0.contains("snippet.") })
    #expect(result.lines == 1...13)
}

@Test func regionIsDedentedAndKnowsItsLines() throws {
    let result = try excerpt(["slice": "first"])
    #expect(result.code == ["func first() {", "    work()", "", "    rest()", "}"])
    #expect(result.lines == 3...7)
}

@Test func regionNamesMayStartWithEnd() throws {
    #expect(try excerpt(["slice": "end-session"]).code == ["func second() {}"])
}

@Test func lineRangeIsInclusive() throws {
    let result = try excerpt(["lines": "3-4"])
    #expect(result.code == ["func first() {", "    work()"])
    #expect(result.lines == 3...4)
}

@Test func tabsAndCRLF() throws {
    #expect(try excerpt(["lines": "1-2"], of: "\tfunc a() {\r\n\t\tb()\r\n").code == ["func a() {", "\tb()"])
}

@Test func failuresAreSpecific() {
    #expect(message(["slice": "nope"]) == "no region 'nope' in 'A.swift'; found: end-session, first")
    #expect(message(["lines": "3-99"]) == "line range 3-99 is outside 'A.swift', which has 13 lines")
    #expect(message(["lines": "5-3"]).contains("outside"))
    #expect(message(["lines": "0-3"]).contains("outside"))
    #expect(message(["lines": "x"]).contains("invalid line range"))
    #expect(message(["slice": "first", "lines": "1-2"]).contains("not both"))
    #expect(message(["slcie": "first"]) == "unknown argument 'slcie'")
    let duplicate = "// snippet.a\nx\n// snippet.end\n// snippet.a\ny\n// snippet.end"
    #expect(message(["slice": "a"], of: duplicate) == "duplicate region 'a' at A.swift:4")
    #expect(message(["slice": "a"], of: "// snippet.a\nx") == "region 'a' at A.swift:1 has no 'snippet.end'")
    #expect(message(["slice": "a"], of: "// snippet.a\n// snippet.b\nx").contains("before 'a' has ended"))
    #expect(message(["slice": "a"], of: "// snippet.a\n\n// snippet.end").contains("empty"))
    #expect(throws: EmbedError.self) { try FileSource(root: URL(fileURLWithPath: "/")).excerpt(for: ["path": "no/such.swift"]) }
}
