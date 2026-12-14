import Foundation

/// Finds the IDs and the links of a page like a browser does.
///
/// This reads bytes, because a regular expression takes minutes for a site with thousands of pages.
struct HTMLScanner {
    private(set) var ids: Set<String> = []
    /// The addresses in `<a>` and `<area>`, in the order of the page.
    private(set) var links: [String] = []
    /// The address in the first `<base>`, which the links are relative to.
    private(set) var base: String?
    /// The scripts, and what the `<link>` elements name, such as style sheets.
    private(set) var resources: [Resource] = []

    struct Resource: Hashable {
        var address: String
        /// Whether the browser loads it as it opens the page, as it does a script or a style sheet, but not the address of
        /// `<link rel="canonical">`.
        var loadsWithThePage: Bool
    }

    private var rest: ArraySlice<UInt8>

    init(_ html: Data) {
        rest = [UInt8](html)[...]
        while let start = rest.firstIndex(of: UInt8(ascii: "<")) {
            rest = rest[(start + 1)...]
            if rest.starts(with: "!--".utf8) {
                skipComment()
            } else if let first = rest.first, Self.isLetter(first) {
                readTag()
            }
        }
    }

    private mutating func skipComment() {
        // The shortest one is "<!-->".
        rest = rest.dropFirst()
        while let dash = rest.firstIndex(of: UInt8(ascii: "-")) {
            rest = rest[dash...]
            if rest.starts(with: "-->".utf8) { return }
            rest = rest.dropFirst()
        }
        rest = []
    }

    private mutating func readTag() {
        let tag = name()
        var link: (href: String?, rel: String?) = (nil, nil)
        while let next = rest.first, next != UInt8(ascii: ">") {
            if Self.isSpace(next) || next == UInt8(ascii: "/") {
                rest = rest.dropFirst()
                continue
            }
            let attribute = name()
            guard let value = value() else { continue }
            if attribute == "id" {
                ids.insert(Self.decode(value))
            } else if attribute == "href", tag == "a" || tag == "area" || tag == "base" {
                let url = Self.decode(value).trimmingCharacters(in: .whitespacesAndNewlines)
                if tag != "base" { links.append(url) } else if base == nil { base = url }
            } else if attribute == "src", tag == "script" {
                resources.append(Resource(address: Self.decode(value).trimmingCharacters(in: .whitespacesAndNewlines), loadsWithThePage: true))
            } else if tag == "link", attribute == "href" || attribute == "rel" {
                // The first of the same name counts.
                if attribute == "href" { link.href = link.href ?? Self.decode(value) } else { link.rel = link.rel ?? Self.decode(value) }
            }
        }
        if let href = link.href {
            let loads = (link.rel ?? "").lowercased().split(whereSeparator: \.isWhitespace).contains { ["stylesheet", "preload", "modulepreload"].contains($0) }
            resources.append(Resource(address: href.trimmingCharacters(in: .whitespacesAndNewlines), loadsWithThePage: loads))
        }
        // These contain only text, up to their own end.
        guard ["script", "style", "textarea", "title"].contains(tag) else { return }
        while let next = rest.firstIndex(of: UInt8(ascii: "<")) {
            rest = rest[next...].dropFirst()
            guard rest.first == UInt8(ascii: "/") else { continue }
            rest = rest.dropFirst()
            if rest.first.map(Self.isLetter) == true, name() == tag { return }
        }
    }

    /// Reads the name of a tag or an attribute, and at least one character.
    private mutating func name() -> String {
        let end = rest.dropFirst().firstIndex {
            Self.isSpace($0) || $0 == UInt8(ascii: "/") || $0 == UInt8(ascii: ">") || $0 == UInt8(ascii: "=")
        } ?? rest.endIndex
        defer { rest = rest[end...] }
        return String(decoding: rest[..<end], as: UTF8.self).lowercased()
    }

    /// Reads the equals sign and the value of an attribute, if it has one.
    private mutating func value() -> ArraySlice<UInt8>? {
        let sign = rest.drop(while: Self.isSpace)
        guard sign.first == UInt8(ascii: "=") else { return nil }
        rest = sign.dropFirst().drop(while: Self.isSpace)
        if let quote = rest.first, quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'") {
            let value = rest.dropFirst().prefix { $0 != quote }
            rest = rest[value.endIndex...].dropFirst()
            return value
        }
        let value = rest.prefix { !Self.isSpace($0) && $0 != UInt8(ascii: ">") }
        rest = rest[value.endIndex...]
        return value
    }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }
    private static func isLetter(_ byte: UInt8) -> Bool { (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte) }

    // MARK: - Characters

    /// Replaces character references such as `&amp;`, `&#233;`, and `&eacute;`. Others of the 2,231 names stay as they are.
    private static func decode(_ value: ArraySlice<UInt8>) -> String {
        let text = String(decoding: value, as: UTF8.self)
        if !value.contains(UInt8(ascii: "&")) { return text }
        return text.replacing(/&(?:#([0-9]+)|#[xX]([0-9A-Fa-f]+)|([A-Za-z0-9]+));/) { match in
            let number = match.1.flatMap { UInt32($0) } ?? match.2.flatMap { UInt32($0, radix: 16) }
            let character = number.flatMap(Unicode.Scalar.init) ?? match.3.flatMap { characters[String($0)] }
            return character.map { String($0) } ?? String(match.0)
        }
    }

    private static let characters: [String: Unicode.Scalar] = {
        // From U+00A0 to U+00FF.
        let names = """
            nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr deg plusmn sup2 sup3 acute micro para middot
            cedil sup1 ordm raquo frac14 frac12 frac34 iquest Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc Euml
            Igrave Iacute Icirc Iuml ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig
            agrave aacute acirc atilde auml aring aelig ccedil egrave eacute ecirc euml igrave iacute icirc iuml eth ntilde ograve oacute
            ocirc otilde ouml divide oslash ugrave uacute ucirc uuml yacute thorn yuml
            """.split { $0.isWhitespace }.enumerated().map { (String($1), Unicode.Scalar(UInt8(0xA0 + $0))) }
        return Dictionary(uniqueKeysWithValues: names + [("amp", "&"), ("lt", "<"), ("gt", ">"), ("quot", "\""), ("apos", "'")])
    }()
}
