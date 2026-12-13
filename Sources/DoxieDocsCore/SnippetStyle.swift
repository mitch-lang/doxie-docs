import SwiftSyntax

/// How snippets show code, for every article of a site.
package struct SnippetStyle: Equatable, Sendable {
    package static let accessLevels: Set<String> = ["open", "public", "package", "internal", "fileprivate", "private"]

    /// Whether a declaration, or its signature, has the documentation comment above it.
    package var documentationComments: Bool
    /// Access-level modifiers to leave out, such as `package`, in every snippet of a Swift file. A modifier such as
    /// `private(set)` counts as its access level.
    package var hiddenAccessLevels: Set<String>

    package init(documentationComments: Bool = false, hiddenAccessLevels: Set<String> = []) {
        self.documentationComments = documentationComments
        self.hiddenAccessLevels = hiddenAccessLevels
    }

    /// The access level that `text` names.
    package static func accessLevel(_ text: String) throws(DoxieDocsError) -> String {
        guard accessLevels.contains(text) else {
            throw DoxieDocsError("'\(text)' is not an access level; use one of \(accessLevels.sorted().joined(separator: ", "))")
        }
        return text
    }

    /// The byte ranges to leave out of `node`, which is part of the file behind `utf8`: the keywords and parentheses of
    /// each hidden modifier, with the spaces after each. Line breaks and comments, even inside `private(set)`, stay, so
    /// every line keeps its number. A modifier that does not parse is shown as it is.
    /// - Parameter range: Only the code in these bytes is shown. By default all of `node`.
    func omissions(in node: some SyntaxProtocol, utf8: [UInt8], within range: Range<Int>? = nil) -> [Range<Int>] {
        if hiddenAccessLevels.isEmpty { return [] }
        var modifiers: [DeclModifierSyntax] = []
        collect(Syntax(node), within: range, into: &modifiers)
        return modifiers.filter { !$0.hasError }.flatMap { modifier in
            [modifier.name, modifier.detail?.leftParen, modifier.detail?.detail, modifier.detail?.rightParen].compactMap { $0 }.map { token in
                var end = token.endPositionBeforeTrailingTrivia.utf8Offset
                while end < utf8.count, [UInt8(ascii: " "), UInt8(ascii: "\t")].contains(utf8[end]) { end += 1 }
                return token.positionAfterSkippingLeadingTrivia.utf8Offset..<end
            }
        }
    }

    /// The lines of `utf8[range]` as they are in the file, and as they are shown. Both have the same number of lines.
    func lines(of utf8: [UInt8], _ range: Range<Int>, omitting omissions: [Range<Int>]) throws(DoxieDocsError) -> FileLines {
        let raw = splitLines(String(decoding: utf8[range], as: UTF8.self))
        let inside = omissions.filter { range.lowerBound <= $0.lowerBound && $0.upperBound <= range.upperBound }
        if inside.isEmpty { return FileLines(raw: raw, shown: raw) }
        let shown = splitLines(String(decoding: removing(inside, from: utf8[range]), as: UTF8.self))
        // Keywords and parentheses contain no line break, so this would be a mistake in DoxieDocs.
        guard shown.count == raw.count else { throw DoxieDocsError("leaving out access levels would change the lines of the code") }
        return FileLines(raw: raw, shown: shown)
    }
}

/// Lines of code as they are in a file, and as they are shown. Both have the same number of lines.
struct FileLines {
    var raw: [String]
    var shown: [String]
}

extension SnippetStyle {
    /// Finds the hidden modifiers in `node`, without entering what lies outside `range`, such as the body of a type
    /// whose signature is shown.
    private func collect(_ node: Syntax, within range: Range<Int>?, into modifiers: inout [DeclModifierSyntax]) {
        if let modifier = node.as(DeclModifierSyntax.self) {
            if hiddenAccessLevels.contains(modifier.name.text) { modifiers.append(modifier) }
            return
        }
        for child in node.children(viewMode: .sourceAccurate) where !child.is(TokenSyntax.self) {
            if let range, child.endPosition.utf8Offset <= range.lowerBound || child.position.utf8Offset >= range.upperBound { continue }
            collect(child, within: range, into: &modifiers)
        }
    }
}

/// The bytes of `slice` without the ranges, which are offsets in the collection behind it.
private func removing(_ omissions: [Range<Int>], from slice: ArraySlice<UInt8>) -> [UInt8] {
    var result: [UInt8] = []
    var next = slice.startIndex
    for omission in omissions.sorted(by: { $0.lowerBound < $1.lowerBound }) {
        result += slice[next..<max(next, omission.lowerBound)]
        next = max(next, omission.upperBound)
    }
    return result + slice[next...]
}
