/// HTML source code. Text that is interpolated into it is escaped, so only literals and other `HTML` can contain tags.
struct HTML: ExpressibleByStringInterpolation, Equatable {
    private(set) var source = ""

    init() {}
    init(stringLiteral value: String) { source = value }
    init(stringInterpolation: StringInterpolation) { source = stringInterpolation.source }

    struct StringInterpolation: StringInterpolationProtocol {
        var source = ""
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ literal: String) { source += literal }
        mutating func appendInterpolation(_ html: HTML) { source += html.source }
        mutating func appendInterpolation(_ number: Int) { source += "\(number)" }
        mutating func appendInterpolation(_ text: String) { source += escape(text) }
    }

    var isEmpty: Bool { source.isEmpty }

    static func + (first: HTML, second: HTML) -> HTML { "\(first)\(second)" }
    static func += (html: inout HTML, other: HTML) { html.source += other.source }
}

/// The result is safe between tags as well as in a quoted attribute.
private func escape(_ text: String) -> String {
    var escaped = ""
    for character in text.unicodeScalars {
        switch character {
        case "&": escaped += "&amp;"
        case "<": escaped += "&lt;"
        case ">": escaped += "&gt;"
        case "\"": escaped += "&quot;"
        case "'": escaped += "&#39;"
        default: escaped.unicodeScalars.append(character)
        }
    }
    return escaped
}

extension Sequence<HTML> {
    func joined(separator: HTML = "") -> HTML {
        var result = HTML()
        for (index, element) in enumerated() {
            if index > 0 { result += separator }
            result += element
        }
        return result
    }
}
