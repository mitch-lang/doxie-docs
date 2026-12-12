/// A page as DocC describes it in its JSON, as far as it matters for an article or the page of a symbol.
///
/// Apple publishes the format as `RenderNode.spec.json` in swift-docc. An element that this file does not know becomes
/// `.unsupported`, so that a newer DocC leads to a warning rather than to a failure.
struct RenderNode: Decodable {
    var kind: String
    var metadata: Metadata
    var hierarchy: Hierarchy
    var abstract: [Inline]?
    var deprecationSummary: [Block]?
    var sampleCodeDownload: Download?
    var primaryContentSections: [Section]?
    var topicSections: [LinkSection]?
    var topicSectionsStyle: String?
    var defaultImplementationsSections: [LinkSection]?
    var relationshipsSections: [LinkSection]?
    var seeAlsoSections: [LinkSection]?
    var references: [String: Reference]?

    struct Metadata: Decodable {
        var title: String?
        var roleHeading: String?
        var symbolKind: String?
        var platforms: [Platform]?
        /// Whether a type has to implement this member of a protocol.
        var required: Bool?
        var conformance: Conformance?
        var images: [Image]?
        var customMetadata: [String: String]?
    }

    /// The image that stands for a page.
    struct Image: Decodable {
        /// `card` or `icon`.
        var type: String
        var identifier: String
    }

    /// The generic constraints under which a symbol is available, or a type conforms to a protocol.
    struct Conformance: Decodable {
        /// "Available when"
        var availabilityPrefix: [Inline]
        /// "Conforms when"
        var conformancePrefix: [Inline]
        var constraints: [Inline]
    }

    struct Platform: Decodable {
        var name: String?
        var introducedAt: String?
        var deprecatedAt: String?
        var deprecated: Bool?
        var unavailable: Bool?
        var beta: Bool?
    }

    struct Hierarchy: Decodable {
        /// The ways from a root to this page. Each is a list of reference identifiers.
        var paths: [[String]]
    }

    struct Download: Decodable { var action: Inline }

    /// A group of links to other pages, such as a topic group or "Conforms To".
    struct LinkSection: Decodable {
        var title: String?
        var anchor: String?
        var abstract: [Inline]?
        var discussion: Discussion?
        var identifiers: [String]

        struct Discussion: Decodable { var content: [Block] }
    }
}

// MARK: - Sections

enum Section: Decodable {
    case declarations([Declaration])
    case parameters([Parameter])
    case content([Block])
    case mentions([String])
    case unsupported(String)

    struct Declaration: Decodable {
        var tokens: [Token]
        var platforms: [String?]?
    }
    struct Parameter: Decodable {
        var name: String
        var content: [Block]
    }

    private enum Key: CodingKey { case kind, declarations, parameters, content, mentions }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        switch try container.decode(String.self, forKey: .kind) {
        case "declarations": self = .declarations(try container.decode([Declaration].self, forKey: .declarations))
        case "parameters": self = .parameters(try container.decode([Parameter].self, forKey: .parameters))
        case "content": self = .content(try container.decode([Block].self, forKey: .content))
        case "mentions": self = .mentions(try container.decode([String].self, forKey: .mentions))
        case let kind: self = .unsupported(kind)
        }
    }
}

/// A piece of a declaration, such as a keyword or the name of a type.
struct Token: Decodable {
    var kind: String
    var text: String
    /// The page of the symbol that the token names.
    var identifier: String?
}

// MARK: - Blocks

enum Block: Decodable {
    case paragraph([Inline])
    case heading(Heading)
    case code(Code)
    case aside(Aside)
    case orderedList(List)
    case unorderedList(List)
    case termList([Term])
    case table(Table)
    case row(Row)
    case tabs([Tab])
    case links(Links)
    case video(Video)
    case small([Inline])
    case thematicBreak
    case unsupported(String)

    struct Heading: Decodable {
        var level: Int
        var text: String
        var anchor: String?
    }
    struct Code: Decodable {
        var syntax: String?
        var code: [String]
        var metadata: Caption?
    }
    struct Aside: Decodable {
        var style: String
        var name: String?
        var content: [Block]
    }
    struct List: Decodable {
        var start: Int?
        var items: [Item]
    }
    struct Item: Decodable {
        var checked: Bool?
        var content: [Block]
    }
    struct Row: Decodable {
        var numberOfColumns: Int
        var columns: [Column]
    }
    struct Column: Decodable {
        var size: Int
        var content: [Block]
    }
    struct Tab: Decodable {
        var title: String
        var content: [Block]
    }
    struct Links: Decodable {
        var style: String
        var items: [String]
    }
    struct Video: Decodable {
        var identifier: String
        var metadata: Caption?
    }

    struct Term: Decodable {
        var term: Name
        var definition: Definition

        struct Name: Decodable { var inlineContent: [Inline] }
        struct Definition: Decodable { var content: [Block] }
    }

    struct Table: Decodable {
        /// Which cells are headers: `row`, `column`, `both`, or `none`.
        var header: String
        var alignments: [String]?
        var rows: [[[Block]]]
        /// The cells that span others, or are covered by one (`0`), by `<row>_<column>`.
        var extendedData: [String: Span]?

        struct Span: Decodable {
            var colspan: Int
            var rowspan: Int
        }
    }

    private enum Key: CodingKey { case type, inlineContent, items, tabs }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        switch try container.decode(String.self, forKey: .type) {
        case "paragraph": self = .paragraph(try container.decode([Inline].self, forKey: .inlineContent))
        case "heading": self = .heading(try Heading(from: decoder))
        case "codeListing": self = .code(try Code(from: decoder))
        case "aside": self = .aside(try Aside(from: decoder))
        case "orderedList": self = .orderedList(try List(from: decoder))
        case "unorderedList": self = .unorderedList(try List(from: decoder))
        case "termList": self = .termList(try container.decode([Term].self, forKey: .items))
        case "table": self = .table(try Table(from: decoder))
        case "row": self = .row(try Row(from: decoder))
        case "tabNavigator": self = .tabs(try container.decode([Tab].self, forKey: .tabs))
        case "links": self = .links(try Links(from: decoder))
        case "video": self = .video(try Video(from: decoder))
        case "small": self = .small(try container.decode([Inline].self, forKey: .inlineContent))
        case "thematicBreak": self = .thematicBreak
        case let type: self = .unsupported(type)
        }
    }
}

struct Caption: Decodable {
    var title: String?
    var abstract: [Inline]?
}

// MARK: - Inline content

enum Inline: Decodable {
    case text(String)
    case code(String)
    case emphasis([Inline])
    case strong([Inline])
    case strikethrough([Inline])
    case `subscript`([Inline])
    case superscript([Inline])
    case newTerm([Inline])
    case image(identifier: String, Caption?)
    case reference(Link)
    case unsupported(String)

    struct Link: Decodable {
        var identifier: String
        /// Whether the text should be a link.
        var isActive: Bool
        var overridingTitle: String?
        var overridingTitleInlineContent: [Inline]?
    }

    private enum Key: CodingKey { case type, text, code, inlineContent, identifier, metadata }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        func content() throws -> [Inline] { try container.decode([Inline].self, forKey: .inlineContent) }
        switch try container.decode(String.self, forKey: .type) {
        case "text": self = .text(try container.decode(String.self, forKey: .text))
        case "codeVoice": self = .code(try container.decode(String.self, forKey: .code))
        case "emphasis": self = .emphasis(try content())
        case "strong", "inlineHead": self = .strong(try content())
        case "strikethrough": self = .strikethrough(try content())
        case "subscript": self = .subscript(try content())
        case "superscript": self = .superscript(try content())
        case "newTerm": self = .newTerm(try content())
        case "image":
            self = .image(identifier: try container.decode(String.self, forKey: .identifier),
                          try container.decodeIfPresent(Caption.self, forKey: .metadata))
        case "reference": self = .reference(try Link(from: decoder))
        case let type: self = .unsupported(type)
        }
    }
}

// MARK: - References

/// What an identifier on a page stands for.
enum Reference: Decodable {
    case topic(Topic)
    case link(url: String, title: String?, content: [Inline]?)
    case image(Media)
    case video(Media)
    case download(url: String)
    /// Something that has no page, such as a symbol of another module.
    case unresolvable(title: String)
    case unsupported(String)

    struct Topic: Decodable {
        var title: String
        /// The path of the page, possibly with the anchor of a heading.
        var url: String
        var kind: String
        var abstract: [Inline]?
        /// The shortened declaration of a symbol.
        var fragments: [Token]?
        var deprecated: Bool?
        var beta: Bool?
        var required: Bool?
        /// How many there are.
        var defaultImplementations: Int?
        var conformance: RenderNode.Conformance?
        var images: [RenderNode.Image]?
    }

    struct Media: Decodable {
        var alt: String?
        /// The identifier of the image to show before a video plays.
        var poster: String?
        var variants: [Variant]

        /// The variant to use where there can be only one.
        var url: String? { (variants.first { !$0.traits.contains("dark") } ?? variants.first)?.url }

        struct Variant: Decodable {
            var url: String
            var traits: [String]
        }
    }

    private enum Key: CodingKey { case type, url, title, titleInlineContent }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        switch try container.decode(String.self, forKey: .type) {
        case "topic", "section": self = .topic(try Topic(from: decoder))
        case "link":
            self = .link(url: try container.decode(String.self, forKey: .url),
                         title: try container.decodeIfPresent(String.self, forKey: .title),
                         content: try container.decodeIfPresent([Inline].self, forKey: .titleInlineContent))
        case "image": self = .image(try Media(from: decoder))
        case "video": self = .video(try Media(from: decoder))
        case "externalLocation": self = .link(url: try container.decode(String.self, forKey: .url), title: nil, content: nil)
        case "download": self = .download(url: try container.decode(String.self, forKey: .url))
        case "unresolvable": self = .unresolvable(title: try container.decode(String.self, forKey: .title))
        case let type: self = .unsupported(type)
        }
    }
}
