import Foundation

/// Turns one page into a chapter of a book, in [Pandoc's Markdown](https://pandoc.org/MANUAL.html#pandocs-markdown).
///
/// The title of the page is a heading of level 1, and the headings in it keep their levels. A link to a page that is not in
/// the book leads to the website if `site_url` says where that is, and is plain text otherwise.
final class MarkdownRenderer {
    private let path: String
    private let node: RenderNode
    private let book: BookIndex
    private let archiveFile: (String) -> SourceFile?
    private let siteFile: (String) -> SourceFile?
    private let findLink: (String) -> Reference?

    /// The images that this page shows, relative to its archive. The book has them at the same place.
    private(set) var files: Set<String> = []
    private(set) var warnings: [String] = []
    /// Whether the content is the abstract of another page. DocC does not say where the images of that page are.
    private var isQuoting = false
    /// The links whose titles are being written.
    private var expanded: Set<String> = []
    /// How many links the text being written is in. Pandoc shows a link in a link as Markdown.
    private var linkDepth = 0
    /// As on the website, whose tabs have IDs that headings after them cannot have.
    private var tabNavigators = 0
    /// The delimiters of the styles around the text being written.
    private var styles: Set<String> = []
    private var listDepth = 0

    /// - Parameters:
    ///   - archiveFile: The file in the archive at a path such as `images/a.png`, if it is there.
    ///   - siteFile: The file at such a path on the website, which contains those of all archives.
    ///
    ///   Linux tells apart names that differ only in how their letters are encoded, which are the same to `String`. Each file
    ///   has the path that the book and the website copy it to.
    ///   - findLink: Looks for a link to another website on the other pages. DocC leaves out the URL and the text of a link in
    ///     the first paragraph of an article, but includes them in the pages that show this paragraph as a summary.
    init(
        path: String, node: RenderNode, book: BookIndex, archiveFile: @escaping (String) -> SourceFile?, siteFile: @escaping (String) -> SourceFile?,
        findLink: @escaping (String) -> Reference?
    ) {
        self.path = path
        self.node = node
        self.book = book
        self.archiveFile = archiveFile
        self.siteFile = siteFile
        self.findLink = findLink
    }

    func render() -> String {
        var chunks = header()
        for section in node.primaryContentSections ?? [] { chunks += self.section(section) }
        if node.topicSectionsStyle != "hidden" { chunks += linkSections(node.topicSections, title: "Topics", anchor: "topics") }
        chunks += linkSections(node.defaultImplementationsSections, title: "Default Implementations", anchor: "default-implementations")
        chunks += linkSections(node.relationshipsSections, title: "Relationships", anchor: "relationships", condition: \.conformancePrefix)
        chunks += linkSections(node.seeAlsoSections, title: "See Also", anchor: "see-also")
        return Self.join(chunks) + "\n"
    }

    private func warn(_ message: String) {
        if !warnings.contains(message) { warnings.append(message) }
    }

    /// - Parameter anchor: As DocC writes it, with percent encoding. A link has it without.
    /// - Parameter isWritten: Whether the book has the heading, or only the website, which numbers it too.
    private func heading(_ level: Int, _ text: String, anchor: String, isWritten: Bool = true) -> String {
        let id = book.heading(on: path, anchor: anchor.removingPercentEncoding ?? anchor, isWritten: isWritten)
        return isWritten ? String(repeating: "#", count: level) + " \(Self.headingText(text)) {#\(id)}" : ""
    }

    /// Numbers the headings and tabs of blocks that only the website has, in its order, without writing anything.
    private func numberHeadings(in blocks: [Block]) {
        for block in blocks {
            switch block {
            case .heading(let heading):
                _ = self.heading(0, heading.text, anchor: heading.anchor ?? heading.text, isWritten: false)
            case .aside(let aside):
                numberHeadings(in: aside.content)
            case .orderedList(let list), .unorderedList(let list):
                for item in list.items { numberHeadings(in: item.content) }
            case .termList(let terms):
                for term in terms { numberHeadings(in: term.definition.content) }
            case .row(let row):
                numberHeadings(in: row.columns.flatMap(\.content))
            case .tabs(let tabs):
                // As `block(_:)` does.
                tabNavigators += 1
                let number = tabNavigators
                for (index, tab) in tabs.enumerated() {
                    _ = heading(0, "", anchor: "tabs-\(number)-\(index + 1)", isWritten: false)
                    numberHeadings(in: tab.content)
                }
            // DocC makes a table cell from text on one line, without headings.
            case .paragraph, .code, .table, .links, .video, .small, .thematicBreak, .unsupported:
                break
            }
        }
    }

    /// Blocks, with a blank line between them.
    private static func join(_ chunks: [String]) -> String { chunks.filter { !$0.isEmpty }.joined(separator: "\n\n") }
}

// MARK: - Sections

extension MarkdownRenderer {
    private func header() -> [String] {
        let title = node.metadata.title ?? ""
        let isSymbol = node.kind == "symbol" && node.metadata.symbolKind != "module"
        var chunks = ["# \(isSymbol ? Self.code(title) : Self.headingText(title)) {#\(book.heading(on: path, anchor: nil))}"]
        if isSymbol, let role = node.metadata.roleHeading { chunks.append("*\(Self.escape(role))*") }
        // As any paragraph, so that an image alone has no caption.
        if let abstract = node.abstract { chunks.append(block(.paragraph(abstract))) }
        let platforms = (node.metadata.platforms ?? []).compactMap(availability)
        if !platforms.isEmpty { chunks.append(Self.guarded("Availability: " + Self.escape(platforms.joined(separator: ", ")))) }
        if let summary = node.deprecationSummary { chunks.append(aside("Deprecated", blocks(summary))) }
        if case .reference(let download)? = node.sampleCodeDownload?.action { chunks.append(Self.guarded(reference(download))) }
        if node.metadata.required == true { chunks.append("*Required*") }
        if let conformance = node.metadata.conformance { chunks.append(condition(conformance, \.availabilityPrefix)) }
        return chunks
    }

    private func condition(_ conformance: RenderNode.Conformance, _ prefix: KeyPath<RenderNode.Conformance, [Inline]>) -> String {
        Self.guarded("\(inline(conformance[keyPath: prefix])) \(inline(conformance.constraints))")
    }

    private func availability(_ platform: RenderNode.Platform) -> String? {
        guard let name = platform.name, platform.unavailable != true else { return nil }
        var text = name
        if let introduced = platform.introducedAt {
            text += " " + introduced + (platform.deprecatedAt.map { "–" + $0 } ?? "+")
        }
        if platform.beta == true { text += " Beta" }
        if platform.deprecated == true || platform.deprecatedAt != nil { text += " Deprecated" }
        return text
    }

    private func section(_ section: Section) -> [String] {
        switch section {
        case .declarations(let declarations):
            return declarations.flatMap { declaration in
                // There are several if the signature depends on the platform.
                let platforms = declarations.count > 1 ? declaration.platforms?.compactMap { $0 } ?? [] : []
                let label = platforms.isEmpty ? [] : [Self.guarded(Self.escape(platforms.joined(separator: ", ")))]
                return label + [Self.fenced(declaration.tokens.map(\.text).joined(), language: "swift")]
            }
        case .parameters(let parameters):
            let items = parameters.map { Self.definition(Self.code($0.name), definition($0.content)) }
            return [heading(2, "Parameters", anchor: "parameters"), Self.join(items)]
        case .content(let content):
            return [blocks(content)]
        case .mentions(let identifiers):
            let list = links(identifiers, style: "list")
            // The website has the heading even without links.
            return [heading(2, "Mentioned In", anchor: "mentions", isWritten: list != nil), list ?? ""]
        case .unsupported(let kind):
            warn("the section '\(kind)' is not supported")
            return []
        }
    }

    /// Only lists the pages that are in the book or on the website, and leaves out a group with none of them.
    ///
    /// - Parameter condition: What to write in front of the constraints of a symbol.
    private func linkSections(
        _ sections: [RenderNode.LinkSection]?, title: String, anchor: String,
        condition: KeyPath<RenderNode.Conformance, [Inline]> = \.availabilityPrefix
    ) -> [String] {
        let sections = sections ?? []
        let lists = sections.map { links($0.identifiers, style: "list", condition: condition) }
        // In the order of the website, which numbers headings with the same anchor, also those that the book leaves out.
        let isWritten = lists.contains { $0 != nil }
        var chunks = sections.isEmpty ? [] : [heading(2, title, anchor: anchor, isWritten: isWritten)]
        for (section, list) in zip(sections, lists) {
            if let title = section.title { chunks.append(heading(3, title, anchor: section.anchor ?? title, isWritten: list != nil)) }
            guard let list else {
                numberHeadings(in: section.discussion?.content ?? [])
                continue
            }
            if let abstract = section.abstract { chunks.append(paragraph(abstract)) }
            chunks.append(blocks(section.discussion?.content ?? []))
            chunks.append(list)
        }
        return isWritten ? chunks : []
    }

    /// - Parameter keepsAll: Whether to list the pages that are neither in the book nor on the website too, as text. An author
    ///   chose them, and DocC chose those of a group of topics.
    /// - Returns: `nil` if none of the pages is listed.
    private func links(
        _ identifiers: [String], style: String, condition prefix: KeyPath<RenderNode.Conformance, [Inline]> = \.availabilityPrefix,
        keepsAll: Bool = false
    ) -> String? {
        let items = identifiers.compactMap { identifier -> String? in
            guard case .topic(let topic)? = node.references?[identifier] else { return Self.guarded(link(identifier)) }
            let page = String(topic.url.prefix { $0 != "#" })
            if !keepsAll, book.hasPage(page), book.link(to: page, anchor: nil, from: path) == nil, book.address(of: page, anchor: nil) == nil {
                return nil
            }
            // The list shows what distinguishes overloads: the parameter types, which are not part of the title.
            var text = link(identifier, text: topic.fragments.map { Self.code($0.map(\.text).joined()) })
            if topic.required == true { text += " *Required*" }
            if let count = topic.defaultImplementations, count > 0 { text += " *Default implementation*" }
            if topic.deprecated == true { text += " *Deprecated*" }
            if topic.beta == true { text += " *Beta*" }
            if let conformance = topic.conformance { text += "\\\n" + condition(conformance, prefix) }
            if style != "compactGrid", let abstract = topic.abstract, !abstract.isEmpty {
                isQuoting = true
                text += "\\\n" + inline(abstract)
                isQuoting = false
            }
            return Self.guarded(text)
        }
        return items.isEmpty ? nil : items.map { Self.prefixed($0, first: "-   ", rest: "    ") }.joined(separator: "\n")
    }
}

// MARK: - Blocks

extension MarkdownRenderer {
    private func blocks(_ blocks: [Block]) -> String {
        var chunks: [String] = []
        var previous: Block?
        for block in blocks {
            // Otherwise, Markdown would make one list of two that follow each other, and the definition of a single term the
            // caption of a table after it. Typst would make one list too, without anything between.
            if let previous, previous.lastListKind.map({ $0 == block.firstListKind }) ?? false || previous.endsWithTerms && block.startsWithTable {
                chunks.append("```{=typst}\n#v(0pt)\n```")
            }
            chunks.append(self.block(block))
            previous = block
        }
        return Self.join(chunks)
    }

    private func block(_ block: Block) -> String {
        switch block {
        case .paragraph(let content):
            if content.count == 1, case .image(let identifier, let caption) = content[0] {
                return Self.join([image(identifier, alone: true), self.caption(caption)].compactMap { $0 })
            }
            return paragraph(content)
        case .heading(let heading):
            // Level 1 is the title of the page.
            return self.heading(min(max(heading.level, 2), 6), heading.text, anchor: heading.anchor ?? heading.text)
        case .code(let code):
            return Self.join([self.code(code), caption(code.metadata)].compactMap { $0 })
        case .aside(let aside):
            return self.aside(aside.name ?? aside.style.capitalized, blocks(aside.content))
        case .orderedList(let list):
            let start = list.start ?? 1
            // Pandoc's Markdown reader starts a list inside a list item at 1, so the book's filter sets where it starts.
            if listDepth > 0, start != 1 { return items(list, marker: { "\(1 + $0)." }, start: start) }
            // Pandoc takes the number of the first item. An archive can have any number there.
            return items(list, marker: { start.addingReportingOverflow($0).overflow ? "\(start)." : "\(start + $0)." })
        case .unorderedList(let list):
            return items(list, marker: { _ in "-" })
        case .termList(let terms):
            return Self.join(terms.map { Self.definition(paragraph($0.term.inlineContent), definition($0.definition.content)) })
        case .table(let table):
            return self.table(table)
        case .row(let row):
            // One after the other, and lists in two columns stay two.
            return blocks(row.columns.flatMap(\.content))
        case .tabs(let tabs):
            tabNavigators += 1
            // Tabs in a tab have the next number.
            let number = tabNavigators
            // A book cannot hide the content of the other tabs.
            return Self.join(tabs.enumerated().flatMap { index, tab in
                _ = heading(0, "", anchor: "tabs-\(number)-\(index + 1)", isWritten: false)
                return ["**\(Self.escape(tab.title))**", blocks(tab.content)]
            })
        case .links(let links):
            return self.links(links.items, style: links.style, keepsAll: true) ?? ""
        case .video(let video):
            return self.video(video)
        case .small(let content):
            return "[\(inline(content))]{.small}"
        case .thematicBreak:
            return "* * *"
        case .unsupported(let type):
            warn("the element '\(type)' is not supported")
            return ""
        }
    }

    private func paragraph(_ content: [Inline]) -> String {
        var text = inline(content)
        // A line break at the end would be a backslash.
        while text.hasSuffix("\\\n") { text.removeLast(2) }
        return Self.guarded(text)
    }

    private func aside(_ label: String, _ content: String) -> String {
        Self.prefixed(Self.join(["**\(Self.escape(label))**", content]), first: "> ", rest: "> ")
    }

    private func code(_ listing: Block.Code) -> String {
        let code = listing.code.joined(separator: "\n")
        // DocC leaves options behind the language, as in "swift, showLineNumbers".
        let language = String((listing.syntax ?? "").prefix { $0 != "," && !$0.isWhitespace })
        if language.lowercased() == "mermaid", let number = book.diagram(code) {
            return picture("diagrams/diagram-\(number).png", dark: "diagrams/diagram-\(number)-dark.png", alt: "Diagram", alone: true)
        }
        return Self.fenced(code, language: language)
    }

    /// - Parameters:
    ///   - marker: The marker of the item at an index, such as `-` or `3.`.
    ///   - start: The number of the first item, for the book's filter, which sets it.
    private func items(_ list: Block.List, marker: (Int) -> String, start: Int? = nil) -> String {
        // DocC does not tell whether there were blank lines between the items, so only items with more than a line of text
        // are apart.
        let isTight = list.items.allSatisfy { $0.content.isTight }
        listDepth += 1
        defer { listDepth -= 1 }
        let items = list.items.enumerated().map { index, item -> String in
            let marker = marker(index)
            let first = marker + String(repeating: " ", count: max(1, 4 - marker.count))
            let checkbox = item.checked.map { $0 ? "[x] " : "[ ] " } ?? ""
            var content = isTight ? self.item(item.content) : blocks(item.content)
            var startsWithText = false
            if case .paragraph? = item.content.first { startsWithText = true }
            if index == 0, let start {
                // In front of a paragraph, or else in a paragraph of its own, which the filter removes.
                let span = "[]{start=\"\(start)\"}"
                content = span + (startsWithText || content.isEmpty ? content : "\n\n" + content)
                startsWithText = true
            }
            // The same for a checkbox, which Pandoc would otherwise read with the block after it as text.
            var text = content.isEmpty || checkbox.isEmpty ? (content.isEmpty ? String(checkbox.dropLast()) : content)
                : startsWithText ? checkbox + content : String(checkbox.dropLast()) + "\n\n" + content
            if checkbox.isEmpty { text = Self.withoutCheckbox(text) }
            return Self.prefixed(text, first: first, rest: String(repeating: " ", count: first.count))
        }
        return items.joined(separator: isTight ? "\n" : "\n\n")
    }

    /// Pandoc's Markdown reader reads a definition as it reads a list item.
    private func definition(_ content: [Block]) -> String {
        listDepth += 1
        defer { listDepth -= 1 }
        return Self.withoutCheckbox(item(content))
    }

    /// Pandoc reads `[x]` at the start of an item as a checkbox, even with backslashes, unless something is in front of it.
    private static func withoutCheckbox(_ text: String) -> String {
        text.prefixMatch(of: /\\\[[ xX]\\\]/) != nil ? "[]{}" + text : text
    }

    /// The content of a tight list item, or of a definition.
    private func item(_ content: [Block]) -> String {
        guard content.isTight, case .paragraph(let first)? = content.first else { return blocks(content) }
        return ([paragraph(first)] + content.dropFirst().map(block)).joined(separator: "\n")
    }

    private func table(_ table: Block.Table) -> String {
        let columns = table.rows.map(\.count).max() ?? 0
        guard columns > 0 else { return "" }
        let hasHeaderRow = ["row", "both"].contains(table.header)
        func cell(_ row: Int, _ column: Int) -> String {
            guard column < table.rows[row].count else { return "" }
            // Markdown has no cells that span others, so the cells below stay empty.
            if let span = table.extendedData?["\(row)_\(column)"], span.colspan == 0 || span.rowspan == 0 { return "" }
            let isHeader = column == 0 && ["column", "both"].contains(table.header) && !(row == 0 && hasHeaderRow)
            // Markdown cannot say strong text inside strong text, which looks the same as only the outer one.
            guard isHeader, styles.insert("**").inserted else { return self.cell(table.rows[row][column]) }
            defer { styles.remove("**") }
            let text = self.cell(table.rows[row][column])
            return text.isEmpty ? "" : Self.wrap(text, in: "**")
        }
        func line(_ cells: [String]) -> String { "| " + cells.joined(separator: " | ") + " |" }
        // Without an alignment, Typst centers the cells.
        let alignments = (0..<columns).map { column -> String in
            switch table.alignments.flatMap({ column < $0.count ? $0[column] : nil }) {
            case "right": "--:"
            case "center": ":-:"
            default: ":--"
            }
        }
        // A pipe table needs a header, but one without text does not show.
        let header = hasHeaderRow ? (0..<columns).map { cell(0, $0) } : Array(repeating: "", count: columns)
        let rows = (hasHeaderRow ? 1 : 0)..<table.rows.count
        return ([line(header), line(alignments)] + rows.map { row in line((0..<columns).map { cell(row, $0) }) }).joined(separator: "\n")
    }

    /// A cell of a pipe table can only contain text on one line.
    private func cell(_ content: [Block]) -> String {
        let paragraphs = content.compactMap { block -> String? in
            if case .paragraph(let content) = block { return paragraph(content) }
            warn("a table cell in the book can only contain text")
            return nil
        }
        return paragraphs.joined(separator: " ").replacing("\\\n", with: " ").replacing("\n", with: " ")
    }
}

extension [Block] {
    /// Whether the blocks fit on one line, apart from lists.
    fileprivate var isTight: Bool {
        guard case .paragraph(let first)? = first else { return isEmpty }
        if first.count == 1, case .image = first[0] { return false }
        // Two lists of the same kind need space between them, or they would become one.
        let lists = dropFirst()
        return lists.allSatisfy { $0.listKind != nil } && !zip(lists, lists.dropFirst()).contains { $0.listKind == $1.listKind }
    }
}

extension Block {
    fileprivate var listKind: String? {
        switch self {
        case .orderedList: "ordered"
        // A list of links too.
        case .unorderedList, .links: "unordered"
        default: nil
        }
    }

    /// The kind of list that the Markdown of the block starts with. A row has the content of its columns one after the other.
    fileprivate var firstListKind: String? {
        if case .row(let row) = self { return row.columns.flatMap(\.content).first?.firstListKind }
        return listKind
    }

    /// The kind of list that the Markdown of the block ends with. Tabs have the title of each before its content.
    fileprivate var lastListKind: String? {
        switch self {
        case .row(let row): row.columns.flatMap(\.content).last?.lastListKind
        case .tabs(let tabs): tabs.last?.content.last?.lastListKind
        default: listKind
        }
    }

    /// Whether the Markdown of the block starts with a table.
    fileprivate var startsWithTable: Bool {
        switch self {
        case .table: true
        case .row(let row): row.columns.flatMap(\.content).first?.startsWithTable ?? false
        default: false
        }
    }

    /// Whether the Markdown of the block ends with a list of terms.
    fileprivate var endsWithTerms: Bool {
        switch self {
        case .termList: true
        case .row(let row): row.columns.flatMap(\.content).last?.endsWithTerms ?? false
        case .tabs(let tabs): tabs.last?.content.last?.endsWithTerms ?? false
        default: false
        }
    }
}

// MARK: - Media

extension MarkdownRenderer {
    private func caption(_ caption: Caption?) -> String? {
        let title = caption?.title.map { "**\(Self.escape($0))**" }
        let abstract = caption?.abstract.map(inline)
        let text = [title, abstract].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        return text.isEmpty ? nil : "[\(text)]{.caption}"
    }

    /// - Parameter alone: Whether the image is the only content of a paragraph.
    private func image(_ identifier: String, alone: Bool) -> String {
        guard case .image(let media)? = node.references?[identifier] else {
            warn("the image '\(identifier)' is missing")
            return ""
        }
        if media.variants.isEmpty {
            warn("the image '\(identifier)' has no file")
            return alone ? Self.guarded(Self.escape(media.alt ?? "")) : Self.escape(media.alt ?? "")
        }
        return image(media, alone: alone)
    }

    private func image(_ media: Reference.Media, alone: Bool) -> String {
        // Text in place of the image, which could start a block if it is alone.
        let text = { (text: String) in alone ? Self.guarded(Self.escape(text)) : Self.escape(text) }
        let variants = media.variants.map { (url: Self.absolute($0.url), traits: $0.traits) }
        let lights = variants.filter { !$0.traits.contains("dark") }
        let darkVariants = variants.filter { $0.traits.contains("dark") }
        guard let first = lights.first ?? variants.first else { return "" }
        let alt = media.alt ?? ""
        guard first.url.hasPrefix("/") else {
            // Pandoc would download it.
            let text = text(alt.isEmpty ? first.url : alt)
            return isUnsafe(first.url) || linkDepth > 0 ? text : "[\(Self.escape(alt.isEmpty ? first.url : alt))](\(Self.destination(first.url)))"
        }
        // The first variant that the archive has, with a warning about those before it, such as for another scale.
        let local = { (variants: [(url: String, traits: [String])]) in variants.filter { $0.url.hasPrefix("/") } }
        var light: (file: String, traits: [String])?
        // A dark one only if the archive has none of the others.
        for variant in local(lights + darkVariants) {
            if let file = file(variant.url) { light = (file, variant.traits); break }
        }
        guard let light else { return text(alt) }
        let scale = light.traits.first { $0.hasSuffix("x") }
        let darks = local(darkVariants)
        let isSameScale = { (variant: (url: String, traits: [String])) in variant.traits.first { $0.hasSuffix("x") } == scale }
        var dark: String?
        for variant in darks.filter(isSameScale) + darks.filter({ !isSameScale($0) }) {
            if let file = file(variant.url) { dark = file; break }
        }
        return picture(light.file, dark: dark, alt: alt, alone: alone)
    }

    /// An image that a reader in dark mode sees in its dark variant.
    ///
    /// The dark variant is HTML, which Pandoc only puts in an EPUB. The style sheet of the book shows one of the two.
    ///
    /// - Parameters:
    ///   - light: The path of the file in the book.
    ///   - alone: Whether the image is the only content of a paragraph.
    private func picture(_ light: String, dark: String?, alt: String, alone: Bool) -> String {
        let image = "![\(Self.escape(alt))](\(Self.destination(ofFile: light)))"
        guard let dark, dark != light else {
            // Otherwise, Pandoc would show the alternative text as a caption.
            return alone ? image + "\\ " : image
        }
        let html: HTML = "<img src=\"\(Self.destination(ofFile: dark))\" alt=\"\(alt)\" class=\"dark-only\" />"
        return image + "{.light-only}" + Self.code(html.source) + "{=html}"
    }

    private func video(_ video: Block.Video) -> String {
        guard case .video(let media)? = node.references?[video.identifier], let url = media.url.map(Self.absolute) else {
            warn("the video '\(video.identifier)' is missing")
            return ""
        }
        // A book cannot play it, but can show its first picture, and lead to the website.
        var chunks: [String] = []
        if let poster = media.poster {
            // Nothing if the picture is missing, and has no description.
            let picture = image(poster, alone: true)
            if !picture.isEmpty { chunks.append(picture) }
        }
        let address = url.hasPrefix("/") ? file(url, copy: false).flatMap(book.address(ofFile:)) : url
        // Text that a reader can see, for the link.
        let label = media.alt.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? "Video"
        if let address, !isUnsafe(address) { chunks.append("[\(Self.escape(label))](\(Self.destination(address)))") }
        if chunks.isEmpty {
            warn("the book shows neither a poster of the video '\(video.identifier)' nor a link to it on the website")
            if let alt = media.alt { chunks.append(Self.guarded(Self.escape(alt))) }
        }
        chunks.append(caption(video.metadata) ?? "")
        return Self.join(chunks)
    }

    /// - Parameters:
    ///   - url: The path of a file in the archive.
    ///   - copy: Whether the book needs the file, or only leads to it on the website.
    /// - Returns: The path in the book and in the archive, or `nil` if it could lead elsewhere, or if the archive does not have
    ///   it. Pandoc reads the files that the book shows, and an archive can come from somebody else. Typst fails on a missing
    ///   picture, and the website leaves out what the archive does not have.
    private func file(_ url: String, copy: Bool = true) -> String? {
        let file = String((url.removingPercentEncoding ?? url).drop { $0 == "/" })
        guard !file.split(separator: "/", omittingEmptySubsequences: false).contains(where: { ["", ".", ".."].contains($0) }) else {
            warn("the file '\(file)' is left out, because its path could lead outside the documentation")
            return nil
        }
        // With the name that the book and the website copy it to, which a link can spell in another Unicode form.
        guard isAvailable(file, inBook: copy), let name = (copy ? archiveFile(file) : siteFile(file))?.path else { return nil }
        if copy { files.insert(name) }
        return name
    }

    /// Whether the archive has a file for the book, or any archive has one for the website, with a warning if not.
    private func isAvailable(_ file: String, inBook: Bool) -> Bool {
        guard let original = inBook ? archiveFile(file) : siteFile(file) else {
            warn("the file \(file) is missing")
            return false
        }
        if original.file.isSymbolicLink {
            warn("\(file) is a symbolic link, which is left out; replace it with the file itself")
            return false
        }
        return true
    }
}

// MARK: - Inline content

extension MarkdownRenderer {
    private func inline(_ content: [Inline]) -> String { Self.joinInline(content.map(inline)) }

    /// Puts an empty span between two pieces of code, which Pandoc would otherwise read as one with two backticks in it.
    /// Markdown cannot say a style inside the same style, which looks the same as only the outer one.
    private func styled(_ content: [Inline], _ delimiter: String) -> String {
        guard styles.insert(delimiter).inserted else { return inline(content) }
        defer { styles.remove(delimiter) }
        return Self.wrap(inline(content), in: delimiter)
    }

    static func joinInline(_ parts: [String]) -> String {
        var text = ""
        for part in parts {
            // Otherwise, Pandoc would read `*a**b*` as text, and `**a****b**` as one.
            if let last = text.last, "`*_~^".contains(last), part.first == last { text += "[]{}" }
            text += part
        }
        return text
    }

    private func inline(_ content: Inline) -> String {
        switch content {
        case .text("\n"): return "\\\n"
        case .text(let text): return Self.escape(text)
        case .code(let code): return Self.code(code)
        case .emphasis(let content), .newTerm(let content): return styled(content, "*")
        case .strong(let content): return styled(content, "**")
        case .strikethrough(let content): return styled(content, "~~")
        case .subscript(let content): return Self.wrap(Self.spaceless(plainText(content)), in: "~")
        case .superscript(let content): return Self.wrap(Self.spaceless(plainText(content)), in: "^")
        case .image(let identifier, _): return isQuoting ? "" : image(identifier, alone: false)
        case .reference(let link): return reference(link)
        case .unsupported(let type):
            warn("the element '\(type)' is not supported")
            return ""
        }
    }

    private func plainText(_ content: [Inline]) -> String {
        content.map { item in
            switch item {
            case .text(let text), .code(let text): text
            case .emphasis(let content), .strong(let content), .strikethrough(let content), .subscript(let content),
                 .superscript(let content), .newTerm(let content): plainText(content)
            case .reference(let link):
                link.overridingTitleInlineContent.map(plainText) ?? link.overridingTitle ?? plainTitle(link.identifier)
            case .image, .unsupported: ""
            }
        }.joined()
    }

    /// The title of a link can have links, and in a broken archive the same link.
    /// The text of a link, in which links are only text.
    private func inLink(_ render: () -> String) -> String {
        linkDepth += 1
        defer { linkDepth -= 1 }
        return render()
    }

    private func expanding<Result>(_ identifier: String, _ render: () -> Result) -> Result? {
        guard expanded.insert(identifier).inserted else {
            warn("the title of the link '\(identifier)' contains the link itself")
            return nil
        }
        defer { expanded.remove(identifier) }
        return render()
    }

    private func plainTitle(_ identifier: String) -> String {
        switch node.references?[identifier] ?? findLink(identifier) {
        case .topic(let topic): topic.title
        case .link(let url, let title, let content): content.flatMap { content in expanding(identifier) { plainText(content) } } ?? title ?? url
        case .download(let url): url
        case .unresolvable(let title): title
        case .image, .video, .unsupported, nil: ""
        }
    }

    private func reference(_ reference: Inline.Link) -> String {
        let text = reference.overridingTitleInlineContent.map { content in inLink { inline(content) } } ?? reference.overridingTitle.map(Self.escape)
        return link(reference.identifier, text: text, isActive: reference.isActive)
    }

    /// - Parameter text: What to show instead of the title of the target.
    private func link(_ identifier: String, text: String? = nil, isActive: Bool = true) -> String {
        let isActive = isActive && linkDepth == 0
        switch node.references?[identifier] ?? findLink(identifier) {
        case .topic(let topic):
            let text = text ?? (topic.fragments == nil ? Self.escape(topic.title) : Self.code(topic.title))
            let parts = topic.url.split(separator: "#", maxSplits: 1).map(String.init)
            guard isActive, let target = parts.first else { return text }
            guard book.hasPage(target) else {
                warn("there is no page for the link to '\(topic.url)'")
                return text
            }
            let anchor = parts.count > 1 ? parts[1].removingPercentEncoding ?? parts[1] : nil
            return link(text, to: target, anchor: anchor)
        case .link(let url, let title, let content):
            let text = text ?? content.flatMap { content in expanding(identifier) { inLink { inline(content) } } } ?? Self.escape(title ?? url)
            guard isActive, !isUnsafe(url), let address = address(url) else { return text }
            return "[\(text)](\(Self.destination(address)))"
        case .download(let url):
            let url = Self.absolute(url)
            let text = text ?? Self.escape(url)
            guard isActive else { return text }
            let address = url.hasPrefix("/") ? file(url, copy: false).flatMap(book.address(ofFile:)) : self.address(url)
            guard !isUnsafe(url), let address else { return text }
            return "[\(text)](\(Self.destination(address)))"
        case .unresolvable(let title):
            return text ?? Self.code(title)
        case .image, .video, .unsupported, nil:
            warn("the target of the link '\(identifier)' is missing")
            return text ?? ""
        }
    }

    /// A link to the chapter of a page, or else to the page on the website, or else only its text.
    private func link(_ text: String, to page: String, anchor: String?) -> String {
        if let id = book.link(to: page, anchor: anchor, from: path) { return "[\(text)](#\(id))" }
        if let address = websiteAddress(of: page, anchor: anchor) { return "[\(text)](\(Self.destination(address)))" }
        return text
    }

    /// The address of a page on the website, with `anchor` if the page has that heading there, or else of its top.
    /// - Parameter query: Such as `?a=b`, or nothing.
    private func websiteAddress(of page: String, anchor: String?, query: String = "") -> String? {
        guard let top = book.address(of: page, anchor: nil, query: query) else { return nil }
        // Without a name, or with `top`, a browser goes to the top of the page.
        guard let name = anchor?.replacing(/\s+/, with: "-"), !name.isEmpty, name.lowercased() != "top" else {
            return book.address(of: page, anchor: anchor, query: query)
        }
        do {
            if let anchors = try book.anchorsOnWebsite(page), !anchors.contains(name) {
                warn("there is no heading '\(name)' on \(page)")
                return top
            }
        } catch {
            warn("dxd cannot tell whether \(page) has the heading '\(name)': \(error)")
        }
        return book.address(of: page, anchor: anchor, query: query)
    }

    /// Where a link that an author wrote without `doc:` leads, or `nil` if there is no such place in the book or on the web.
    private func address(_ url: String) -> String? {
        if url.hasPrefix("//") { return Self.absolute(url) }
        let locations = book.locations
        guard let link = locations.localLink(url, from: locations.file(of: path)) else { return url }
        // Relative to the page that the summary belongs to.
        if isQuoting, !url.hasPrefix("/") { return nil }
        if let page = book.page(atFile: link.file) {
            if let id = book.link(to: page, anchor: link.anchor, from: path) { return "#" + id }
            return websiteAddress(of: page, anchor: link.anchor, query: String(url.prefix { $0 != "#" }.drop { $0 != "?" }))
        }
        // DocC does not check these. The theme of the website can have files there, though.
        if link.file == "documentation" || link.file.hasPrefix("documentation/"), !isSiteFile(link.file) {
            warn("there is no page for the link to '\(url)'")
            return nil
        }
        // The website copies these from the archive.
        let index = link.file + "/index.html"
        let target = siteFile(link.file) == nil && siteFile(index) != nil ? index : link.file
        if ["images", "videos", "downloads"].contains(link.file.prefix { $0 != "/" }) {
            if !isAvailable(target, inBook: false) { return nil }
        } else if !isSiteFile(link.file), !book.isWrittenBySite(link.file) {
            // Nor from the theme, nor of the website itself.
            guard book.isWrittenBySearch(link.file) else {
                warn("the website has no file \(link.file) for the link to '\(url)'")
                return nil
            }
            warn("dxd cannot tell whether Pagefind writes \(link.file), for the link to '\(url)'")
        }
        var suffix = url.drop { $0 != "?" && $0 != "#" }
        // As on the website, a page should have the heading, unless the link is to its top.
        if let anchor = link.anchor, !anchor.isEmpty, anchor.lowercased() != "top", [".html", ".htm"].contains(where: target.lowercased().hasSuffix) {
            do {
                let ids = try siteFile(target).map { HTMLScanner(try Data(contentsOf: $0.file)).ids } ?? book.anchorsInGeneratedFile(target)
                if let ids, !ids.contains(anchor) {
                    warn("there is no heading '\(anchor)' on /\(target)")
                    suffix = suffix.prefix { $0 != "#" }
                }
            } catch {
                warn("dxd cannot tell whether /\(target) has the heading '\(anchor)': \(error)")
            }
        }
        // With the name that the website copies the file to, which the link can spell in another Unicode form.
        let name = siteFile(link.file)?.path ?? siteFile(index).map { String($0.path.dropLast("/index.html".count)) } ?? link.file
        return book.address(ofFile: name).map { $0 + suffix }
    }

    /// Whether the website has `file` from an archive or the theme, or else a directory with an index there.
    private func isSiteFile(_ file: String) -> Bool { siteFile(file) != nil || siteFile(file + "/index.html") != nil }

    private func isUnsafe(_ url: String) -> Bool {
        guard runsCode(url) else { return false }
        warn("the link to '\(url)' is left out, because it can run code")
        return true
    }
}

// MARK: - Syntax

extension MarkdownRenderer {
    /// Text that Markdown shows as it is, wherever it is in a line. `guarded` takes care of the start of a line.
    ///
    /// Quotes stay, so that Pandoc can make them typographic, but `--` and `...` do not become dashes or ellipses.
    static func escape(_ text: String) -> String {
        var escaped = ""
        var previous: Character?
        var characters = text.makeIterator()
        var next = characters.next()
        while let character = next {
            next = characters.next()
            let isRepeated = (character == "-" || character == ".") && (previous == character || next == character)
            // At the end, `!` would make an image of a link that follows.
            let isLast = character == "!" && next == nil
            if isRepeated || isLast || "\\`*_{}[]<$@^~|&".contains(character) { escaped.append("\\") }
            escaped.append(character)
            previous = character
        }
        return escaped
    }

    /// Markdown in which no line starts a block that it does not mean, such as a list or a heading.
    static func guarded(_ markdown: String) -> String {
        markdown.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            // Spaces at the start could make code.
            let line = line.drop { $0 == " " || $0 == "\t" }
            guard let first = line.first else { return "" }
            if "#>+-=:(%".contains(first) { return "\\" + line }
            // Pandoc would make it the caption of a table next to it.
            if line.hasPrefix("Table:") || line.hasPrefix("table:") { return String(line.prefix(5)) + "\\" + String(line.dropFirst(5)) }
            // An ordered list, such as `1.`, `b)`, or `iv.`.
            if let marker = line.prefixMatch(of: /[A-Za-z0-9]+[.)](?=\s|$)/) {
                let end = line.index(before: marker.range.upperBound)
                return String(line[..<end]) + "\\" + String(line[end...])
            }
            return String(line)
        }.joined(separator: "\n")
    }

    /// Inline code, between more backticks than it contains in a row.
    static func code(_ code: String) -> String {
        let code = String(code.map { $0.isNewline ? " " : $0 })
        if code.isEmpty { return "" }
        // Pandoc's Markdown reader would drop spaces at the ends, so the book's filter puts in the code from the span.
        if code.first!.isWhitespace || code.last!.isWhitespace {
            let encoded = code.addingPercentEncoding(withAllowedCharacters: letters) ?? ""
            let trimmed = String(code.drop(while: \.isWhitespace).reversed().drop(while: \.isWhitespace).reversed())
            return "[\(Self.code(trimmed))]{code=\"\(encoded)\"}"
        }
        let fence = String(repeating: "`", count: longestRun(of: "`", in: code) + 1)
        let space = code.hasPrefix("`") || code.hasSuffix("`") ? " " : ""
        return fence + space + code + space + fence
    }

    /// Pandoc reads an attribute with only these as it is.
    private static let letters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")

    static func fenced(_ code: String, language: String) -> String {
        let fence = String(repeating: "`", count: max(3, longestRun(of: "`", in: code) + 1))
        let language = language.filter { $0.isLetter || $0.isNumber || "+-_#.".contains($0) }
        return "\(fence)\(language)\n\(code)\n\(fence)"
    }

    private static func longestRun(of character: Character, in text: String) -> Int {
        var longest = 0
        var run = 0
        for other in text {
            run = other == character ? run + 1 : 0
            longest = max(longest, run)
        }
        return longest
    }

    /// Emphasis and the like, which only work if there is no space inside the delimiters.
    static func wrap(_ content: String, in delimiter: String) -> String {
        var leading = ""
        var core = Substring(content)
        var trailing = ""
        while let first = core.first, first == " " || first == "\t" || core.hasPrefix("\\\n") {
            let length = first == "\\" ? 2 : 1
            leading += core.prefix(length)
            core = core.dropFirst(length)
        }
        while let last = core.last, last == " " || last == "\t" || core.hasSuffix("\\\n") {
            // An escaped space belongs to the content.
            if last == " ", core.dropLast().reversed().prefix(while: { $0 == "\\" }).count % 2 == 1 { break }
            let length = last == "\n" ? 2 : 1
            trailing = String(core.suffix(length)) + trailing
            core = core.dropLast(length)
        }
        return core.isEmpty ? content : leading + delimiter + String(core) + delimiter + trailing
    }

    /// Text for subscript and superscript, which Pandoc ends at a space unless it is escaped. Pandoc reads what is inside twice:
    /// first for the end, without the backslashes, and then as Markdown, so the text is escaped twice.
    static func spaceless(_ text: String) -> String {
        escape(escape(text)).replacing(/\s/, with: "\\ ")
    }

    /// A book has no scheme for a URL that starts with `//` to use, as a website does.
    static func absolute(_ url: String) -> String {
        url.hasPrefix("//") ? "https:" + url : url
    }

    /// Text for a heading, which would end before a `#` at the end.
    static func headingText(_ text: String) -> String {
        escape(text).replacing("#", with: "\\#")
    }

    /// The path of a file in the book as a URL. Pandoc decodes it, so `%` and `#` in a name have to be encoded too.
    static func destination(ofFile path: String) -> String {
        path.addingPercentEncoding(withAllowedCharacters: fileCharacters) ?? path
    }

    private static let fileCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~/")

    /// The URL of a link or an image, which cannot contain spaces or unbalanced parentheses. In a table, `|` would end a cell,
    /// and Pandoc would read `&copy;` as `©`.
    static func destination(_ url: String) -> String {
        var result = ""
        for character in url.unicodeScalars {
            switch character {
            case "&": result += "\\&"
            case " ", "(", ")", "<", ">", "\\", "\"", "|": result += String(format: "%%%02X", character.value)
            case _ where character.value < 0x20: result += String(format: "%%%02X", character.value)
            default: result.unicodeScalars.append(character)
            }
        }
        return result
    }

    /// Puts `first` in front of the first line and `rest` in front of the others, as for the content of a list item.
    static func prefixed(_ text: String, first: String, rest: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().map { index, line in
            let prefix = index == 0 ? first : rest
            return line.isEmpty ? String(prefix.reversed().drop { $0 == " " }.reversed()) : prefix + line
        }.joined(separator: "\n")
    }

    /// A term of a definition list.
    static func definition(_ term: String, _ definition: String) -> String {
        term + "\n\n" + prefixed(definition, first: ":   ", rest: "    ")
    }
}
