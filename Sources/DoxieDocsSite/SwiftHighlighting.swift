import SwiftIDEUtils
import SwiftParser

extension HTML {
    /// Marks the parts of Swift code that the style sheet gives a color, with the same names as DocC in a declaration.
    ///
    /// This also works for code that does not compile, such as a few lines of a function.
    init(swift code: String) {
        self.init()
        let bytes = Array(code.utf8)
        for part in Parser.parse(source: code).classifications {
            #if canImport(SwiftSyntax601)
            let range = part.range.lowerBound.utf8Offset..<part.range.upperBound.utf8Offset
            #else
            let range = part.offset..<part.endOffset
            #endif
            let text = String(decoding: bytes[range], as: UTF8.self)
            let name: String? = switch part.kind {
            case .keyword, .ifConfigDirective: "keyword"
            case .attribute: "attribute"
            case .type: "typeIdentifier"
            case .stringLiteral, .regexLiteral: "string"
            case .integerLiteral, .floatLiteral: "number"
            case .lineComment, .blockComment, .docLineComment, .docBlockComment: "comment"
            case .none, .identifier, .dollarIdentifier, .operator, .argumentLabel, .editorPlaceholder: nil
            }
            self += name.map { "<span class=\"\($0)\">\(text)</span>" } ?? "\(text)"
        }
    }
}
