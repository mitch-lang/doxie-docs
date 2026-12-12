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

    /// A link that an author wrote as a path or an anchor, rather than with `doc:`.
    struct LocalLink {
        /// As the author wrote it.
        var url: String
        /// Where it leads, relative to the site. Without a slash at the end of the link, this can also be a directory.
        var file: String
        var anchor: String?
    }

    /// Finds out where a browser goes from `page`.
    ///
    /// - Returns: `nil` if `url` leads to another site.
    func localLink(_ url: String, from page: String) -> LocalLink? {
        if url.hasPrefix("//") || url.prefixMatch(of: /[A-Za-z][A-Za-z0-9+.\-]*:/) != nil { return nil }
        let parts = url.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let anchor = parts.count > 1 ? parts[1].removingPercentEncoding ?? parts[1] : nil
        let location = parts[0].prefix { $0 != "?" }
        if location.isEmpty { return LocalLink(url: url, file: file(of: page), anchor: anchor) }
        var components = location.hasPrefix("/") ? [] : file(of: page).split(separator: "/").dropLast().map(String.init)
        for component in location.split(separator: "/") where component != "." {
            // Too many of them leave the site. They stay in the path, where they match no file.
            if component == "..", let last = components.last, last != ".." {
                components.removeLast()
            } else {
                components.append(component.removingPercentEncoding ?? String(component))
            }
        }
        if location.hasSuffix("/") || location.hasSuffix(".") && [".", ".."].contains(location.split(separator: "/").last) || components.isEmpty {
            components.append("index.html")
        }
        return LocalLink(url: url, file: components.joined(separator: "/"), anchor: anchor)
    }

    private func encode(_ text: String, allowed: CharacterSet) -> String {
        text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}
