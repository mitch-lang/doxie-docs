import DoxieDocsCore
import Foundation

/// Writes the pages of one or more documentation archives as a static site.
struct Site {
    private let configuration: Configuration
    private let locations: Locations
    private let templates: Templates
    private let customDirectory: URL?
    /// The files of the custom directory that are copied to the site, with their place there.
    private let ownFiles: [(file: URL, path: String)]
    /// The files of `extra_css`, with their place on the site.
    private let styleSheets: [(file: URL, path: String)]
    private let sections: [Section]
    private let archives: [Archive]
    /// The archive that contains each page.
    private let owners: [String: Archive]

    /// The first page of a documentation set, with the tree of pages below it.
    private struct Section {
        var root: NavigationNode
        var path: String
        /// For each page, the positions of its ancestors and itself among their siblings.
        var trails: [String: [Int]]
    }

    /// Where the website puts a style sheet: with the other files of the theme if it is one of them, so that it stays next to the
    /// files that it refers to, such as fonts, or else in `assets`.
    static func address(ofStyleSheet file: URL, customDirectory: URL?) -> String {
        if let customDirectory, customDirectory.contains(file) { return DoxieDocsCore.path(of: file, in: customDirectory) }
        return "assets/\(file.lastPathComponent)"
    }

    /// The files of `extra_css`, with their place on the site, which the website copies there.
    ///
    /// - Parameters:
    ///   - root: The directory that the paths in the configuration are relative to.
    ///   - ownFiles: The files of the custom directory that the website copies.
    static func styleSheets(of configuration: Configuration, root: URL, customDirectory: URL?, ownFiles: [(file: URL, path: String)]) throws -> [(file: URL, path: String)] {
        try configuration.extraCSS.map { path in
            let file = root.appending(path)
            guard FileManager.default.fileExists(atPath: file.path), !isDirectory(file) else { throw DoxieDocsError("'extra_css': there is no file \(file.path)") }
            if file.isSymbolicLink { throw DoxieDocsError("'extra_css': \(file.path) is a symbolic link; replace it with the file itself") }
            let path = address(ofStyleSheet: file, customDirectory: customDirectory)
            if let customDirectory, customDirectory.contains(file), !ownFiles.contains(where: { $0.path == path }) {
                throw DoxieDocsError("'extra_css': \(path) is not copied to the site with the other files of 'custom_dir'; its path must not contain symbolic links or names that start with a dot, and has to match in upper and lower case")
            }
            return (file, path)
        }
    }

    /// - Parameter root: The directory that the paths in the configuration are relative to.
    init(_ configuration: Configuration, root: URL, archives: [Archive]) throws {
        self.configuration = configuration
        locations = Locations(directoryURLs: configuration.directoryURLs)
        let customDirectory = configuration.theme.customDirectory.map(root.appending)
        if let customDirectory, !isDirectory(customDirectory) { throw DoxieDocsError("'custom_dir': there is no directory \(customDirectory.path)") }
        self.customDirectory = customDirectory
        let ownFiles = customDirectory.map(Self.ownFiles) ?? []
        self.ownFiles = ownFiles
        templates = try Templates(customDirectory: customDirectory)
        styleSheets = try Self.styleSheets(of: configuration, root: root, customDirectory: customDirectory, ownFiles: ownFiles)
        var owners: [String: Archive] = [:]
        for archive in archives {
            for path in archive.pages.keys.sorted() {
                if let other = owners[path] {
                    throw DoxieDocsError("\(other.url.lastPathComponent) and \(archive.url.lastPathComponent) both contain the page \(path)")
                }
                owners[path] = archive
            }
        }
        self.archives = archives
        self.owners = owners
        sections = archives.flatMap(\.navigation).map { Section(root: $0, path: $0.path!, trails: $0.trails()) }
    }

    /// - Parameter search: Whether the site gets a search index.
    /// - Returns: What is missing or broken on the site, the links to files of the search index, which Pagefind writes
    ///   afterwards, for ``brokenSearchLinks(_:in:)``, and the scripts and style sheets of the pages.
    func write(to directory: URL, search: Bool) throws -> (pages: Int, warnings: [String], searchLinks: SearchLinks, resources: Set<Resource>) {
        var warnings = archives.flatMap(\.tutorials).map { "\($0): tutorials are not supported" }
        var files: [(page: String, file: String)] = []
        var summaries: [String: String] = [:]

        // Reads all pages a second time, so only if necessary.
        lazy var externalLinks = externalLinks()

        for path in owners.keys.sorted() {
            let (page, renderer) = try page(at: path, search: search) { externalLinks[$0] }
            if let layout = page.custom["layout"], page.layout != layout {
                warnings.append("\(path): there is no layout '\(layout)'; the layouts are \(templates.layouts.joined(separator: ", "))")
            }
            summaries[path] = page.description
            try write(templates.render(page), to: directory.appendingPathComponent(locations.file(of: path)))
            warnings += renderer.warnings.map { "\(path): \($0)" }
            files += renderer.files.sorted().map { (path, $0) }
        }
        try write(home(summaries, search: search), to: directory.appendingPathComponent(locations.file(of: "/")))
        try write(notFound(search: search), to: directory.appendingPathComponent("404.html"))
        if let sitemap = sitemap() { try write(sitemap.source, to: directory.appendingPathComponent("sitemap.xml")) }
        try write(String(decoding: PackageResources.doxiedocs_css, as: UTF8.self), to: directory.appendingPathComponent("assets/doxiedocs.css"))
        try write(String(decoding: PackageResources.doxiedocs_js, as: UTF8.self), to: directory.appendingPathComponent("assets/doxiedocs.js"))
        for archive in archives {
            for (path, file) in archive.files().sorted(by: { $0.path < $1.path }) { warnings += try copy(file, to: path, in: directory) }
        }
        for (file, path) in ownFiles { warnings += try copy(file, to: path, in: directory, replace: true) }
        for (file, path) in styleSheets where customDirectory?.contains(file) != true {
            warnings += try copy(file, to: path, in: directory)
        }

        // Not 'fileExists', which ignores the case on a Mac, but not where the site will be.
        let written = Set(contents(of: directory).files.map { DoxieDocsCore.path(of: $0, in: directory) })
        // A link leads to a download, so that it is checked with the other links.
        for (page, file) in files where !written.contains(file) && !file.hasPrefix("downloads/") { warnings.append("\(page): the file \(file) is missing") }
        let links = try brokenLinks(in: directory, files: written, search: search)
        return (owners.count, warnings + links.warnings, links.searchLinks, links.resources)
    }

    /// The pages that link to each file of the search index, such as `pagefind/pagefind-ui.css`.
    typealias SearchLinks = [String: Set<String>]

    /// A script, or what a `<link>` of a page names, such as a style sheet.
    struct Resource: Hashable {
        var address: String
        /// The file of this site that the address leads to from the page, or `nil` if it leads to another site.
        var file: String?
        /// Whether the browser loads it as it opens the page.
        var loadsWithThePage: Bool
    }

    /// The links to files that the search index does not have, once Pagefind has written it.
    func brokenSearchLinks(_ links: SearchLinks, in directory: URL) -> [String] {
        guard !links.isEmpty else { return [] }
        let index = Set(contents(of: directory.appendingPathComponent("pagefind")).files.map { DoxieDocsCore.path(of: $0, in: directory) })
        let problems = links.filter { !index.contains($0.key) }.map { ("a link leads to /\($0.key), which is not on this site", $0.value) }
        return Self.warnings(Dictionary(uniqueKeysWithValues: problems))
    }

    /// The pages with each problem, one warning per page.
    private static func warnings(_ problems: [String: Set<String>]) -> [String] {
        problems.flatMap { problem, pages in
            let warnings = pages.sorted().map { "\($0): \(problem)" }
            // A mistake in a template is on all pages.
            return warnings.count > 10 ? ["\(warnings[0]) (and \(warnings.count - 1) more pages)"] : warnings
        }.sorted()
    }

    /// Follows the links on the finished pages, because a template or a file of the theme can add and leave out links and headings.
    ///
    /// - Parameter search: Whether Pagefind writes files into `pagefind` later. The links to those that are not there yet are left
    ///   for then.
    private func brokenLinks(
        in directory: URL, files: Set<String>, search: Bool
    ) throws -> (warnings: [String], searchLinks: SearchLinks, resources: Set<Resource>) {
        let paths = Dictionary(uniqueKeysWithValues: owners.keys.map { (locations.file(of: $0), $0) })
        func isPage(_ file: String) -> Bool { [".html", ".htm"].contains(where: file.lowercased().hasSuffix) }
        /// Without the way to the site, or `nil` for something else on the same domain.
        func local(_ url: String) -> String? {
            guard url.hasPrefix("/") else { return url }
            return url.hasPrefix(configuration.basePath) ? "/" + url.dropFirst(configuration.basePath.count) : nil
        }
        var problems: [String: Set<String>] = [:]
        func report(_ problem: String, on file: String) { problems[problem, default: []].insert(paths[file] ?? file) }
        var searchLinks: SearchLinks = [:]
        var resources: Set<Resource> = []

        var ids: [String: Set<String>] = [:]
        var links: [(file: String, target: String, anchor: String)] = []
        for file in files where isPage(file) {
            let html = HTMLScanner(try Data(contentsOf: directory.appendingPathComponent(file)))
            ids[file] = html.ids
            var start: String? = file
            if var base = html.base {
                if let site = configuration.siteURL, base.hasPrefix(site) { base = configuration.basePath + base.dropFirst(site.count) }
                start = local(base).flatMap { locations.localLink($0, from: file) }?.file
            }
            for resource in html.resources {
                let link = start.flatMap { start in local(resource.address).flatMap { locations.localLink($0, from: start) } }
                resources.insert(Resource(address: resource.address, file: link?.file, loadsWithThePage: resource.loadsWithThePage))
            }
            guard let start else { continue }
            for url in html.links {
                guard let link = local(url).flatMap({ locations.localLink($0, from: start) }) else { continue }
                // A server shows this page at any address.
                if start == "404.html", let first = url.first, !"/#?".contains(first) {
                    report("the link '\(url)' only works at the top of the site; write '{{root}}' in front of it", on: file)
                    continue
                }
                guard let target = [link.file, link.file + "/index.html"].first(where: files.contains) else {
                    // Unless Pagefind writes it later.
                    if search, link.file.hasPrefix("pagefind/") {
                        searchLinks[link.file, default: []].insert(paths[file] ?? file)
                        continue
                    }
                    report("a link leads to /\(link.file), which is not on this site", on: file)
                    continue
                }
                // Without a name, or with this one, a browser goes to the top of the page.
                if let anchor = link.anchor, !anchor.isEmpty, anchor.lowercased() != "top", isPage(target) { links.append((file, target, anchor)) }
            }
        }
        // Markdown elsewhere, such as on GitHub, names the same heading 'trade-offs' instead of DocC's 'Trade-offs'.
        func comparable(_ name: String) -> String { String(name.lowercased().filter { $0.isLetter || $0.isNumber }) }
        for (file, target, anchor) in links where ids[target]?.contains(anchor) != true {
            let similar = ids[target, default: []].filter { !comparable(anchor).isEmpty && comparable($0) == comparable(anchor) }
            let hint = similar.count == 1 ? "; use '\(similar.first!)'" : ""
            report("there is no heading '\(anchor)' on \(target == file ? "this page" : paths[target] ?? target)\(hint)", on: file)
        }
        return (Self.warnings(problems), searchLinks, resources)
    }

    static func ownFiles(of directory: URL) -> [(file: URL, path: String)] {
        contents(of: directory).files.filter { $0.pathExtension != Templates.fileExtension }.map { ($0, path(of: $0, in: directory)) }
    }

    private func externalLinks() -> [String: Reference] {
        DoxieDocsSite.externalLinks(in: owners.sorted { $0.key < $1.key }.map { $1.pages[$0]! })
    }

    private func write(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    /// - Returns: A warning if `file` is a symbolic link. It could lead to private files, if the archive is from somebody else.
    private func copy(_ file: URL, to path: String, in directory: URL, replace: Bool = false) throws -> [String] {
        if file.isSymbolicLink {
            return ["\(path) is a symbolic link, which is left out; replace it with the file itself"]
        }
        let copy = directory.appendingPathComponent(path)
        if FileManager.default.fileExists(atPath: copy.path) {
            if FileManager.default.contentsEqual(atPath: file.path, andPath: copy.path) { return [] }
            guard replace else { throw DoxieDocsError("there are different files for \(path) on the site, such as \(file.path)") }
            if isDirectory(copy) { throw DoxieDocsError("\(file.path) would replace the directory \(path) of the site; give it another name") }
            try FileManager.default.removeItem(at: copy)
        }
        try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: file, to: copy)
        return []
    }
}

extension String {
    fileprivate var nonEmpty: String? { isEmpty ? nil : self }
}

// MARK: - The parts that all pages share

extension Site {
    /// What does not depend on the content of the page.
    /// The IDs on a page as the website writes it, also those of the templates, if the website has the page.
    func ids(onPage path: String, findLink: @escaping (String) -> Reference?) throws -> Set<String>? {
        guard owners[path] != nil else { return nil }
        // A file of the theme can take the place of the page, unless it is a symbolic link, which the website leaves out.
        if let own = ownFiles.first(where: { $0.path == locations.file(of: path) && !$0.file.isSymbolicLink }) {
            return HTMLScanner(try Data(contentsOf: own.file)).ids
        }
        let (page, _) = try page(at: path, search: configuration.search, findLink: findLink)
        return HTMLScanner(Data(templates.render(page).utf8)).ids
    }

    /// The IDs on a page that the website makes itself, such as `404.html`, or `nil` for another file.
    func ids(ofGeneratedFile file: String, findLink: @escaping (String) -> Reference?) throws -> Set<String>? {
        let html: String
        switch file {
        case "404.html":
            html = notFound(search: configuration.search)
        case locations.file(of: "/"):
            // It shows the summaries of the documentation sets, if there is more than one.
            var summaries: [String: String] = [:]
            for section in sections where sections.count > 1 {
                summaries[section.path] = try page(at: section.path, search: configuration.search, findLink: findLink).0.description
            }
            html = home(summaries, search: configuration.search)
        default:
            return nil
        }
        return HTMLScanner(Data(html.utf8)).ids
    }

    /// A page of the documentation, ready for its template.
    private func page(at path: String, search: Bool, findLink: @escaping (String) -> Reference?) throws -> (Page, PageRenderer) {
        let node = try decode(RenderNode.self, from: owners[path]!.pages[path]!)
        let renderer = PageRenderer(path: path, node: node, locations: locations, hasPage: { owners[$0] != nil }, findLink: findLink)
        var page = page(path, search: search)
        (page.intro, page.content) = renderer.render()
        page.title = node.metadata.title
        page.description = renderer.summary().nonEmpty
        page.image = renderer.cardImage()
        page.trail = renderer.trail()
        page.breadcrumbs = renderer.breadcrumbs()
        page.toc = renderer.toc()
        page.mermaid = renderer.hasDiagrams ? mermaid(page.root) : nil
        page.custom = node.metadata.customMetadata ?? [:]
        page.layout = node.kind == "symbol" ? "symbol" : "article"
        if let layout = page.custom["layout"], templates.layouts.contains(layout) { page.layout = layout }
        return (page, renderer)
    }

    private func page(_ path: String, search: Bool) -> Page {
        var page = Page()
        page.site_name = configuration.siteName
        page.site_url = configuration.siteURL
        page.root = locations.link(from: path, toPage: "/")
        // With 'directory_urls: false', the link to the first page ends with its file.
        if page.root.hasSuffix("index.html") { page.root.removeLast("index.html".count) }
        page.path = address(path)
        page.sidebar = sidebar(path)
        page.stylesheets = styleSheets.map { locations.link(from: "/", toFile: $0.path) }
        page.accent = configuration.theme.accent
        page.search = search
        return page
    }

    /// The address of a page, relative to the top of the site.
    private func address(_ path: String) -> String {
        let link = locations.link(from: "/", toPage: path)
        return link == "./" || path == "/" ? "" : link
    }

    /// Lists the documentation sets, or leads to the only one.
    private func home(_ summaries: [String: String], search: Bool) -> String {
        if sections.count == 1 {
            let link = locations.link(from: "/", toPage: sections[0].path)
            let html: HTML = """
            <!DOCTYPE html>
            <html lang="en">
            <head>
            <meta charset="utf-8">
            <title>\(configuration.siteName)</title>
            <meta http-equiv="refresh" content="0; url=\(link)">
            </head>
            <body><a href="\(link)">\(sections[0].root.title)</a></body>
            </html>

            """
            return html.source
        }
        let items = sections.map { section -> HTML in
            let paragraph: HTML = summaries[section.path].map { "\n<p>\($0)</p>" } ?? ""
            return "<li><a href=\"\(locations.link(from: "/", toPage: section.path))\">\(section.root.title)</a>\(paragraph)</li>\n"
        }
        var page = page("/", search: search)
        page.layout = "landing"
        page.intro = "<h1>\(configuration.siteName)</h1>\n"
        page.content = "<ul class=\"links detailedGrid\">\n\(items.joined())</ul>\n"
        return templates.render(page)
    }

    /// A server shows this page at any address, so relative links would not work.
    private func notFound(search: Bool) -> String {
        var page = page("/", search: search)
        page.layout = "not-found"
        page.title = "Page not found"
        page.path = nil
        page.sidebar = ""
        page.root = configuration.basePath
        return templates.render(page)
    }

    /// The addresses of all pages, for search engines. These have to be complete.
    private func sitemap() -> HTML? {
        guard let site = configuration.siteURL else { return nil }
        let paths = (sections.count == 1 ? [] : ["/"]) + owners.keys.sorted()
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
        \(paths.map { "<url><loc>\(site + address($0))</loc></url>\n" as HTML }.joined())</urlset>

        """
    }

    /// Mermaid from the theme directory if it is there, or else from a public server.
    private func mermaid(_ root: String) -> String {
        let file = "assets/mermaid/mermaid.esm.min.mjs"
        if let customDirectory, FileManager.default.fileExists(atPath: customDirectory.appendingPathComponent(file).path) { return root + file }
        return "https://cdn.jsdelivr.net/npm/mermaid@12.4.1/dist/mermaid.esm.min.mjs"
    }

    /// The documentation sets, and the pages next to and above the current one.
    ///
    /// A page does not list the whole tree. Otherwise, the size of a site would grow with the square of its pages.
    private func sidebar(_ path: String) -> HTML {
        let items = sections.map { section in
            item(section.root, trail: section.trails[path].map { $0[...] }, current: path)
        }
        return "<ul>\n\(items.joined())</ul>\n"
    }

    /// - Parameter trail: The way from `node` to the current page, or `nil` if it is not below `node`.
    private func item(_ node: NavigationNode, trail: ArraySlice<Int>?, current: String) -> HTML {
        guard let path = node.path else { return "<li class=\"group\">\(node.title)</li>\n" }
        guard owners[path] != nil else { return "" }
        var children: HTML = ""
        if let trail, let nodes = node.children, !nodes.isEmpty {
            children = "\n<ul>\n\(nodes.enumerated().map { item($1, trail: $0 == trail.first ? trail.dropFirst() : nil, current: current) }.joined())</ul>\n"
        }
        let marker: HTML = trail?.isEmpty == true ? " aria-current=\"page\"" : ""
        return "<li><a href=\"\(locations.link(from: current, toPage: path))\"\(marker)>\(node.title)</a>\(children)</li>\n"
    }
}

extension NavigationNode {
    /// The shortest way to each page, because a page can be part of several topic groups.
    fileprivate func trails() -> [String: [Int]] {
        var trails: [String: [Int]] = [:]
        var queue: [(node: NavigationNode, trail: [Int])] = [(self, [])]
        while !queue.isEmpty {
            var next: [(NavigationNode, [Int])] = []
            for (node, trail) in queue {
                if let path = node.path {
                    if trails[path] != nil { continue }
                    trails[path] = trail
                }
                next += (node.children ?? []).enumerated().map { ($1, trail + [$0]) }
            }
            queue = next
        }
        return trails
    }
}
