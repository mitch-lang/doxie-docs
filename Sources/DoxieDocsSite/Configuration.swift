import DoxieDocsCore
import Foundation
import Yams

/// The content of `doxie.yml`.
package struct Configuration: Equatable {
    package static let fileName = "doxie.yml"

    /// Where the pages of a documentation set come from.
    enum Source: Equatable {
        /// A documentation catalog with articles only.
        case catalog(String)
        /// A target of the Swift package next to `doxie.yml`, with its articles and symbols.
        case target(String)
        /// Documentation that has already been built, for example by Xcode.
        case archive(String)
    }

    var siteName: String
    /// The address of the site, with a slash at the end.
    var siteURL: String?
    /// Where the site is on its domain, with a slash at the end.
    var basePath: String { siteURL.flatMap { URLComponents(string: $0)?.percentEncodedPath } ?? "/" }
    var sources: [Source]
    /// The modules that `@Snippet` finds code in. By default, the targets in `Package.swift`, or every directory in `Sources`.
    var modules: [String: String]?
    /// The URL of a line range, for links from snippets to a host other than GitHub.
    var linkFormat: String?
    var directoryURLs = true
    var theme = Theme()
    /// Style sheets that a page loads after the one of the theme.
    var extraCSS: [String] = []
    var search = true
    var snippets = SnippetStyle()
    var book = Book()

    struct Theme: Equatable {
        /// A directory with templates and other files. They replace the ones of the same name, or add to them.
        var customDirectory: String?
        /// The color of links, in any notation that CSS has.
        var accent: String?
    }

    /// What an EPUB and a PDF say about themselves.
    struct Book: Equatable {
        /// By default, the name of the site.
        var title: String?
        var author: String?
        /// A picture for the cover of an EPUB.
        var cover: String?
    }

    package init(contentsOf file: URL) throws {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { throw DoxieDocsError("cannot read \(file.path)") }
        do throws(Problem) {
            try self.init(yaml: text)
        } catch {
            throw DoxieDocsError("\(file.path):\(error.line): error: \(error.message)")
        }
    }

    struct Problem: Error, Equatable { var line: Int, message: String }

    /// For a site at another address than the one in the file.
    package mutating func setSiteURL(_ text: String) throws {
        guard let url = Self.siteURL(text) else { throw DoxieDocsError("'\(text)' is not an address such as https://example.org/docs") }
        siteURL = url
    }

    /// - Returns: The address with a slash at the end, or `nil` if it is not one of a website.
    private static func siteURL(_ text: String) -> String? {
        // The path of a page is added at the end.
        guard let parts = URLComponents(string: text), ["http", "https"].contains(parts.scheme), parts.host?.isEmpty == false,
              parts.query == nil, parts.fragment == nil else { return nil }
        return text.hasSuffix("/") ? text : text + "/"
    }

    init(yaml: String) throws(Problem) {
        let root: Node?
        do {
            root = try Yams.compose(yaml: yaml)
        } catch let error as YamlError {
            throw Problem(error)
        } catch {
            throw Problem(line: 1, message: "\(error)")
        }
        guard let root, let mapping = root.mapping else { throw Problem(line: 1, message: "expected settings such as 'site_name: My Docs'") }

        var name: String?
        var sources: [Source]?
        for (key, value) in mapping {
            switch key.string {
            case "site_name": name = try value.text(for: "site_name")
            case "site_url":
                guard let url = Self.siteURL(try value.text(for: "site_url")) else {
                    throw Problem(value, "'site_url' has to be an address such as https://example.org/docs")
                }
                siteURL = url
            case "docs":
                guard let items = value.sequence, !items.isEmpty else { throw Problem(value, "'docs' has to be a list") }
                var list: [Source] = []
                for item in items { list.append(try Source(item)) }
                sources = list
            case "modules":
                guard let items = value.mapping else { throw Problem(value, "'modules' has to contain lines such as 'Shop: Sources/Shop'") }
                var directories: [String: String] = [:]
                for (module, directory) in items { directories[try module.text(for: "modules")] = try directory.text(for: "modules") }
                modules = directories
            case "link_format": linkFormat = try value.text(for: "link_format")
            case "directory_urls": directoryURLs = try value.bool(for: "directory_urls")
            case "search": search = try value.bool(for: "search")
            case "theme": theme = try Theme(value)
            case "snippets": snippets = try SnippetStyle(value)
            case "book": book = try Book(value)
            case "extra_css":
                guard let items = value.sequence else { throw Problem(value, "'extra_css' has to be a list of files") }
                for item in items { extraCSS.append(try item.text(for: "extra_css")) }
            default: throw Problem(key, "unknown setting '\(key.string ?? "")'")
            }
        }
        guard let name else { throw Problem(root, "'site_name' is missing") }
        guard let sources else { throw Problem(root, "'docs' is missing") }
        siteName = name
        self.sources = sources
    }
}

extension Configuration.Source {
    fileprivate init(_ node: Node) throws(Configuration.Problem) {
        guard let mapping = node.mapping, mapping.count == 1, let (key, value) = mapping.first else {
            throw .init(node, "expected one of 'catalog: …', 'target: …', or 'archive: …'")
        }
        switch key.string {
        case "catalog": self = .catalog(try value.text(for: "catalog"))
        case "target": self = .target(try value.text(for: "target"))
        case "archive": self = .archive(try value.text(for: "archive"))
        default: throw .init(key, "unknown kind of documentation '\(key.string ?? "")'; use 'catalog', 'target', or 'archive'")
        }
    }
}

extension Configuration.Theme {
    fileprivate init(_ node: Node) throws(Configuration.Problem) {
        guard let mapping = node.mapping else { throw .init(node, "'theme' has to contain settings such as 'custom_dir: theme'") }
        for (key, value) in mapping {
            switch key.string {
            case "custom_dir": customDirectory = try value.text(for: "custom_dir")
            case "accent":
                let color = try value.text(for: "accent")
                // It becomes part of a style sheet, where other characters could end the line.
                guard color.wholeMatch(of: /[#\w(),.%\/ \-]+/) != nil else { throw .init(value, "'accent' has to be a color such as \"#7c3aed\"") }
                accent = color
            default: throw .init(key, "unknown setting '\(key.string ?? "")' in 'theme'; use 'custom_dir' or 'accent'")
            }
        }
    }
}

extension SnippetStyle {
    fileprivate init(_ node: Node) throws(Configuration.Problem) {
        guard let mapping = node.mapping else {
            throw .init(node, "'snippets' has to contain settings such as 'documentation_comments: true'")
        }
        self.init()
        for (key, value) in mapping {
            switch key.string {
            case "documentation_comments": documentationComments = try value.bool(for: "documentation_comments")
            case "hide_access_levels":
                guard let items = value.sequence else { throw .init(value, "'hide_access_levels' has to be a list such as [package]") }
                for item in items {
                    let text = try item.text(for: "hide_access_levels")
                    do throws(DoxieDocsError) {
                        hiddenAccessLevels.insert(try SnippetStyle.accessLevel(text))
                    } catch {
                        throw .init(item, error.description)
                    }
                }
            default:
                throw .init(key, "unknown setting '\(key.string ?? "")' in 'snippets'; use 'documentation_comments' or 'hide_access_levels'")
            }
        }
    }
}

extension Configuration.Book {
    fileprivate init(_ node: Node) throws(Configuration.Problem) {
        guard let mapping = node.mapping else { throw .init(node, "'book' has to contain settings such as 'author: Jane Doe'") }
        for (key, value) in mapping {
            switch key.string {
            case "title": title = try value.text(for: "title")
            case "author": author = try value.text(for: "author")
            case "cover": cover = try value.text(for: "cover")
            default: throw .init(key, "unknown setting '\(key.string ?? "")' in 'book'; use 'title', 'author', or 'cover'")
            }
        }
    }
}

extension Node {
    fileprivate func bool(for key: String) throws(Configuration.Problem) -> Bool {
        guard let bool else { throw .init(self, "'\(key)' has to be true or false") }
        return bool
    }

    fileprivate func text(for key: String) throws(Configuration.Problem) -> String {
        guard let text = string, !text.isEmpty else { throw .init(self, "'\(key)' has to be a text") }
        return text
    }
}

extension Configuration.Problem {
    fileprivate init(_ node: Node, _ message: String) { self.init(line: node.mark?.line ?? 1, message: message) }

    fileprivate init(_ error: YamlError) {
        switch error {
        case .scanner(_, let problem, let mark, _), .parser(_, let problem, let mark, _), .composer(_, let problem, let mark, _):
            self.init(line: mark.line, message: problem)
        default:
            self.init(line: 1, message: "\(error)")
        }
    }
}
