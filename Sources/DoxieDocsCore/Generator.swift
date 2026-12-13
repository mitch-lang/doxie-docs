import Foundation

/// Resolves the `@Snippet` references of documentation catalogs against production sources.
///
/// The result is a snippet symbol graph inside each catalog, the format that swift-docc-plugin creates for a package's
/// `Snippets` directory. DocC finds it there by itself, so the articles are never rewritten.
package final class Generator {
    package static let outputName = "DoxieDocs.symbols.json"

    private let root: URL
    private let modules: [String: URL]
    private let sources: [String: [URL]]
    private let links: SourceLinks?
    private let style: SnippetStyle
    private lazy var index = Result { () throws(DoxieDocsError) in try SymbolIndex(modules: modules, sources: sources, root: root) }
    /// The files that articles showed last, so that several excerpts of one file read and parse it once. Only a few
    /// are kept, however many files the articles show.
    private var recentFiles: [(url: URL, lines: FileLines)] = []
    private static let recentFileLimit = 8

    /// - Parameters:
    ///   - root: The directory that file paths in articles are relative to.
    ///   - modules: The source directory of each module, relative to `root` or absolute.
    ///   - sources: The Swift files of a module, if it does not consist of all that are in its directory.
    ///   - style: How snippets show code.
    package init(
        root: URL, modules: [String: String], sources: [String: [String]] = [:], links: SourceLinks?, style: SnippetStyle = SnippetStyle()
    ) throws(DoxieDocsError) {
        func url(_ path: String) -> URL { path.hasPrefix("/") ? URL(fileURLWithPath: path) : root.appendingPathComponent(path) }
        self.root = root
        self.links = links
        self.style = style
        self.modules = modules.mapValues(url)
        self.sources = sources.mapValues { $0.map(url) }
        for (module, directory) in self.modules.sorted(by: { $0.key < $1.key }) where !isDirectory(directory) {
            throw DoxieDocsError("the directory of module '\(module)' does not exist: \(directory.path)")
        }
    }

    /// SwiftPM's default layout: every directory in `Sources` is a module.
    package static func packageModules(root: URL) -> [String: String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Sources").path)) ?? []
        let directories = names.filter { !$0.hasPrefix(".") && isDirectory(root.appendingPathComponent("Sources/\($0)")) }
        return Dictionary(uniqueKeysWithValues: directories.map { ($0, "Sources/\($0)") })
    }

    /// The documentation catalogs inside the modules.
    package func catalogs() -> [URL] {
        modules.keys.sorted().flatMap { contents(of: modules[$0]!).catalogs }
    }

    package struct Outcome {
        /// One `file:line: error: message` per reference that could not be resolved.
        package var errors: [String] = []
        package var notes: [String] = []
        package var snippets = 0
    }

    /// Writes `DoxieDocs.symbols.json` into the catalog.
    ///
    /// If any reference fails there is no such file afterwards, so that DocC cannot show old code.
    package func generate(for catalog: URL) throws -> Outcome {
        let output = catalog.appendingPathComponent(Self.outputName)
        do {
            let (snippets, outcome) = try resolveReferences(in: catalog)
            if !outcome.errors.isEmpty || snippets.isEmpty {
                try? FileManager.default.removeItem(at: output)
            } else {
                let data = try encode(snippets)
                // An unchanged file keeps its date, so that Xcode does not build the documentation again.
                if (try? Data(contentsOf: output)) != data { try data.write(to: output, options: .atomic) }
            }
            return outcome
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }

    /// The files that articles in `catalog` show by their path. They may not exist.
    package static func filesShown(in catalog: URL, root: URL) -> [URL] {
        articles(in: catalog).flatMap { article in
            findSnippetDirectives(in: (try? String(contentsOf: article, encoding: .utf8)) ?? "").compactMap { _, result in
                guard let path = (try? result.get())?.arguments["path"], case .file(let file, _)? = try? Reference(path) else { return nil }
                let url = root.appendingPathComponent(file)
                return url.lastPathComponent == outputName ? nil : url
            }
        }
    }

    private static func articles(in catalog: URL) -> [URL] {
        contents(of: catalog).files.filter { ["md", "tutorial"].contains($0.pathExtension) }
    }

    private struct Snippet {
        var authoredPath: String
        var excerpt: Excerpt
        var link: String?
    }

    private func resolveReferences(in catalog: URL) throws -> (snippets: [String: Snippet], outcome: Outcome) {
        guard catalog.pathExtension == "docc", isDirectory(catalog) else {
            throw DoxieDocsError("\(catalog.path) is not a documentation catalog")
        }
        var snippets: [String: Snippet] = [:]
        var outcome = Outcome()
        var unlinked: Set<String> = []
        for article in Self.articles(in: catalog) {
            for (line, result) in findSnippetDirectives(in: try String(contentsOf: article, encoding: .utf8)) {
                do throws(DoxieDocsError) {
                    let arguments = try result.get().arguments
                    guard let path = arguments["path"] else { throw DoxieDocsError("missing argument 'path'") }
                    let name = snippetName(path)
                    if try isPackageSnippet(name) { continue }
                    if let slice = arguments["slice"] { throw DoxieDocsError("write '\(path)#\(slice)' instead of using 'slice'") }
                    if let unknown = arguments.keys.filter({ $0 != "path" }).sorted().first { throw DoxieDocsError("unknown argument '\(unknown)'") }
                    if let known = snippets[name] {
                        if known.authoredPath == path { continue }
                        throw DoxieDocsError("DocC cannot tell '\(path)' and '\(known.authoredPath)' apart; refer to one of them by symbol")
                    }
                    let excerpt = try resolve(Reference(path))
                    let link = links?.link(to: excerpt)
                    if links != nil, link == nil { unlinked.insert(DoxieDocsCore.path(of: excerpt.file, in: root)) }
                    snippets[name] = Snippet(authoredPath: path, excerpt: excerpt, link: link)
                } catch {
                    outcome.errors.append("\(article.path):\(line): error: \(error)")
                }
            }
        }
        outcome.snippets = snippets.count
        outcome.notes = unlinked.sorted().map { "no link to \($0), because it differs from the last commit" }
        return (snippets, outcome)
    }

    private func resolve(_ reference: Reference) throws(DoxieDocsError) -> Excerpt {
        switch reference {
        case .symbol(let symbol, let part):
            return try index.get().resolve(symbol).excerpt(part, style: style)
        case .file(let path, let selection):
            // It would contain itself, and grow each time.
            if root.appendingPathComponent(path).lastPathComponent == Self.outputName { throw DoxieDocsError("dxd generates '\(path)', so an article cannot show it") }
            let url = root.appendingPathComponent(path)
            return try Excerpt(of: selection, in: lines(of: url, path: path), file: url, path: path)
        }
    }

    /// Keyed by the path as written, so that each spelling of a path is read, and fails if it is wrong.
    private func lines(of url: URL, path: String) throws(DoxieDocsError) -> FileLines {
        if let index = recentFiles.firstIndex(where: { $0.url == url }) {
            let file = recentFiles.remove(at: index)
            recentFiles.append(file)
            return file.lines
        }
        let lines = try Excerpt.lines(of: url, path: path, style: style)
        recentFiles.append((url, lines))
        if recentFiles.count > Self.recentFileLimit { recentFiles.removeFirst() }
        return lines
    }

    /// Whether swift-docc-plugin provides this snippet, because it is a file in the package's `Snippets` directory.
    private func isPackageSnippet(_ name: String) throws(DoxieDocsError) -> Bool {
        let location = root.appendingPathComponent("Snippets/\(name)")
        let siblings = (try? FileManager.default.contentsOfDirectory(atPath: location.deletingLastPathComponent().path)) ?? []
        guard siblings.contains(where: { ($0 as NSString).deletingPathExtension == location.lastPathComponent && $0.contains(".") }) else {
            return false
        }
        if !name.contains("/"), let declaration = try? index.get().resolve(name) {
            throw DoxieDocsError("'\(name)' is both a file in 'Snippets' and a declaration; write '\(declaration.reference)' for the declaration, or rename the file")
        }
        return true
    }
}

/// The name under which DocC looks up an authored path: without empty components, and without a leading `Snippets/` or
/// `<package>/Snippets/`. See `SnippetResolver` in swift-docc.
func snippetName(_ path: String) -> String {
    var components = path.split(separator: "/")
    if let prefix = components.prefix(2).lastIndex(of: "Snippets"), prefix + 1 < components.count {
        components.removeFirst(prefix + 1)
    }
    return components.joined(separator: "/")
}

extension Generator {
    private func encode(_ snippets: [String: Snippet]) throws -> Data {
        let symbols = snippets.sorted { $0.key < $1.key }.map { name, snippet -> [String: Any] in
            var code: [String: Any] = ["lines": snippet.excerpt.code, "slices": [String: Any]()]
            let language = snippet.excerpt.file.pathExtension.lowercased()
            if !language.isEmpty { code["language"] = language }
            return [
                "kind": ["identifier": "swift.snippet", "displayName": "Snippet"],
                "identifier": ["precise": "$snippet__DoxieDocs.\(name)", "interfaceLanguage": "swift"],
                "pathComponents": ["Snippets"] + name.split(separator: "/").map(String.init),
                "names": ["title": name],
                // DocC shows this text above the code.
                "docComment": ["lines": snippet.link.map { [["text": $0]] } ?? []],
                "accessLevel": "public",
                "snippet": code,
            ]
        }
        return try JSONSerialization.data(withJSONObject: [
            "metadata": ["formatVersion": ["major": 0, "minor": 1, "patch": 0], "generator": "DoxieDocs"] as [String: Any],
            "module": ["name": "Snippets", "platform": [String: Any](), "isVirtual": true] as [String: Any],
            "symbols": symbols,
            "relationships": [Any](),
        ] as [String: Any], options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes])
    }
}
