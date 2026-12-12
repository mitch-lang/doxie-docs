import DoxieDocsCore
import Foundation

/// Writes the pages of one or more documentation archives as a static site.
struct Site {
    private static let styleSheet = "assets/doxiedocs.css"

    private let configuration: Configuration
    private let locations: Locations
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

    init(_ configuration: Configuration, archives: [Archive]) throws {
        self.configuration = configuration
        locations = Locations(directoryURLs: configuration.directoryURLs)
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

    /// - Returns: What is missing or broken on the site.
    func write(to directory: URL) throws -> (pages: Int, warnings: [String]) {
        var warnings = archives.flatMap(\.tutorials).map { "\($0): tutorials are not supported" }
        var anchors: [String: Set<String>] = [:]
        var links: [(page: String, link: PageRenderer.AnchorLink)] = []
        var localLinks: [(page: String, link: Locations.LocalLink)] = []
        var files: [(page: String, file: String)] = []
        var summaries: [String: String] = [:]

        // Reads all pages a second time, so only if necessary.
        lazy var externalLinks = externalLinks()

        for (path, archive) in owners.sorted(by: { $0.key < $1.key }) {
            let node = try decode(RenderNode.self, from: archive.pages[path]!)
            let renderer = PageRenderer(path: path, node: node, locations: locations) { owners[$0] != nil } findLink: { externalLinks[$0] }
            let content = renderer.render()
            summaries[path] = renderer.summary()
            try write(page(path, title: node.metadata.title, description: summaries[path], """
            \(renderer.breadcrumbs())<article>
            \(content)</article>

            """), to: directory.appendingPathComponent(locations.file(of: path)))
            warnings += renderer.warnings.map { "\(path): \($0)" }
            anchors[path] = renderer.anchors
            links += renderer.anchorLinks.map { (path, $0) }
            localLinks += renderer.localLinks.map { (path, $0) }
            files += renderer.files.sorted().map { (path, $0) }
        }
        try write(home(summaries), to: directory.appendingPathComponent(locations.file(of: "/")))
        try write(String(decoding: PackageResources.doxiedocs_css, as: UTF8.self), to: directory.appendingPathComponent(Self.styleSheet))
        for archive in archives {
            for folder in ["images", "videos", "downloads"] {
                warnings += try copy(archive.url.appendingPathComponent(folder), to: directory.appendingPathComponent(folder)).map {
                    "\(folder)/\($0) is a symbolic link, which is left out; replace it with the file itself"
                }
            }
        }

        // Not 'fileExists', which ignores the case on a Mac, but not where the site will be.
        let written = Set(contents(of: directory).files.map { DoxieDocsCore.path(of: $0, in: directory) })
        for (page, file) in files where !written.contains(file) { warnings.append("\(page): the file \(file) is missing") }
        let pages = Dictionary(uniqueKeysWithValues: owners.keys.map { (locations.file(of: $0), $0) })
        for (page, link) in localLinks {
            guard let file = [link.file, link.file + "/index.html"].first(where: written.contains) else {
                warnings.append("\(page): the link '\(link.url)' leads to nothing on this site")
                continue
            }
            // Without a name, or with this one, a browser goes to the top of the page.
            if let anchor = link.anchor, !anchor.isEmpty, anchor.lowercased() != "top", let target = pages[file] {
                links.append((page, PageRenderer.AnchorLink(path: target, anchor: anchor)))
            }
        }
        for (page, link) in links where anchors[link.path]?.contains(link.anchor) != true {
            warnings.append("\(page): there is no heading '\(link.anchor)' on \(link.path)")
        }
        return (owners.count, warnings)
    }

    private func externalLinks() -> [String: Reference] {
        var links: [String: Reference] = [:]
        for (path, archive) in owners.sorted(by: { $0.key < $1.key }) {
            let references = (try? decode(RenderNode.self, from: archive.pages[path]!))?.references ?? [:]
            for case (let identifier, .link(let url, let title, let content)) in references where links[identifier] == nil {
                links[identifier] = .link(url: url, title: title, content: content)
            }
        }
        return links
    }

    private func write(_ html: HTML, to file: URL) throws { try write(html.source, to: file) }

    private func write(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    /// - Returns: The symbolic links in `source`. They could lead to private files, if the archive is from somebody else.
    private func copy(_ source: URL, to target: URL) throws -> [String] {
        guard isDirectory(source) else { return [] }
        var links: [String] = []
        for file in contents(of: source).files {
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) != nil {
                links.append(path(of: file, in: source))
                continue
            }
            let copy = target.appendingPathComponent(path(of: file, in: source))
            if FileManager.default.fileExists(atPath: copy.path) {
                if FileManager.default.contentsEqual(atPath: file.path, andPath: copy.path) { continue }
                throw DoxieDocsError("two documentation sets contain different files named \(path(of: file, in: source))")
            }
            try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: file, to: copy)
        }
        return links
    }
}

// MARK: - The parts that all pages share

extension Site {
    private func page(_ path: String, title: String?, description: String? = nil, _ content: HTML) -> HTML {
        var head: HTML = ""
        if let description, !description.isEmpty { head += "<meta name=\"description\" content=\"\(description)\">\n" }
        if let url = configuration.siteURL {
            let address = locations.link(from: "/", toPage: path)
            head += "<link rel=\"canonical\" href=\"\(url + (address == "./" ? "" : address))\">\n"
        }
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(title.map { "\($0) | " } ?? "")\(configuration.siteName)</title>
        \(head)<link rel="stylesheet" href="\(locations.link(from: path, toFile: Self.styleSheet))">
        </head>
        <body>
        <header><a href="\(locations.link(from: path, toPage: "/"))">\(configuration.siteName)</a></header>
        <nav class="sidebar" aria-label="Pages">
        \(sidebar(path))</nav>
        <main>
        \(content)</main>
        </body>
        </html>

        """
    }

    /// Lists the documentation sets, or leads to the only one.
    private func home(_ summaries: [String: String]) -> HTML {
        if sections.count == 1 {
            let link = locations.link(from: "/", toPage: sections[0].path)
            return """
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
        }
        let items = sections.map { section -> HTML in
            let summary = summaries[section.path] ?? ""
            let paragraph: HTML = summary.isEmpty ? "" : "\n<p>\(summary)</p>"
            return "<li><a href=\"\(locations.link(from: "/", toPage: section.path))\">\(section.root.title)</a>\(paragraph)</li>\n"
        }
        return page("/", title: nil, """
        <article>
        <h1>\(configuration.siteName)</h1>
        <ul class="links list">
        \(items.joined())</ul>
        </article>

        """)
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
