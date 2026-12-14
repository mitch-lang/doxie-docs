import DoxieDocsCore
import Foundation

/// Writes documentation as a book: one Markdown file in the order of the topic groups, with the images that it shows.
///
/// [Pandoc](https://pandoc.org) turns it into an EPUB or a PDF.
struct Book {
    static let fileName = "book.md"
    static let styleSheet = "book.css"
    static let filter = "book.lua"

    private let configuration: Configuration
    private let root: URL
    private let archives: [Archive]
    /// The archive that contains each page.
    private let owners: [String: Archive]
    private let symbols: Bool

    /// - Parameters:
    ///   - root: The directory that the paths in the configuration are relative to.
    ///   - symbols: Whether the pages of symbols are chapters too, and not only articles.
    init(_ configuration: Configuration, root: URL, archives: [Archive], symbols: Bool) throws {
        var owners: [String: Archive] = [:]
        for archive in archives {
            for path in archive.pages.keys.sorted() {
                if let other = owners[path] {
                    throw DoxieDocsError("\(other.url.lastPathComponent) and \(archive.url.lastPathComponent) both contain the page \(path)")
                }
                owners[path] = archive
            }
        }
        self.configuration = configuration
        self.root = root
        self.archives = archives
        self.owners = owners
        self.symbols = symbols
    }

    struct Result {
        var chapters = 0
        /// The code of each Mermaid diagram. The book shows them as `diagrams/diagram-<number>.png`, from 1, if they are drawn.
        var diagrams: [String] = []
        var warnings: [String] = []
    }

    /// - Parameter drawsDiagrams: Whether Mermaid diagrams become pictures. Otherwise, they stay code.
    func write(to directory: URL, drawsDiagrams: Bool) throws -> Result {
        var result = Result()
        result.warnings = archives.flatMap(\.tutorials).map { "\($0): tutorials are not supported" }
        let chapters = try chapters()
        let index = BookIndex(chapters: chapters, pages: owners.keys, configuration: configuration, root: root, drawsDiagrams: drawsDiagrams)
        // Reads all pages a second time, so only if necessary.
        lazy var externalLinks = externalLinks(in: owners.sorted { $0.key < $1.key }.map { $1.pages[$0]! })
        // The IDs on a page that the book leaves out, as the website writes it.
        lazy var site = Swift.Result { try Site(configuration, root: root, archives: archives) }
        var ids: [String: Swift.Result<Set<String>?, any Error>] = [:]
        index.anchorsOnWebsite = { page in
            let found = ids[page] ?? Swift.Result { try site.get().ids(onPage: page) { externalLinks[$0] } }
            ids[page] = found
            return try found.get()
        }
        var generated: [String: Swift.Result<Set<String>?, any Error>] = [:]
        index.anchorsInGeneratedFile = { file in
            let found = generated[file] ?? Swift.Result { try site.get().ids(ofGeneratedFile: file) { externalLinks[$0] } }
            generated[file] = found
            return try found.get()
        }

        var text = try frontMatter(in: directory)
        var files: [(page: String, file: URL)] = []
        // Only the files in the archive's folders, which are all inside it. A link cannot tell apart two whose names differ only
        // in how their letters are encoded.
        var archiveFiles: [URL: [String: URL]] = [:]
        for archive in archives {
            var files: [String: URL] = [:]
            var ambiguous: Set<String> = []
            for (path, file) in archive.files() where files.updateValue(file, forKey: path) != nil { ambiguous.insert(path) }
            for path in ambiguous.sorted() {
                files[path] = nil
                result.warnings.append("\(archive.url.path) has more than one file named \(path), in different Unicode forms; the book leaves them out")
            }
            archiveFiles[archive.url] = files
        }
        // What the website contains, from all archives, and the files of its theme, which take their places.
        // The website leaves out symbolic links.
        let themeFiles = configuration.theme.customDirectory.map { directory in
            Site.ownFiles(of: root.appending(directory)).filter { !$0.file.isSymbolicLink }.map { ($0.path, $0.file) }
        } ?? []
        // The website leaves out a symbolic link, and copies a file of another archive there.
        let siteFiles = archives.reduce(into: [String: URL]()) { files, archive in
            files.merge(archiveFiles[archive.url]!) { first, later in first.isSymbolicLink && !later.isSymbolicLink ? later : first }
        }
            .merging(themeFiles) { _, theme in theme }
        for path in chapters {
            let archive = owners[path]!
            let available = archiveFiles[archive.url]!
            let node = try decode(RenderNode.self, from: archive.pages[path]!)
            let renderer = MarkdownRenderer(
                path: path, node: node, book: index, archiveFile: { SourceFile($0, in: available) }, siteFile: { SourceFile($0, in: siteFiles) }
            ) { externalLinks[$0] }
            text += "\n" + renderer.render()
            result.warnings += renderer.warnings.map { "\(path): \($0)" }
            files += renderer.files.sorted().map { (path, available[$0]!) }
        }
        try Data(index.resolvingLinks(in: text).utf8).write(to: directory.appendingPathComponent(Self.fileName))
        try Data(PackageResources.book_css).write(to: directory.appendingPathComponent(Self.styleSheet))
        try Data(PackageResources.book_lua).write(to: directory.appendingPathComponent(Self.filter))
        for (page, file) in files {
            result.warnings += try copy(file, to: path(of: file, in: owners[page]!.url), in: directory)
        }
        result.warnings += index.brokenLinks()
        result.chapters = chapters.count
        result.diagrams = index.diagrams
        return result
    }

    /// The pages in the order of the topic groups, and then those that no group lists.
    private func chapters() throws -> [String] {
        var order: [String] = []
        var seen: Set<String> = []
        func visit(_ node: NavigationNode) {
            // A page can be in several groups, with other pages below it in each.
            if let path = node.path, owners[path] != nil, seen.insert(path).inserted { order.append(path) }
            node.children?.forEach(visit)
        }
        for archive in archives { archive.navigation.forEach(visit) }
        for archive in archives { order += archive.pages.keys.sorted().filter { seen.insert($0).inserted } }
        // The first page of a documentation set describes all of it, even if it is about a module.
        let roots = Set(archives.flatMap { $0.navigation.compactMap(\.path) })
        return try order.filter { path in
            if roots.contains(path) { return true }
            let kind = try decode(Kind.self, from: owners[path]!.pages[path]!).kind
            return kind == "article" || symbols && kind == "symbol"
        }
    }

    private struct Kind: Decodable { var kind: String }

    /// The settings that Pandoc reads from the start of the file.
    private func frontMatter(in directory: URL) throws -> String {
        // Pandoc reads these as Markdown.
        func value(_ text: String) -> String { quoted(MarkdownRenderer.guarded(MarkdownRenderer.escape(text))) }
        var lines = ["---", "title: \(value(configuration.book.title ?? configuration.siteName))"]
        if let author = configuration.book.author { lines.append("author: \(value(author))") }
        lines.append("lang: en")
        if let siteURL = configuration.siteURL { lines.append("identifier: \(value(siteURL))") }
        lines.append("css: \(Self.styleSheet)")
        // For the PDF: links look like links, and table cells are not justified, which leaves gaps between words.
        lines.append("linkcolor: \"#1a5fb4\"")
        // Pandoc puts a table into a figure, which stays on one page, so that the rows on the next pages would be drawn on
        // top of each other. Typst breaks lines of code only at spaces, so that a long word would leave the page. In a box,
        // each character can start a line, and a copy of the code has no other characters.
        lines += ["header-includes: |", "  ```{=typst}", "  #show table.cell: set par(justify: false)",
                  "  #show figure.where(kind: table): set block(breakable: true)",
                  #"  #show raw.line: it => if it.text.contains(regex("\S{40,}")) { show regex("\S"): c => box(c.text); it } else { it }"#,
                  "  ```"]
        if let cover = configuration.book.cover {
            // Moved into the book, a relative symbolic link would lead nowhere.
            let file = root.appending(cover).resolvingSymlinksInPath()
            guard FileManager.default.fileExists(atPath: file.path), !isDirectory(file) else {
                throw DoxieDocsError("'book': there is no file \(root.appending(cover).path)")
            }
            let name = "cover." + file.pathExtension.lowercased()
            try FileManager.default.copyItem(at: file, to: directory.appendingPathComponent(name))
            lines.append("cover-image: \(quoted(name))")
        }
        return (lines + ["---", ""]).joined(separator: "\n")
    }

    /// - Returns: A warning if `file` is a symbolic link. It could lead to private files, if the archive is from somebody else.
    private func copy(_ file: URL, to path: String, in directory: URL) throws -> [String] {
        if file.isSymbolicLink { return ["\(path) is a symbolic link, which is left out; replace it with the file itself"] }
        let copy = directory.appendingPathComponent(path)
        if FileManager.default.fileExists(atPath: copy.path) {
            if FileManager.default.contentsEqual(atPath: file.path, andPath: copy.path) { return [] }
            throw DoxieDocsError("there are different files for \(path) in the book, such as \(file.path)")
        }
        try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: file, to: copy)
        return []
    }
}

/// A text in double quotes, which YAML reads like JSON.
private func quoted(_ text: String) -> String {
    var quoted = "\""
    for character in text.unicodeScalars {
        switch character {
        case "\\": quoted += "\\\\"
        case "\"": quoted += "\\\""
        case _ where character.value < 0x20 || character.value == 0x7F: quoted += String(format: "\\u%04X", character.value)
        default: quoted.unicodeScalars.append(character)
        }
    }
    return quoted + "\""
}

// MARK: - Index

/// Where the pages and their headings are in the book, and on the website.
final class BookIndex {
    /// Where the files are on the website.
    let locations: Locations
    private let chapters: Set<String>
    private let pages: Set<String>
    /// The page in each file of the website.
    private let files: [String: String]
    private let siteURL: String?
    private let drawsDiagrams: Bool
    /// The files that the website writes itself, besides its pages.
    private let siteFiles: Set<String>
    private let hasSearch: Bool

    /// The ID of each chapter and heading, by `page` or `page#anchor`.
    private var ids: [String: String] = [:]
    private var taken: Set<String> = []
    /// The number of the last ID made from each name, such as 3 for `a-3`. Names without Latin letters can all be the same.
    private var counts: [String: Int] = [:]
    private var written: Set<String> = []
    /// The anchors of the headings on each page, as the website gives them.
    private var anchors: [String: Set<String>] = [:]
    /// The number of the last anchor of each heading on each page, such as 3 for `A-3`.
    private var anchorCounts: [String: [String: Int]] = [:]
    /// The IDs of the headings on a page of the website, if it has the page.
    var anchorsOnWebsite: (String) throws -> Set<String>? = { _ in nil }
    /// The IDs on a page that the website makes itself, such as `404.html`.
    var anchorsInGeneratedFile: (String) throws -> Set<String>? = { _ in nil }
    /// A link to `Top` leads to the top of the page if there is no such heading.
    private var links: [(id: String, page: String, target: String, isTop: Bool)] = []
    /// Stands for the ID of a heading in a link until all chapters are written. Typst fails on a link to a heading that the
    /// book does not have, and the heading can be on a later page.
    private let placeholder = "dxd-" + UUID().uuidString.lowercased() + "-"
    private(set) var diagrams: [String] = []

    /// - Parameters:
    ///   - chapters: The pages that the book contains.
    ///   - pages: All pages of the documentation.
    ///   - root: The directory that the paths in the configuration are relative to.
    init(chapters: [String], pages: some Collection<String>, configuration: Configuration, root: URL, drawsDiagrams: Bool) {
        let locations = Locations(directoryURLs: configuration.directoryURLs)
        self.locations = locations
        self.chapters = Set(chapters)
        self.pages = Set(pages)
        files = Dictionary(uniqueKeysWithValues: pages.map { (locations.file(of: $0), $0) })
        siteURL = configuration.siteURL
        self.drawsDiagrams = drawsDiagrams
        let theme = configuration.theme.customDirectory.map(root.appending)
        // Without them, the website is not built.
        let styleSheets = try? Site.styleSheets(of: configuration, root: root, customDirectory: theme, ownFiles: theme.map(Site.ownFiles) ?? [])
        siteFiles = Set(["index.html", "404.html", "sitemap.xml", "assets/doxiedocs.css", "assets/doxiedocs.js"] + (styleSheets ?? []).map(\.path))
        hasSearch = configuration.search
    }

    func hasPage(_ page: String) -> Bool { pages.contains(page) }

    /// Whether the website writes `file` itself, which is neither a page nor a file of an archive or the theme.
    func isWrittenBySite(_ file: String) -> Bool { siteFiles.contains(file) || hasSearch && file == "pagefind/pagefind.js" }

    /// Whether Pagefind could write `file`. Its other files have names that change from version to version.
    func isWrittenBySearch(_ file: String) -> Bool { hasSearch && file.hasPrefix("pagefind/") }

    /// The page that a link to a file of the website leads to. The link can also name the page as DocC does, without the
    /// `.html` that the website adds with `directory_urls: false`.
    func page(atFile file: String) -> String? {
        if let page = files[file] ?? files[file + "/index.html"] { return page }
        let page = "/" + file.replacing(/\/index\.html$/, with: "")
        return hasPage(page) ? page : nil
    }

    /// The ID of a chapter, or of a heading in it, which ``resolvingLinks(in:)`` puts in once the book is written.
    ///
    /// - Returns: `nil` if the book leaves out the page.
    func link(to page: String, anchor: String?, from source: String) -> String? {
        guard chapters.contains(page) else { return nil }
        // Without a name, a browser goes to the top of the page, and with `top` too, unless there is such a heading.
        guard let anchor, !anchor.isEmpty else { return id(page, anchor: nil) }
        links.append((id(page, anchor: Self.anchor(anchor)), source, page, anchor.lowercased() == "top"))
        return placeholder + String(links.count - 1) + "-"
    }

    /// Puts the IDs of the headings into the links of `markdown`. A link to a heading that the book does not have leads to the
    /// top of its page instead, and ``brokenLinks()`` reports it.
    func resolvingLinks(in markdown: String) -> String {
        markdown.replacing(try! Regex(placeholder + "([0-9]+)-", as: (Substring, Substring).self)) { match in
            let link = links[Int(match.1)!]
            return written.contains(link.id) ? link.id : id(link.target, anchor: nil)
        }
    }

    /// The ID of a chapter, or of a heading in it. DocC gives headings with the same text the same anchor, so the second one
    /// gets `-2` at the end, as on the website, and a link can lead there.
    ///
    /// - Parameters:
    ///   - anchor: Without percent encoding.
    ///   - isWritten: Whether the book has the heading, or only the website, which numbers it too.
    func heading(on page: String, anchor: String?, isWritten: Bool = true) -> String {
        guard let anchor else {
            let id = id(page, anchor: nil)
            written.insert(id)
            return id
        }
        let base = Self.anchor(anchor)
        var unique = base
        // After the last number for the same heading on the page, as anchors stay taken.
        var count = anchorCounts[page, default: [:]][base, default: 1]
        while !anchors[page, default: []].insert(unique).inserted {
            count += 1
            unique = "\(base)-\(count)"
        }
        anchorCounts[page, default: [:]][base] = count
        let id = id(page, anchor: unique)
        if isWritten { written.insert(id) }
        return id
    }

    /// An anchor as the website gives it.
    private static func anchor(_ anchor: String) -> String {
        anchor.replacing(/\s+/, with: "-")
    }

    /// The address of a page on the website, if `site_url` says where that is.
    /// - Parameter query: Such as `?a=b`, or nothing.
    func address(of page: String, anchor: String?, query: String = "") -> String? {
        guard let siteURL, pages.contains(page) else { return nil }
        let link = locations.link(from: "/", toPage: page, fragment: anchor?.replacing(/\s+/, with: "-"))
        let hash = link.firstIndex(of: "#") ?? link.endIndex
        return siteURL + String(link[..<hash]) + query + String(link[hash...])
    }

    /// - Parameter file: The path of a file on the website.
    func address(ofFile file: String) -> String? {
        siteURL.map { $0 + locations.link(from: "/", toFile: file) }
    }

    /// - Returns: The number of the diagram, or `nil` if it stays code.
    func diagram(_ code: String) -> Int? {
        diagrams.append(code)
        return drawsDiagrams ? diagrams.count : nil
    }

    /// The links to headings that the book does not contain.
    func brokenLinks() -> [String] {
        let anchors = Dictionary(ids.map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return Set(links.filter { !$0.isTop && !written.contains($0.id) }.map { link in
            let anchor = anchors[link.id].map { String($0.drop { $0 != "#" }.dropFirst()) } ?? link.id
            return "\(link.page): there is no heading '\(anchor)' on \(link.target == link.page ? "this page" : link.target)"
        }).sorted()
    }

    private func id(_ page: String, anchor: String?) -> String {
        let key = anchor.map { "\(page)#\($0)" } ?? page
        if let id = ids[key] { return id }
        var name = Self.name(page.hasPrefix("/documentation/") ? String(page.dropFirst("/documentation/".count)) : page)
        if let anchor { name += "--" + Self.name(anchor) }
        // Pandoc names code blocks and their lines in an EPUB `cb1`, `cb1-1`, and so on.
        let id = unique(name.first?.isLetter == true && name.wholeMatch(of: /cb[0-9].*/) == nil ? name : "p" + name)
        ids[key] = id
        return id
    }

    /// `name`, or else it with the first number that no other ID has. IDs stay taken, so that is after the last one.
    private func unique(_ name: String) -> String {
        guard !taken.insert(name).inserted else { return name }
        var count = counts[name, default: 1]
        var id: String
        repeat {
            count += 1
            id = "\(name)-\(count)"
        } while !taken.insert(id).inserted
        counts[name] = count
        return id
    }

    /// Letters, digits, and hyphens, which Pandoc keeps in an ID for EPUB and Typst alike.
    private static func name(_ text: String) -> String {
        var name = ""
        for character in text.lowercased().unicodeScalars {
            if character.isASCII, CharacterSet.alphanumerics.contains(character) {
                name.unicodeScalars.append(character)
            } else if !name.isEmpty, !name.hasSuffix("-") {
                name += "-"
            }
        }
        while name.hasSuffix("-") { name.removeLast() }
        return name
    }
}

// MARK: - Tools

/// Runs [Pandoc](https://pandoc.org), which makes an EPUB or a PDF from the Markdown of a book.
struct Pandoc {
    private let pandoc: URL
    private let typst: URL?
    private let strict: Bool

    /// - Parameters:
    ///   - pdf: Whether to make a PDF, which needs [Typst](https://typst.app) too.
    ///   - strict: Whether a warning, such as about a missing picture, makes Pandoc fail.
    ///   - path: The directories to look in, as in the environment variable `PATH`.
    init(pdf: Bool, strict: Bool, path: String? = ProcessInfo.processInfo.environment["PATH"]) throws {
        guard let pandoc = executable("pandoc", path: path) else {
            throw DoxieDocsError("EPUB and PDF files need Pandoc; install it as https://pandoc.org/installing.html describes, or leave out --epub and --pdf")
        }
        self.pandoc = pandoc
        self.strict = strict
        typst = executable("typst", path: path)
        if pdf, typst == nil {
            throw DoxieDocsError("PDF files need Typst; install it as https://github.com/typst/typst#installation describes, or leave out --pdf")
        }
    }

    /// The options for both formats. The contents list the chapters and their sections, not every group of topics. With a
    /// long line in a table, Pandoc would make all columns the same width, unless it counts lines as shorter than they are. Code
    /// keeps its tabs, which can matter. The filter puts in what Pandoc's Markdown cannot say.
    private var options: [String] {
        [pandoc.path, Book.fileName, "--from=markdown", "--toc", "--toc-depth=2", "--columns=10000", "--preserve-tabs", "--lua-filter=\(Book.filter)"]
            + (strict ? ["--fail-if-warnings"] : [])
    }

    /// Writes `book.epub` next to the Markdown file.
    func epub(_ book: URL, log: FileHandle) throws {
        try run(options + ["--output=book.epub"], in: book, log: log)
    }

    /// Writes `book.pdf` next to the Markdown file.
    func pdf(_ book: URL, log: FileHandle) throws {
        guard let typst else { throw DoxieDocsError("PDF files need Typst") }
        // Pandoc only treats Typst as Typst if it is called by its name. Given a path, it moves the pictures to a directory that
        // Typst cannot read.
        let directories = [typst.deletingLastPathComponent().path] + [ProcessInfo.processInfo.environment["PATH"]].compactMap { $0 }
        try run(
            options + ["--pdf-engine=typst", "--output=book.pdf"], in: book,
            environment: ProcessInfo.processInfo.environment.merging(["PATH": directories.joined(separator: ":")]) { $1 }, log: log
        )
    }
}

/// Draws Mermaid diagrams as pictures, with [Mermaid's command-line tool](https://github.com/mermaid-js/mermaid-cli).
struct DiagramTool {
    /// The version to get through `npx`.
    private static let version = "12.2.0"

    private let command: [String]

    /// Why the diagrams stay code.
    struct Unavailable: Error {
        let reason: String
    }

    /// - Parameters:
    ///   - path: The directories to look in, as in the environment variable `PATH`.
    ///   - isRoot: Whether this program runs as root, as it often does in a container.
    static func find(path: String?, isRoot: Bool) -> Result<DiagramTool, Unavailable> {
        // The diagrams can come from somebody else, so the browser keeps its sandbox.
        if isRoot { return .failure(Unavailable(reason: "the browser that draws them only runs as root without its sandbox; run dxd as another user")) }
        if let mmdc = executable("mmdc", path: path) { return .success(DiagramTool(command: [mmdc.path])) }
        if let npx = executable("npx", path: path) {
            return .success(DiagramTool(command: [npx.path, "--yes", "--loglevel=error", "--package=@mermaid-js/mermaid-cli@\(version)", "--", "mmdc"]))
        }
        return .failure(Unavailable(reason: "drawing them needs 'mmdc' from Mermaid's command-line tool, or 'npx' from Node.js"))
    }

    /// Writes `diagram-<number>.png` in the light theme and `diagram-<number>-dark.png` in the dark one, from 1.
    func draw(_ diagrams: [String], in directory: URL, log: FileHandle) throws {
        if diagrams.isEmpty { return }
        let work = try TemporaryDirectory()
        defer { work.remove() }
        // One Markdown file for the diagrams, because the tool starts a browser for each file. In Markdown, it ends a diagram
        // at a line that ends with three of ` and :, so it gets those diagrams one by one.
        let numbers = Array(1...diagrams.count)
        let alone = Set(numbers.filter { diagrams[$0 - 1].split(whereSeparator: \.isNewline).contains { $0.contains(/[`:]{3}\s*$/) } })
        let together = numbers.filter { !alone.contains($0) }
        let markdown = together.map { "```mermaid\n\(diagrams[$0 - 1])\n```\n" }.joined(separator: "\n")
        try Data(markdown.utf8).write(to: work.url.appendingPathComponent("diagrams.md"))
        for number in alone.sorted() { try Data(diagrams[number - 1].utf8).write(to: work.url.appendingPathComponent("diagram-\(number).mmd")) }
        let options = ["--quiet", "--outputFormat", "png", "--backgroundColor", "transparent", "--scale", "2"]
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (theme, suffix) in [("default", ""), ("dark", "-dark")] {
            // The tool names the pictures after the Markdown file that it writes.
            var pictures = together.enumerated().map { (number: $1, file: "\(theme)-\($0 + 1).png") }
            if !together.isEmpty {
                try run(command + options + ["--input", "diagrams.md", "--theme", theme, "--output", "\(theme).md"], in: work.url, log: log)
            }
            for number in alone.sorted() {
                let file = "\(theme)-alone-\(number).png"
                try run(command + options + ["--input", "diagram-\(number).mmd", "--theme", theme, "--output", file], in: work.url, log: log)
                pictures.append((number, file))
            }
            for (number, file) in pictures {
                let picture = work.url.appendingPathComponent(file)
                guard FileManager.default.fileExists(atPath: picture.path) else {
                    throw DoxieDocsError("Mermaid's command-line tool did not draw diagram \(number) in the theme '\(theme)'")
                }
                try FileManager.default.moveItem(at: picture, to: directory.appendingPathComponent("diagram-\(number)\(suffix).png"))
            }
        }
    }
}

/// A file that the book shows or links to, and where the book and the website copy it.
struct SourceFile {
    var path: String
    var file: URL
}

extension SourceFile {
    /// The file at `path`, with the path as `files` has it, which can be in another Unicode form.
    init?(_ path: String, in files: [String: URL]) {
        guard let index = files.index(forKey: path) else { return nil }
        (self.path, file) = (files[index].key, files[index].value)
    }
}
