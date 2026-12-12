@testable import DoxieDocsCore
import Foundation
import Testing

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

private func excerpt(_ selection: Reference.Selection, of text: String = sample) throws -> Excerpt {
    let root = try temporaryDirectory(["A.swift": text])
    return try Excerpt(of: selection, in: root.appendingPathComponent("A.swift"), path: "A.swift")
}

private func message(_ selection: Reference.Selection, of text: String = sample) -> String {
    do { _ = try excerpt(selection, of: text); return "no error" } catch { return "\(error)" }
}

@Test func wholeFileDropsMarkers() throws {
    let result = try excerpt(.all)
    #expect(result.code.first == "struct Sample {")
    #expect(result.code.last == "}")
    #expect(!result.code.contains { $0.contains("snippet.") })
    #expect(result.lines == 1...13)
}

@Test func regionLosesIndentationAndKnowsItsLines() throws {
    let result = try excerpt(.region("first"))
    #expect(result.code == ["func first() {", "    work()", "", "    rest()", "}"])
    #expect(result.lines == 3...7)
    #expect(try excerpt(.region("end-session")).code == ["func second() {}"], "names may start with 'end'")
}

@Test func lineRangeIsInclusive() throws {
    let result = try excerpt(.lines(3, 4))
    #expect(result.code == ["func first() {", "    work()"])
    #expect(result.lines == 3...4)
}

@Test func tabsAndCRLF() throws {
    #expect(try excerpt(.lines(1, 2), of: "\tfunc a() {\r\n\t\tb()\r\n").code == ["func a() {", "\tb()"])
}

@Test func failuresAreSpecific() {
    #expect(message(.region("nope")) == "no region 'nope' in 'A.swift'; found: end-session, first")
    #expect(message(.lines(3, 99)) == "lines 3-99 are outside 'A.swift', which has 13 lines")
    #expect(message(.lines(5, 3)).contains("outside"))
    #expect(message(.lines(0, 3)).contains("outside"))
    #expect(message(.region("a"), of: "// snippet.a\nx\n// snippet.end\n// snippet.a\ny\n// snippet.end") == "duplicate region 'a' at A.swift:4")
    #expect(message(.region("a"), of: "// snippet.a\nx") == "region 'a' at A.swift:1 has no 'snippet.end'")
    #expect(message(.region("a"), of: "// snippet.a\n// snippet.b\nx").contains("before 'a' has ended"))
    #expect(message(.region("a"), of: "// snippet.a\n\n// snippet.end").contains("empty"))
    #expect(throws: DoxieDocsError.self) { try Excerpt(of: .all, in: URL(fileURLWithPath: "/no/such.swift"), path: "such.swift") }
}
