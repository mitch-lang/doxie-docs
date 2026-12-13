import Foundation

/// Decides where each page is, and how pages link to each other.
///
/// All links are relative. The site therefore works at any address: a domain, a GitHub project page, or a local preview.
struct Locations {
    /// Not a colon, because a browser would take "a:b" for a URL with the scheme "a".
    private static let pathCharacters = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: ":"))

    /// Whether the address of a page is `…/page/` rather than `…/page.html`.
    var directoryURLs = true

    /// The file of the page with the DocC path `path`, relative to the site.
    func file(of path: String) -> String {
        let name = String(path.drop { $0 == "/" })
        if name.isEmpty { return "index.html" }
        // The first page of a documentation set, `documentation/<name>`, is a directory in any case. So is a page named
        // "index", which would otherwise replace that first page.
        let components = name.split(separator: "/")
        return directoryURLs || components.count <= 2 || components.last == "index" ? name + "/index.html" : name + ".html"
    }

    func link(from page: String, toPage path: String, fragment: String? = nil) -> String {
        let hash = fragment.map { "#" + encode($0, allowed: .urlFragmentAllowed) } ?? ""
        if page == path, !hash.isEmpty { return hash }
        let file = file(of: path)
        return link(from: page, toFile: directoryURLs ? String(file.dropLast("index.html".count)) : file) + hash
    }

    /// - Parameter file: A path relative to the site. If it ends with a slash, it is a directory.
    func link(from page: String, toFile file: String) -> String {
        let current = self.file(of: page).split(separator: "/").dropLast()
        let target = file.split(separator: "/", omittingEmptySubsequences: false)
        let shared = zip(current, target.dropLast()).prefix { $0 == $1 }.count
        let up = String(repeating: "../", count: current.count - shared)
        let down = target.dropFirst(shared).map { encode(String($0), allowed: Self.pathCharacters) }.joined(separator: "/")
        return up.isEmpty && down.isEmpty ? "./" : up + down
    }

    /// A link that does not lead to another site.
    struct LocalLink {
        /// Where it leads, relative to the site. Without a slash at the end of the link, this can also be a directory.
        var file: String
        var anchor: String?
    }

    /// Finds out where a browser goes from `page`.
    ///
    /// - Parameter page: A file of the site.
    /// - Returns: `nil` if `url` leads to another site.
    func localLink(_ url: String, from page: String) -> LocalLink? {
        // All of this looks at bytes, because a large site has millions of links.
        let bytes = url.utf8
        if bytes.starts(with: "//".utf8) || Self.hasScheme(bytes) { return nil }
        let anchor = bytes.firstIndex(of: UInt8(ascii: "#")).map { Self.decode(url[bytes.index(after: $0)...]) }
        let location = bytes.prefix { $0 != UInt8(ascii: "#") && $0 != UInt8(ascii: "?") }
        if location.isEmpty { return LocalLink(file: page, anchor: anchor) }
        let slash = UInt8(ascii: "/")
        var components = location.first == slash ? [] : page.utf8.split(separator: slash).dropLast().map { String(Substring($0)) }
        var isDirectory = location.last == slash
        for component in location.split(separator: slash).map(Substring.init) {
            isDirectory = location.last == slash || component == "." || component == ".."
            if component == "." { continue }
            // Too many of them leave the site. They stay in the path, where they match no file.
            if component == "..", let last = components.last, last != ".." {
                components.removeLast()
            } else {
                components.append(Self.decode(component))
            }
        }
        if isDirectory || components.isEmpty { components.append("index.html") }
        return LocalLink(file: components.joined(separator: "/"), anchor: anchor)
    }

    /// Whether the URL begins like `https:`.
    private static func hasScheme(_ url: String.UTF8View) -> Bool {
        for (index, byte) in url.enumerated() {
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"): continue
            case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "+"), UInt8(ascii: "-"), UInt8(ascii: "."): if index == 0 { return false }
            default: return byte == UInt8(ascii: ":") && index > 0
            }
        }
        return false
    }

    private static func decode(_ text: Substring) -> String {
        text.utf8.contains(UInt8(ascii: "%")) ? text.removingPercentEncoding ?? String(text) : String(text)
    }

    private func encode(_ text: String, allowed: CharacterSet) -> String {
        text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}

/// Whether a browser runs code when it opens `url`.
func runsCode(_ url: String) -> Bool {
    // A browser ignores these characters in front of the scheme, and some of them inside it.
    let scalars = Array(url.unicodeScalars.filter { $0.value > 0x20 })
    // Without a colon, it is a path, such as `data`.
    guard let colon = scalars.firstIndex(of: ":") else { return false }
    var scheme = String.UnicodeScalarView()
    scheme.append(contentsOf: scalars[..<colon])
    return ["javascript", "data", "vbscript"].contains(String(scheme).lowercased())
}
