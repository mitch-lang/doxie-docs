import SwiftParser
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

    /// The byte ranges of `range` to leave out: each hidden modifier, with the spaces after it. None of them contains a
    /// line break, so every line keeps its number.
    func omissions(in file: SourceFileSyntax, utf8: [UInt8], within range: Range<Int>) -> [Range<Int>] {
        if hiddenAccessLevels.isEmpty { return [] }
        let collector = ModifierCollector(names: hiddenAccessLevels)
        collector.walk(file)
        return collector.modifiers.compactMap { modifier in
            let start = modifier.positionAfterSkippingLeadingTrivia.utf8Offset
            var end = modifier.endPositionBeforeTrailingTrivia.utf8Offset
            guard range.contains(start), end <= range.upperBound else { return nil }
            while end < range.upperBound, [UInt8(ascii: " "), UInt8(ascii: "\t")].contains(utf8[end]) { end += 1 }
            return start..<end
        }
    }
}

private final class ModifierCollector: SyntaxVisitor {
    let names: Set<String>
    private(set) var modifiers: [DeclModifierSyntax] = []

    init(names: Set<String>) {
        self.names = names
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: DeclModifierSyntax) -> SyntaxVisitorContinueKind {
        if names.contains(node.name.text) { modifiers.append(node) }
        return .skipChildren
    }
}

/// The bytes of `slice` without the ranges, which are offsets in the collection behind it and do not overlap.
func removing(_ omissions: [Range<Int>], from slice: ArraySlice<UInt8>) -> [UInt8] {
    var result: [UInt8] = []
    var next = slice.startIndex
    for omission in omissions.sorted(by: { $0.lowerBound < $1.lowerBound }) {
        result += slice[next..<omission.lowerBound]
        next = omission.upperBound
    }
    return result + slice[next...]
}

extension String {
    /// The text without the modifiers that `style` hides, if it is Swift. Lines keep their numbers.
    func styled(_ style: SnippetStyle, swift: Bool) -> String {
        guard swift, !style.hiddenAccessLevels.isEmpty else { return self }
        let utf8 = Array(utf8)
        let omissions = style.omissions(in: Parser.parse(source: self), utf8: utf8, within: 0..<utf8.count)
        return String(decoding: removing(omissions, from: utf8[...]), as: UTF8.self)
    }
}
