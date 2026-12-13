import DoxieDocsCore
import Foundation

/// Documentation that DocC has built: a `.doccarchive`.
struct Archive {
    let url: URL
    /// The JSON file of each article and symbol, by the page's path, such as `/documentation/auth/session`.
    let pages: [String: URL]
    /// The paths of tutorial pages, which are not supported.
    let tutorials: [String]
    /// The tree of pages that DocC made from the topic groups. Pages can occur in it more than once.
    let navigation: [NavigationNode]

    init(_ url: URL) throws {
        // Otherwise, the paths of the files below would not start with this one.
        let url = url.resolvingSymlinksInPath()
        let data = url.appendingPathComponent("data")
        guard isDirectory(data) else { throw DoxieDocsError("\(url.path) is not a documentation archive") }

        // The files, not the index, decide which pages there are: the index leaves out pages that no topic group mentions.
        var pages: [String: URL] = [:]
        var tutorials: [String] = []
        for file in contents(of: data).files where file.pathExtension == "json" {
            let path = "/" + path(of: file, in: data).dropLast(".json".count)
            if path == "/documentation" || path.hasPrefix("/documentation/") {
                pages[path] = file
            } else {
                tutorials.append(path)
            }
        }
        if pages.isEmpty { throw DoxieDocsError("\(url.path) contains no articles or symbols") }

        let index = try decode(Index.self, from: url.appendingPathComponent("index/index.json"))
        let language = index.interfaceLanguages["swift"] ?? index.interfaceLanguages.min { $0.key < $1.key }?.value ?? []
        self.url = url
        self.pages = pages
        self.tutorials = tutorials
        navigation = language.filter { $0.path.map { pages[$0] != nil } ?? false }
        if navigation.isEmpty { throw DoxieDocsError("the index of \(url.path) lists no articles or symbols") }
    }

    private struct Index: Decodable { var interfaceLanguages: [String: [NavigationNode]] }
}

struct NavigationNode: Decodable {
    var title: String
    /// `nil` for the title of a topic group.
    var path: String?
    var children: [NavigationNode]?
}

extension Archive {
    /// The pictures, videos and downloads, with their paths in the archive. They are all inside: the walk does not follow
    /// symbolic links to directories, and an archive can come from somebody else.
    ///
    /// On Linux, two can have paths that differ only in how their letters are encoded, which are the same to `String`.
    func files() -> [(path: String, file: URL)] {
        var files: [(path: String, file: URL)] = []
        for folder in ["images", "videos", "downloads"] {
            let directory = url.appendingPathComponent(folder)
            guard !directory.isSymbolicLink else { continue }
            files += contents(of: directory).files.map { (path(of: $0, in: url), $0) }
        }
        return files
    }
}

/// The links to other websites on all pages, by their identifier.
///
/// DocC leaves out the URL and the text of a link in the first paragraph of an article, but includes them in the pages that
/// show this paragraph as a summary.
func externalLinks(in pages: [URL]) -> [String: Reference] {
    var links: [String: Reference] = [:]
    for page in pages {
        let references = (try? decode(RenderNode.self, from: page))?.references ?? [:]
        for case (let identifier, .link(let url, let title, let content)) in references where links[identifier] == nil {
            links[identifier] = .link(url: url, title: title, content: content)
        }
    }
    return links
}

func decode<Value: Decodable>(_ type: Value.Type, from file: URL) throws -> Value {
    do {
        return try JSONDecoder().decode(type, from: Data(contentsOf: file))
    } catch {
        throw DoxieDocsError("cannot read \(file.path): \(error)")
    }
}
