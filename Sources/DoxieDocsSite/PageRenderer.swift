import Foundation

/// Turns one page into HTML, without the parts that all pages share.
final class PageRenderer {
    private let path: String
    private let node: RenderNode
    private let locations: Locations
    private let hasPage: (String) -> Bool
    private let findLink: (String) -> Reference?

    /// The IDs on this page.
    private var anchors: Set<String> = []
    /// The images, videos, and downloads of the archive that this page refers to, relative to the site.
    private(set) var files: Set<String> = []
    private(set) var warnings: [String] = []
    /// The headings for the list of what is on the page.
    private var headings: [(level: Int, id: String, title: String)] = []
    private(set) var hasDiagrams = false
    private var tabNavigators = 0
    private var isInTabs = false
    /// Whether the content is the abstract of another page. DocC does not say where the images of that page are.
    private var isQuoting = false
    /// The links whose titles are being written.
    private var expanded: Set<String> = []
    /// How many links the text being written is in. A browser ends a link at the start of another.
    private var linkDepth = 0

    /// - Parameter findLink: Looks for a link to another website on the other pages. DocC leaves out the URL and the text of
    ///   a link in the first paragraph of an article, but includes them in the pages that show this paragraph as a summary.
    init(path: String, node: RenderNode, locations: Locations, hasPage: @escaping (String) -> Bool, findLink: @escaping (String) -> Reference?) {
        self.path = path
        self.node = node
        self.locations = locations
        self.hasPage = hasPage
        self.findLink = findLink
    }

    /// - Returns: What is at the top of the page, such as the title, and the rest.
    func render() -> (intro: HTML, content: HTML) {
        let intro = header()
        var html: HTML = ""
        for section in node.primaryContentSections ?? [] { html += self.section(section) }
        if node.topicSectionsStyle != "hidden" {
            html += linkSections(node.topicSections, title: "Topics", anchor: "topics", style: node.topicSectionsStyle ?? "list")
        }
        html += linkSections(node.defaultImplementationsSections, title: "Default Implementations", anchor: "default-implementations")
        html += linkSections(node.relationshipsSections, title: "Relationships", anchor: "relationships", condition: \.conformancePrefix)
        html += linkSections(node.seeAlsoSections, title: "See Also", anchor: "see-also")
        return (intro, html)
    }

    /// Links to the headings of the page. Empty if there are not enough to choose from.
    func toc() -> HTML {
        let items = headings.filter { (2...3).contains($0.level) }.map { heading -> HTML in
            "<li class=\"level-\(heading.level)\"><a href=\"\(locations.link(from: path, toPage: path, fragment: heading.id))\">\(heading.title)</a></li>\n"
        }
        return items.count < 2 ? "" : "<ul>\n\(items.joined())</ul>\n"
    }

    /// The links from the documentation set's first page down to this one.
    func breadcrumbs() -> HTML {
        let items = (node.hierarchy.paths.first ?? []).map { "<li>\(link($0))</li>" as HTML }
        return items.isEmpty ? "" : "<nav class=\"breadcrumbs\" aria-label=\"Breadcrumbs\"><ol>\(items.joined())</ol></nav>\n"
    }

    /// The titles of the pages above this one.
    func trail() -> String { (node.hierarchy.paths.first ?? []).map(plainTitle).joined(separator: " / ") }

    /// The first paragraph without any formatting.
    func summary() -> String { plainText(node.abstract ?? []) }

    /// The file of the image that the author chose for this page, relative to the site.
    func cardImage() -> String? {
        guard let card = node.metadata.images?.first(where: { $0.type == "card" }),
              case .image(let media)? = node.references?[card.identifier], let url = media.url, url.hasPrefix("/") else { return nil }
        let file = file(url)
        return locations.link(from: "/", toFile: file)
    }

    private func warn(_ message: String) {
        if !warnings.contains(message) { warnings.append(message) }
    }

    /// Makes `anchor` an ID. DocC gives all headings with the same text the same anchor, but an ID has to be unique.
    private func id(_ anchor: String) -> String {
        let anchor = (anchor.removingPercentEncoding ?? anchor).replacing(/\s+/, with: "-")
        var id = anchor
        var count = 1
        while !anchors.insert(id).inserted {
            count += 1
            id = "\(anchor)-\(count)"
        }
        return id
    }

    private func heading(_ level: Int, _ title: String, anchor: String) -> HTML {
        let id = id(anchor)
        // The page does not show a heading in a tab until somebody chooses that tab.
        if !isInTabs { headings.append((level, id, title)) }
        return "<h\(level) id=\"\(id)\">\(title)</h\(level)>\n"
    }
}

// MARK: - Sections

extension PageRenderer {
    private func header() -> HTML {
        let title = node.metadata.title ?? ""
        let isSymbol = node.kind == "symbol" && node.metadata.symbolKind != "module"
        var html: HTML = ""
        if let heading = node.metadata.roleHeading { html += "<p class=\"eyebrow\" data-pagefind-ignore>\(heading)</p>\n" }
        html += isSymbol ? "<h1><code>\(title)</code></h1>\n" : "<h1>\(title)</h1>\n"
        if let abstract = node.abstract, !abstract.isEmpty { html += "<p class=\"abstract\">\(inline(abstract))</p>\n" }
        if let platforms = node.metadata.platforms {
            let items = platforms.compactMap(availability).map { "<li>\($0)</li>" as HTML }
            if !items.isEmpty { html += "<ul class=\"platforms\" aria-label=\"Availability\" data-pagefind-ignore>\(items.joined())</ul>\n" }
        }
        if let summary = node.deprecationSummary {
            html += "<aside class=\"deprecated\"><p class=\"label\">Deprecated</p>\n\(blocks(summary))</aside>\n"
        }
        if case .reference(let download)? = node.sampleCodeDownload?.action {
            html += "<p class=\"download\">\(reference(download))</p>\n"
        }
        if node.metadata.required == true { html += "<p>\(badge("Required"))</p>\n" }
        if let conformance = node.metadata.conformance { html += condition(conformance, \.availabilityPrefix) + "\n" }
        return html
    }

    private func badge(_ text: String) -> HTML { "<span class=\"badge\">\(text)</span>" }

    private func condition(_ conformance: RenderNode.Conformance, _ prefix: KeyPath<RenderNode.Conformance, [Inline]>) -> HTML {
        "<p class=\"condition\">\(inline(conformance[keyPath: prefix])) \(inline(conformance.constraints))</p>"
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

    private func section(_ section: Section) -> HTML {
        switch section {
        case .declarations(let declarations):
            return declarations.map { declaration in
                // There are several if the signature depends on the platform.
                let platforms = declarations.count > 1 ? declaration.platforms?.compactMap { $0 } ?? [] : []
                let label: HTML = platforms.isEmpty ? "" : "<p class=\"condition\">\(platforms.joined(separator: ", "))</p>\n"
                return "\(label)<pre class=\"declaration\"><code>\(tokens(declaration.tokens))</code></pre>\n"
            }.joined()
        case .parameters(let parameters):
            let items = parameters.map { "<dt><code>\($0.name)</code></dt>\n<dd>\(item($0.content))</dd>\n" as HTML }
            return "\(heading(2, "Parameters", anchor: "parameters"))<dl class=\"parameters\">\n\(items.joined())</dl>\n"
        case .content(let content):
            return blocks(content)
        case .mentions(let identifiers):
            let items = identifiers.map { "<li>\(link($0))</li>" as HTML }
            return "\(heading(2, "Mentioned In", anchor: "mentions"))<ul>\(items.joined())</ul>\n"
        case .unsupported(let kind):
            warn("the section '\(kind)' is not supported")
            return ""
        }
    }

    /// - Parameter condition: What to write in front of the constraints of a symbol.
    private func linkSections(
        _ sections: [RenderNode.LinkSection]?, title: String, anchor: String, style: String = "list",
        condition: KeyPath<RenderNode.Conformance, [Inline]> = \.availabilityPrefix
    ) -> HTML {
        guard let sections, !sections.isEmpty else { return "" }
        // Not in the search index: a page would otherwise also be found by the titles of all its neighbors.
        var html: HTML = "<section class=\"\(anchor)\" data-pagefind-ignore>\n\(heading(2, title, anchor: anchor))"
        for section in sections {
            if let title = section.title { html += heading(3, title, anchor: section.anchor ?? title) }
            if let abstract = section.abstract, !abstract.isEmpty { html += "<p>\(inline(abstract))</p>\n" }
            html += blocks(section.discussion?.content ?? [])
            html += links(section.identifiers, style: style, condition: condition)
        }
        return html + "</section>\n"
    }

    /// - Parameter style: `list`, `compactGrid`, or `detailedGrid`.
    private func links(
        _ identifiers: [String], style: String, condition prefix: KeyPath<RenderNode.Conformance, [Inline]> = \.availabilityPrefix
    ) -> HTML {
        let items = identifiers.map { identifier -> HTML in
            guard case .topic(let topic)? = node.references?[identifier] else { return "<li>\(link(identifier))</li>\n" }
            var html: HTML = "<li>"
            if style != "list", let card = topic.images?.first(where: { $0.type == "card" }),
               case .image(let media)? = node.references?[card.identifier] {
                html += image(media)
            }
            // The list shows what distinguishes overloads: the parameter types, which are not part of the title.
            let text = topic.fragments.map { "<code>\(tokens($0, linked: false))</code>" as HTML }
            html += link(identifier, text: text)
            if topic.required == true { html += " " + badge("Required") }
            if let count = topic.defaultImplementations, count > 0 { html += " " + badge("Default implementation") }
            if topic.deprecated == true { html += " " + badge("Deprecated") }
            if topic.beta == true { html += " " + badge("Beta") }
            if let conformance = topic.conformance { html += "\n" + condition(conformance, prefix) }
            if style != "compactGrid", let abstract = topic.abstract, !abstract.isEmpty {
                isQuoting = true
                html += "\n<p>\(inline(abstract))</p>"
                isQuoting = false
            }
            return html + "</li>\n"
        }
        return "<ul class=\"links \(style)\">\n\(items.joined())</ul>\n"
    }

    private func tokens(_ tokens: [Token], linked: Bool = true) -> HTML {
        tokens.map { token in
            if linked, let identifier = token.identifier { return link(identifier, text: "\(token.text)") }
            return token.kind == "text" ? "\(token.text)" : "<span class=\"\(token.kind)\">\(token.text)</span>"
        }.joined()
    }
}

// MARK: - Blocks

extension PageRenderer {
    private func blocks(_ blocks: [Block]) -> HTML { blocks.map(block).joined() }

    private func block(_ block: Block) -> HTML {
        switch block {
        case .paragraph(let content):
            // A figure cannot be inside a paragraph.
            if content.count == 1, case .image(let identifier, let caption) = content[0] {
                return figure(image(identifier), caption)
            }
            return "<p>\(inline(content))</p>\n"
        case .heading(let heading):
            return self.heading(min(max(heading.level, 1), 6), heading.text, anchor: heading.anchor ?? heading.text)
        case .code(let code):
            return figure(self.code(code), code.metadata, always: false)
        case .aside(let aside):
            return "<aside class=\"\(aside.style)\"><p class=\"label\">\(aside.name ?? aside.style.capitalized)</p>\n\(blocks(aside.content))</aside>\n"
        case .orderedList(let list):
            let start: HTML = list.start.map { " start=\"\($0)\"" } ?? ""
            return "<ol\(start)>\n\(items(list))</ol>\n"
        case .unorderedList(let list):
            return "<ul>\n\(items(list))</ul>\n"
        case .termList(let terms):
            let items = terms.map { "<dt>\(inline($0.term.inlineContent))</dt>\n<dd>\(item($0.definition.content))</dd>\n" as HTML }
            return "<dl>\n\(items.joined())</dl>\n"
        case .table(let table):
            return self.table(table)
        case .row(let row):
            let columns = row.columns.map { "<div style=\"--span: \($0.size)\">\n\(blocks($0.content))</div>\n" as HTML }
            return "<div class=\"row\" style=\"--columns: \(row.numberOfColumns)\">\n\(columns.joined())</div>\n"
        case .tabs(let tabs):
            return self.tabs(tabs)
        case .links(let links):
            return self.links(links.items, style: links.style)
        case .video(let video):
            return self.video(video)
        case .small(let content):
            return "<p class=\"small\"><small>\(inline(content))</small></p>\n"
        case .thematicBreak:
            return "<hr>\n"
        case .unsupported(let type):
            warn("the element '\(type)' is not supported")
            return ""
        }
    }

    private func code(_ listing: Block.Code) -> HTML {
        let code = listing.code.joined(separator: "\n") + "\n"
        // DocC leaves options behind the language, as in "swift, showLineNumbers".
        let language = String((listing.syntax ?? "").prefix { $0 != "," && !$0.isWhitespace })
        switch language.lowercased() {
        case "": return "<pre><code>\(code)</code></pre>"
        case "mermaid":
            hasDiagrams = true
            return "<pre class=\"mermaid\" data-pagefind-ignore>\(code)</pre>"
        case "swift": return "<pre><code class=\"language-swift\">\(HTML(swift: code))</code></pre>"
        default: return "<pre><code class=\"language-\(language)\">\(code)</code></pre>"
        }
    }

    private func items(_ list: Block.List) -> HTML {
        list.items.map { item in
            let checkbox: HTML = item.checked.map { $0 ? "<input type=\"checkbox\" disabled checked> " : "<input type=\"checkbox\" disabled> " } ?? ""
            return "<li>\(checkbox)\(self.item(item.content))</li>\n"
        }.joined()
    }

    /// The content of a list item or table cell. DocC does not tell whether there were blank lines between the items, so
    /// only an item with further paragraphs or code gets the space of a paragraph.
    private func item(_ content: [Block]) -> HTML {
        guard case .paragraph(let first)? = content.first, content.dropFirst().allSatisfy(\.isList) else { return blocks(content) }
        if first.count == 1, case .image = first[0] { return blocks(content) }
        return content.count == 1 ? inline(first) : "\(inline(first))\n\(blocks(Array(content.dropFirst())))"
    }

    private func table(_ table: Block.Table) -> HTML {
        let rows = table.rows.enumerated().map { row, cells -> HTML in
            let cells = cells.enumerated().map { column, content -> HTML in
                let span = table.extendedData?["\(row)_\(column)"] ?? .init(colspan: 1, rowspan: 1)
                if span.colspan == 0 || span.rowspan == 0 { return "" }
                var attributes: HTML = ""
                if span.colspan > 1 { attributes += " colspan=\"\(span.colspan)\"" }
                if span.rowspan > 1 { attributes += " rowspan=\"\(span.rowspan)\"" }
                if let alignments = table.alignments, column < alignments.count, alignments[column] != "unset" {
                    attributes += " style=\"text-align: \(alignments[column])\""
                }
                if row == 0, ["row", "both"].contains(table.header) { return "<th scope=\"col\"\(attributes)>\(item(content))</th>" }
                if column == 0, ["column", "both"].contains(table.header) { return "<th scope=\"row\"\(attributes)>\(item(content))</th>" }
                return "<td\(attributes)>\(item(content))</td>"
            }
            return "<tr>\(cells.joined())</tr>\n"
        }
        return "<div class=\"table\"><table>\n\(rows.joined())</table></div>\n"
    }

    /// Radio buttons, so that the tabs work without JavaScript and with the keyboard.
    private func tabs(_ tabs: [Block.Tab]) -> HTML {
        tabNavigators += 1
        let wasInTabs = isInTabs
        isInTabs = true
        defer { isInTabs = wasInTabs }
        let name = "tabs-\(tabNavigators)"
        let items = tabs.enumerated().map { index, tab -> HTML in
            let id = id("\(name)-\(index + 1)")
            let checked: HTML = index == 0 ? " checked" : ""
            return """
            <input type="radio" name="\(name)" id="\(id)"\(checked)><label for="\(id)">\(tab.title)</label>
            <div class="panel">
            \(blocks(tab.content))</div>

            """
        }
        return "<div class=\"tabs\">\n\(items.joined())</div>\n"
    }
}

extension Block {
    fileprivate var isList: Bool {
        switch self {
        case .orderedList, .unorderedList: true
        default: false
        }
    }
}

// MARK: - Media

extension PageRenderer {
    /// - Parameter always: Whether to make a figure even without a caption.
    private func figure(_ content: HTML, _ caption: Caption?, always: Bool = true) -> HTML {
        var text: HTML = ""
        if let title = caption?.title { text += "<strong>\(title)</strong> " }
        if let abstract = caption?.abstract { text += inline(abstract) }
        if text.isEmpty { return always ? "<figure>\(content)</figure>\n" : "\(content)\n" }
        return "<figure>\(content)<figcaption>\(text)</figcaption></figure>\n"
    }

    private func image(_ identifier: String) -> HTML { imageMedia(identifier).map(image) ?? "" }

    /// The image with an identifier, with a warning if it is missing, or has no file.
    private func imageMedia(_ identifier: String) -> Reference.Media? {
        guard case .image(let media)? = node.references?[identifier] else {
            warn("the image '\(identifier)' is missing")
            return nil
        }
        if media.variants.isEmpty {
            warn("the image '\(identifier)' has no file")
            return nil
        }
        return media
    }

    /// One element for each of the light and the dark variants. The style sheet hides one of them, and a browser does not
    /// load an image that is hidden and lazy.
    private func image(_ media: Reference.Media) -> HTML {
        let dark = media.variants.filter { $0.traits.contains("dark") }
        let light = media.variants.filter { !$0.traits.contains("dark") }
        if light.isEmpty || dark.isEmpty { return image(media.variants, media.alt, class: "") }
        return image(light, media.alt, class: " class=\"light-only\"") + image(dark, media.alt, class: " class=\"dark-only\"")
    }

    private func image(_ variants: [Reference.Media.Variant], _ alt: String?, class: HTML) -> HTML {
        guard let first = variants.first else { return "" }
        let image: HTML = "<img src=\"\(asset(first.url))\" alt=\"\(alt ?? "")\" loading=\"lazy\"\(`class`)>"
        func scale(_ variant: Reference.Media.Variant) -> String { variant.traits.first { ["2x", "3x"].contains($0) } ?? "1x" }
        if variants.count == 1, scale(first) == "1x" { return image }
        // Only 'srcset' can say that an image has more than one pixel per point.
        let set = variants.map { "\(asset($0.url)) \(scale($0))" }.joined(separator: ", ")
        return "<picture><source srcset=\"\(set)\">\(image)</picture>"
    }

    private func video(_ video: Block.Video) -> HTML {
        guard case .video(let media)? = node.references?[video.identifier], let url = media.url else {
            warn("the video '\(video.identifier)' is missing")
            return ""
        }
        var attributes: HTML = ""
        if let poster = media.poster, let url = imageMedia(poster)?.url {
            attributes += " poster=\"\(asset(url))\""
        }
        if let alt = media.alt { attributes += " aria-label=\"\(alt)\"" }
        return figure("<video src=\"\(asset(url))\" controls preload=\"metadata\"\(attributes)></video>", video.metadata)
    }

    /// DocC writes the path of a file in the archive, or the URL of a file elsewhere.
    private func asset(_ url: String) -> String {
        url.hasPrefix("/") ? locations.link(from: path, toFile: file(url)) : url
    }

    /// - Parameter url: The path of a file in the archive.
    private func file(_ url: String) -> String {
        let file = String((url.removingPercentEncoding ?? url).dropFirst())
        files.insert(file)
        return file
    }
}

// MARK: - Inline content

extension PageRenderer {
    private func inline(_ content: [Inline]) -> HTML { content.map(inline).joined() }

    private func inline(_ content: Inline) -> HTML {
        switch content {
        case .text("\n"): return "<br>\n"
        case .text(let text): return "\(text)"
        case .code(let code): return "<code>\(code)</code>"
        case .emphasis(let content): return "<em>\(inline(content))</em>"
        case .strong(let content): return "<strong>\(inline(content))</strong>"
        case .strikethrough(let content): return "<s>\(inline(content))</s>"
        case .subscript(let content): return "<sub>\(inline(content))</sub>"
        case .superscript(let content): return "<sup>\(inline(content))</sup>"
        case .newTerm(let content): return "<dfn>\(inline(content))</dfn>"
        case .image(let identifier, _): return isQuoting ? "" : image(identifier)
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

    /// The text of a link, in which links are only text.
    private func inLink(_ render: () -> HTML) -> HTML {
        linkDepth += 1
        defer { linkDepth -= 1 }
        return render()
    }

    /// The title of a link can have links, and in a broken archive the same link.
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

    private func reference(_ reference: Inline.Link) -> HTML {
        let text = reference.overridingTitleInlineContent.map { content in inLink { inline(content) } } ?? reference.overridingTitle.map { "\($0)" as HTML }
        return link(reference.identifier, text: text, isActive: reference.isActive)
    }

    /// - Parameter text: What to show instead of the title of the target.
    private func link(_ identifier: String, text: HTML? = nil, isActive: Bool = true) -> HTML {
        let isActive = isActive && linkDepth == 0
        switch node.references?[identifier] ?? findLink(identifier) {
        case .topic(let topic):
            let text = text ?? (topic.fragments == nil ? "\(topic.title)" : "<code>\(topic.title)</code>")
            let parts = topic.url.split(separator: "#", maxSplits: 1).map(String.init)
            guard isActive, let target = parts.first else { return text }
            guard hasPage(target) else {
                warn("there is no page for the link to '\(topic.url)'")
                return text
            }
            let anchor = parts.count > 1 ? parts[1].removingPercentEncoding ?? parts[1] : nil
            return "<a href=\"\(locations.link(from: path, toPage: target, fragment: anchor))\">\(text)</a>"
        case .link(let url, let title, let content):
            let text = text ?? content.flatMap { content in expanding(identifier) { inLink { inline(content) } } } ?? "\(title ?? url)"
            guard isActive, isSafe(url), let address = address(url) else { return text }
            return "<a href=\"\(address)\">\(text)</a>"
        case .download(let url):
            let text = text ?? "\(url)"
            guard isActive, isSafe(url), let address = url.hasPrefix("/") ? asset(url) : address(url) else { return text }
            return "<a href=\"\(address)\">\(text)</a>"
        case .unresolvable(let title):
            return text ?? "<code>\(title)</code>"
        case .image, .video, .unsupported, nil:
            warn("the target of the link '\(identifier)' is missing")
            return text ?? ""
        }
    }

    /// The address for a link that an author wrote without `doc:`, or `nil` if it does not work on this page.
    private func address(_ url: String) -> String? {
        guard let link = locations.localLink(url, from: locations.file(of: path)) else { return url }
        // Relative to the page that the summary belongs to.
        guard url.hasPrefix("/") else { return isQuoting ? nil : url }
        // The site is not necessarily at the root of its domain.
        let suffix = url.drop { $0 != "?" && $0 != "#" }
        let target = link.file == "index.html" ? "/" : "/" + link.file.replacing(/\/index\.html$/, with: "")
        if target == "/" || hasPage(target) { return locations.link(from: path, toPage: target) + suffix }
        return locations.link(from: path, toFile: link.file) + suffix
    }

    /// An archive can come from somebody else, whose links should not run code on this site.
    private func isSafe(_ url: String) -> Bool {
        guard runsCode(url) else { return true }
        warn("the link to '\(url)' is left out, because it can run code")
        return false
    }
}
