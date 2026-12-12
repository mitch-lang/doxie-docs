import DoxieDocsCore
import Foundation
import Mustache

/// What a template can show. The names are the ones in the templates.
struct Page {
    /// The settings of the same name.
    var site_name = ""
    var site_url: String?
    /// The way from the page to the top of the site. It goes in front of every path that is the same on all pages.
    var root = ""

    /// The address of the page, without `site_url`. `nil` if it has none of its own.
    var path: String?
    /// `nil` for the first page of a site with several documentation sets.
    var title: String?
    /// The first paragraph without any formatting.
    var description: String?
    /// The file of the page's image, from the top of the site.
    var image: String?
    /// The titles of the pages above this one.
    var trail: String?
    var layout = ""
    /// The values of `@CustomMetadata`.
    var custom: [String: String] = [:]

    /// The title, the first paragraph, and what else is at the top, such as the availability of a symbol.
    var intro: HTML = ""
    var content: HTML = ""
    var sidebar: HTML = ""
    var breadcrumbs: HTML = ""
    /// The headings on the page.
    var toc: HTML = ""

    /// The files of `extra_css`, from the top of the site.
    var stylesheets: [String] = []
    var accent: String?
    /// Whether the site has a search index.
    var search = false
    /// Where Mermaid is, if the page has a diagram.
    var mermaid: String?

    fileprivate static let names = Set(Mirror(reflecting: Page()).children.compactMap(\.label))
}

extension HTML: MustacheCustomRenderable {
    var renderText: String { source }
    var isNull: Bool { isEmpty }
}

/// The templates for the pages: the built-in ones, and those of the custom directory.
struct Templates {
    static let fileExtension = "mustache"

    private var library = MustacheLibrary()
    /// What an article can choose as its layout: every template that is not a part of others or of the site.
    let layouts: [String]

    /// - Parameter directory: Its templates replace the built-in ones of the same name.
    init(customDirectory directory: URL?) throws {
        typealias Resources = PackageResources
        let builtIn = [
            "base": Resources.base_mustache, "article": Resources.article_mustache, "symbol": Resources.symbol_mustache,
            "landing": Resources.landing_mustache, "not-found": Resources.not_found_mustache, "head": Resources.head_mustache,
            "header": Resources.header_mustache, "footer": Resources.footer_mustache,
        ]
        var sources = builtIn.mapValues { (text: String(decoding: $0, as: UTF8.self), file: "the built-in template") }
        for file in directory.map({ contents(of: $0).files }) ?? [] where file.pathExtension == Self.fileExtension {
            // It could lead to a private file, which would become a part of every page.
            if file.isSymbolicLink { throw DoxieDocsError("\(file.path) is a symbolic link; replace it with the file itself") }
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { throw DoxieDocsError("cannot read \(file.path)") }
            sources[String(path(of: file, in: directory!).dropLast(Self.fileExtension.count + 1))] = (text, file.path)
        }

        var uses: [String: [String]] = [:]
        for (name, source) in sources {
            do {
                try library.register(source.text, named: name)
            } catch let error as MustacheTemplate.ParserError {
                throw DoxieDocsError("\(source.file):\(error.context.lineNumber): error: \(Self.explain(error.error))")
            }
            uses[name] = try Self.check(source.text, file: source.file, templates: Set(sources.keys))
        }
        layouts = Set(sources.keys).subtracting(["base", "head", "header", "footer", "not-found"]).sorted()
        for name in sources.keys.sorted() {
            if let circle = Self.circle(from: name, uses: uses) {
                throw DoxieDocsError("\(sources[name]!.file): error: the template includes itself: \(circle.joined(separator: " → "))")
            }
        }
    }

    /// Renders `page` with the template that its `layout` names.
    func render(_ page: Page) -> String { library.render(page, withTemplate: page.layout) ?? "" }

    /// Mustache shows nothing for a name that it does not know, which makes a typing mistake hard to find.
    ///
    /// - Returns: The names of the templates that this one includes.
    private static func check(_ text: String, file: String, templates: Set<String>) throws -> [String] {
        var uses: [String] = []
        for tag in text.matches(of: /\{\{\{?\s*([#^&<>$\/!%=]?)\s*([^\s}]*)/) {
            func problem(_ message: String) -> DoxieDocsError {
                DoxieDocsError("\(file):\(text[..<tag.range.lowerBound].count { $0.isNewline } + 1): error: \(message)")
            }
            switch tag.1 {
            case "<", ">":
                let name = String(tag.2)
                if name.hasPrefix("*") { throw problem("the name of a template cannot come from a value, as in '\(name)'") }
                guard templates.contains(name) else { throw problem("there is no template '\(name)'; the templates are \(templates.sorted().joined(separator: ", "))") }
                uses.append(name)
            case "", "#", "^", "&":
                // Without the functions of the library, as in 'uppercased(title)'. A dot is the current element of a list.
                let name = (tag.2.split(separator: "(").last ?? "").prefix { $0 != ")" && $0 != "." }
                if name.isEmpty { continue }
                guard Page.names.contains(String(name)) else {
                    throw problem("there is no value '\(name)'; the values are \(Page.names.sorted().joined(separator: ", "))")
                }
            // The tags after this one would look different.
            case "=": throw problem("a template cannot change the delimiters '{{' and '}}'")
            default: continue
            }
        }
        return uses
    }

    /// A template that includes itself would never end.
    private static func circle(from start: String, uses: [String: [String]]) -> [String]? {
        var visited: Set<String> = []
        func search(_ name: String, _ way: [String]) -> [String]? {
            for next in uses[name] ?? [] {
                if next == start { return way + [next] }
                if visited.insert(next).inserted, let found = search(next, way + [next]) { return found }
            }
            return nil
        }
        return search(start, [start])
    }

    private static func explain(_ error: any Error) -> String {
        switch error as? MustacheTemplate.Error {
        case .sectionCloseNameIncorrect: "this tag does not end the section that is open"
        case .expectedSectionEnd: "a section has no end"
        case .unfinishedName: "this is not a complete tag"
        case .illegalTokenInsideInheritSection: "only blocks, such as '{{$main}}…{{/main}}', can be inside a '{{<…}}' tag"
        // The library has this as an error of its own, which it does not make public.
        case nil: "a tag has no end"
        case let other?: "\(other)"
        }
    }
}
