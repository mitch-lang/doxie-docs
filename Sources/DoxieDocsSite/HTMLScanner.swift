import Foundation

/// Finds the IDs of a page, and its links to IDs.
///
/// This reads bytes, because a regular expression takes minutes for a site with thousands of pages.
struct HTMLScanner {
    private(set) var ids: Set<String> = []
    /// The links that contain a `#`, in the order of the page.
    private(set) var linksToAnchors: [String] = []

    private var rest: ArraySlice<UInt8>

    init(_ html: Data) {
        rest = [UInt8](html)[...]
        while let start = rest.firstIndex(of: UInt8(ascii: "<")) {
            rest = rest[(start + 1)...]
            let tag = name()
            if tag.isEmpty { continue }
            while let next = rest.first, next != UInt8(ascii: ">") {
                let attribute = name()
                if attribute.isEmpty {
                    // White space, or the slash at the end of a tag.
                    rest = rest.dropFirst()
                    continue
                }
                guard let value = value() else { continue }
                if attribute == "id" {
                    ids.insert(Self.unescape(value))
                } else if attribute == "href", tag == "a", value.contains(UInt8(ascii: "#")) {
                    linksToAnchors.append(Self.unescape(value))
                }
            }
            // In code, this character usually means something else.
            while tag == "script", let next = rest.firstIndex(of: UInt8(ascii: "<")), !rest[next...].starts(with: "</".utf8) {
                rest = rest[(next + 1)...]
            }
        }
        rest = []
    }

    /// Reads the name of a tag or an attribute. Empty if there is none.
    private mutating func name() -> String {
        let name = rest.prefix { byte in
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
                 UInt8(ascii: "-"), UInt8(ascii: ":"): true
            default: false
            }
        }
        rest = rest[name.endIndex...]
        return String(decoding: name, as: UTF8.self).lowercased()
    }

    /// Reads the equals sign and the value of an attribute, if it has one.
    private mutating func value() -> ArraySlice<UInt8>? {
        let sign = rest.drop(while: Self.isSpace)
        guard sign.first == UInt8(ascii: "=") else { return nil }
        rest = sign.dropFirst().drop(while: Self.isSpace)
        if let quote = rest.first, [UInt8(ascii: "\""), UInt8(ascii: "'")].contains(quote) {
            let value = rest.dropFirst().prefix { $0 != quote }
            rest = rest[value.endIndex...].dropFirst()
            return value
        }
        let value = rest.prefix { !Self.isSpace($0) && $0 != UInt8(ascii: ">") }
        rest = rest[value.endIndex...]
        return value
    }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }

    private static func unescape(_ value: ArraySlice<UInt8>) -> String {
        let text = String(decoding: value, as: UTF8.self)
        if !value.contains(UInt8(ascii: "&")) { return text }
        return [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")].reduce(text) { $0.replacing($1.0, with: $1.1) }
    }
}
