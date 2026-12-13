import DoxieDocsCore
@testable import DoxieDocsSite
import Foundation
import Testing

// These tests build documentation with the installed DocC, whose JSON is the input that matters.

private let image = "<svg xmlns='http://www.w3.org/2000/svg' width='10' height='10'/>"

/// A catalog with articles three levels deep.
private func guide(_ files: [String: String] = [:]) -> [String: String] {
    [
        "Guide.docc/Guide.md": """
        # The Guide

        @Metadata {
           @TechnologyRoot
        }

        All about <it>.

        ## Topics

        - <doc:Middle>
        """.replacing("<it>", with: "`it<T>`"),
        "Guide.docc/Middle.md": "# Middle & more\n\nThe middle.\n\n## A heading\n\nSee <doc:Deep#Größe-C++> and <doc:Guide>.\n\n## Topics\n\n- <doc:Deep>\n",
        "Guide.docc/Deep.md": "# Deep\n\nFar down.\n\n## Größe C++\n\nBack to <doc:Middle#A-heading>, with ![a picture](picture).\n",
        "Guide.docc/picture.svg": image, "Guide.docc/picture~dark.svg": image,
    ].merging(files) { $1 }
}

private func build(_ root: URL, _ yaml: String, strict: Bool = true) throws -> SiteBuilder.Outcome {
    try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: My <Docs>\nsite_url: https://example.org/project\nsearch: false\n" + yaml))
        .build(to: root.appendingPathComponent("site"), strict: strict)
}

@Test(arguments: [true, false])
func articles(directoryURLs: Bool) throws {
    let root = try directory(guide())
    let outcome = try build(root, "directory_urls: \(directoryURLs)\ndocs:\n  - catalog: Guide.docc\n")
    #expect(outcome.errors + outcome.warnings == [])
    #expect(outcome.pages == 3)

    let site = root.appendingPathComponent("site")
    #expect(try files(in: site) == Set([
        "index.html", "404.html", "sitemap.xml", "documentation/guide/index.html", ".doxiedocs", "assets/doxiedocs.css", "assets/doxiedocs.js",
        directoryURLs ? "documentation/guide/middle/index.html" : "documentation/guide/middle.html",
        directoryURLs ? "documentation/guide/deep/index.html" : "documentation/guide/deep.html",
        "images/Guide/picture.svg", "images/Guide/picture~dark.svg",
    ]))
    let broken = try brokenLinks(in: site)
    #expect(broken == [])

    let deep = try text(site.appendingPathComponent(directoryURLs ? "documentation/guide/deep/index.html" : "documentation/guide/deep.html"))
    #expect(deep.contains("<title>Deep | My &lt;Docs&gt;</title>"))
    #expect(deep.contains("<link rel=\"canonical\" href=\"https://example.org/project/documentation/guide/deep\(directoryURLs ? "/" : ".html")\">"))
    #expect(deep.contains("<h2 id=\"Größe-C++\">"))
    // The sidebar shows the way down to the page.
    let titles = try #require(deep.firstMatch(of: /(?s)<nav class="sidebar".*?<\/nav>/)).0.matches(of: />([^<>\n]+)<\/a>/).map { String($0.1) }
    #expect(titles == ["The Guide", "Middle &amp; more", "Deep"])
    #expect(deep.matches(of: /aria-current="page">Deep</).count == 1)
}

/// The most important test: whatever DocC writes into an archive has to be on the site, and every link has to work.
@Test func articlesAndSymbolsOfAPackage() throws {
    let root = try directory([
        "Package.swift": """
        // swift-tools-version: 6.0
        import PackageDescription
        let package = Package(name: "Kit", targets: [.target(name: "Kit-Core"), .target(name: "Plain", dependencies: ["Kit-Core"]), .testTarget(name: "KitTests", dependencies: ["Plain"])])
        """,
        "Tests/KitTests/Tests.swift": "import XCTest\nfinal class Tests: XCTestCase {}\n",
        "Sources/Plain/Plain.swift": "/// Has no catalog.\npublic struct Plain {}\n",
        "Sources/Kit-Core/Kit.swift": """
        /// A box of `T`.
        public struct Box<T: Comparable>: Equatable {
            /// The content.
            public var content: T

            /// Compares & returns.
            /// - Parameter other: Another box.
            /// - Returns: Whether it is smaller.
            public func isSmaller(than other: Box<T>) -> Bool { content < other.content }

            public func isSmaller(than other: Int) -> Bool { false }
            public static func ..< (a: Self, b: Self) -> Int { 0 }
            public static func / (a: Self, b: Self) -> Int { 0 }
            public subscript(index: Int) -> T { content }

            @available(*, deprecated, message: "Use something else.")
            public func old() {}

            public enum Kind { case big, small(Int) }
        }
        extension Array {
            /// The second element.
            public var second: Element? { nil }
        }
        extension Box where T: BinaryInteger {
            public func half() -> T { content / 2 }
        }
        internal struct Hidden {}
        """,
        "Sources/Kit-Core/Docs.docc/Kit.md": "# ``Kit_Core``\n\nThe module.\n\n## Topics\n\n- <doc:Article>\n- ``Box``\n",
        "Sources/Kit-Core/Docs.docc/Article.md": """
        # Article

        About ``Box``.

        ## Overview

        ``Box/isSmaller(than:)-(Box<T>)``

        ```swift
        let a = 1
        ```
        """,
    ])
    // Compiling 'Plain' also describes the symbols of 'Kit-Core', which must not become part of its pages.
    let outcome = try build(root, "docs:\n  - target: Plain\n  - target: Kit-Core\n")
    #expect(outcome.errors + outcome.warnings == [])

    let site = root.appendingPathComponent("site")
    let broken = try brokenLinks(in: site)
    #expect(broken == [])
    let pages = try files(in: site).filter { $0.hasPrefix("documentation/") }
    #expect(pages.count == outcome.pages)
    // DocC names the directory of the articles after the target, and that of the symbols after the module.
    #expect(pages.contains("documentation/kit-core/article/index.html"))
    for page in ["", "box/", "box/content/", "box/kind/small(_:)/", "box/old()/", "box/subscript(_:)/", "box/'.._(_:_:)/", "box/_(_:_:)/", "swift/array/second/"] {
        #expect(pages.contains("documentation/kit_core/\(page)index.html"), "\(page)")
    }
    #expect(pages.filter { $0.contains("box/issmaller(than:)-") }.count == 2)
    #expect(pages.contains("documentation/plain/plain/index.html"))
    #expect(!pages.contains { $0.contains("hidden") })

    let article = try text(site.appendingPathComponent("documentation/kit-core/article/index.html"))
    #expect(article.contains("<code>isSmaller(than:)</code></a>"))
    let half = try text(site.appendingPathComponent("documentation/kit_core/box/half()/index.html"))
    #expect(half.contains("Available when <code>T</code> conforms to <code>BinaryInteger</code>."))
    let home = try text(site.appendingPathComponent("index.html"))
    #expect(home.contains("<a href=\"documentation/kit_core/\">") && home.contains("<a href=\"documentation/plain/\">"))

    // What is removed from the code disappears, although the compiler leaves its description of the extension in place.
    let source = root.appendingPathComponent("Sources/Kit-Core/Kit.swift")
    try write(text(source).replacing("extension Array", with: "private extension Array").replacing("public var second", with: "var second"), to: source)
    #expect(try build(root, "docs:\n  - target: Kit-Core\n").warnings == [])
    #expect(try !files(in: site).contains { $0.contains("array") })
    #expect(try files(in: site).contains("documentation/kit_core/box/index.html"))
}

/// Builds an archive next to `catalog`, as Xcode would.
private func convert(_ catalog: String, in root: URL) throws {
    try run(doccCommand() + ["convert", "\(catalog).docc", "--output-dir", "\(catalog).doccarchive"], in: root, log: .standardError)
}

@Test func archivesFromElsewhere() throws {
    let root = try directory(guide())
    try convert("Guide", in: root)
    #expect(try build(root, "docs:\n  - archive: Guide.doccarchive\n").pages == 3)
    #expect(throws: (any Error).self) { try build(root, "docs:\n  - archive: Guide.docc\n") }
    // The same pages twice.
    let error = #expect(throws: (any Error).self) { try build(root, "docs:\n  - archive: Guide.doccarchive\n  - catalog: Guide.docc\n") }
    #expect("\(try #require(error))".contains("both contain the page /documentation/guide"))

    let link = root.appendingPathComponent("Link.doccarchive")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root.appendingPathComponent("Guide.doccarchive"))
    #expect(try build(root, "docs:\n  - archive: Link.doccarchive\n").pages == 3)
    #expect(try brokenLinks(in: root.appendingPathComponent("site")) == [])
}

/// DocC checks the links inside a documentation set, but an archive can come from anywhere.
@Test func linksToMissingHeadings() throws {
    let root = try directory(guide())
    try convert("Guide", in: root)
    let yaml = "docs:\n  - archive: Guide.doccarchive\n"
    let deep = root.appendingPathComponent("site/documentation/guide/deep/index.html")
    _ = try build(root, yaml)
    let before = try text(deep)

    let page = root.appendingPathComponent("Guide.doccarchive/data/documentation/guide/deep.json")
    let changed = try text(page).replacing("\"anchor\":\"", with: "\"anchor\":\"New-")
    #expect(try changed != text(page))
    try write(changed, to: page)
    let warnings = ["/documentation/guide/middle: there is no heading 'Größe-C++' on /documentation/guide/deep"]
    #expect(try build(root, yaml).warnings == warnings)
    #expect(try text(deep) == before, "a strict build with warnings keeps the previous site")
    #expect(try build(root, yaml, strict: false).warnings == warnings)
    #expect(try text(deep) != before)
}

/// What counts is the finished page, not what it would be without the theme.
@Test func headingsThatAThemeLeavesOut() throws {
    let root = try directory(guide([
        "Guide.docc/Deep.md": landing.replacing("landing", with: "short") + "\n[here](#Größe-C++)\n",
        "theme/short.mustache": "{{<base}}{{$main}}{{{intro}}}{{/main}}{{/base}}",
    ]))
    let yaml = "docs:\n  - catalog: Guide.docc\ntheme:\n  custom_dir: theme\n"
    // Not the link from the page to itself, which is gone as well.
    let warnings = ["/documentation/guide/middle: there is no heading 'Größe-C++' on /documentation/guide/deep"]
    #expect(try build(root, yaml, strict: false).warnings == warnings)
    // The theme can also have the heading, or the whole page.
    try write("{{<base}}{{$main}}<h2 id='Größe-C++'>{{title}}</h2>{{/main}}{{/base}}", to: root.appendingPathComponent("theme/short.mustache"))
    #expect(try build(root, yaml).warnings == [])
    try write("<a href='../middle/#Nothing'>x</a>", to: root.appendingPathComponent("theme/documentation/guide/deep/index.html"))
    #expect(try build(root, yaml, strict: false).warnings == ["/documentation/guide/deep: there is no heading 'Nothing' on /documentation/guide/middle"] + warnings)
}

@Test func linksOfTheTheme() throws {
    let root = try directory(guide(["theme/about/index.html": "<p id=team>", "theme/data.txt": ""]))
    let yaml = "docs:\n  - catalog: Guide.docc\ntheme:\n  custom_dir: theme\n"
    func onAllPages(_ problem: String) -> [String] {
        ["/documentation/guide/deep", "/documentation/guide/middle", "/documentation/guide", "404.html"].map { "\($0): \(problem)" }
    }
    func warnings(_ link: String) throws -> [String] {
        try write("<!-- <a href='nothing' id='old'> --><a href='\(link)'>x</a>", to: root.appendingPathComponent("theme/footer.mustache"))
        return try build(root, yaml, strict: false).warnings
    }
    for good in ["{{root}}about/#team", "{{root}}about#team", "{{root}}", "{{root}}data.txt#line=2", "#dxd-main", "https://example.org/nothing"] {
        #expect(try warnings(good) == [], "\(good)")
    }
    #expect(try warnings("{{root}}missing/#team") == onAllPages("a link leads to /missing/index.html, which is not on this site"))
    #expect(try warnings("{{root}}about/#nobody") == onAllPages("there is no heading 'nobody' on about/index.html"))
    // A name that Markdown elsewhere would give the heading.
    #expect(try warnings("{{root}}about/#Team") == onAllPages("there is no heading 'Team' on about/index.html; use 'team'"))
    // The first page, which only leads to the documentation.
    #expect(try warnings("{{root}}#contact") == onAllPages("there is no heading 'contact' on index.html"))
    #expect(try warnings("#old") == onAllPages("there is no heading 'old' on this page"))
    // Below the address of the site, or next to it.
    #expect(try warnings("/project/missing") == onAllPages("a link leads to /missing, which is not on this site"))
    #expect(try warnings("/blog/") == [])

    try write("<a href='../#top'>x</a><a href='#nothing'>x</a><a href='../about'>x</a>", to: root.appendingPathComponent("theme/about/index.html"))
    #expect(try warnings("#dxd-main") == ["about/index.html: there is no heading 'nothing' on this page"])
    // Relative to another address than the one of the page.
    for (base, problems) in [
        ("/project/", []), ("https://example.org/project/", []), ("..", []), ("/blog/", []), ("https://example.com/", []),
        ("/project/about/", ["a link leads to /about/about/index.html, which is not on this site", "there is no heading 'top-1' on this page"]),
    ] {
        try write("<base href='\(base)'><a href='about/'>x</a><a href='#top-1'>x</a>", to: root.appendingPathComponent("theme/about/index.html"))
        try write("<p id='top-1'>", to: root.appendingPathComponent("theme/index.html"))
        #expect(try warnings("#dxd-main") == problems.map { "about/index.html: \($0)" }, "\(base)")
    }
    try write("", to: root.appendingPathComponent("theme/about/index.html"))
    // Other names for pages. The case of the name still counts.
    try write("<a href='New.HTML#x'>x</a><a href='new.html'>x</a>", to: root.appendingPathComponent("theme/old.htm"))
    try write("", to: root.appendingPathComponent("theme/New.HTML"))
    #expect(try warnings("{{root}}old.htm#y") == (onAllPages("there is no heading 'y' on old.htm") + [
        "old.htm: a link leads to /new.html, which is not on this site", "old.htm: there is no heading 'x' on New.HTML",
    ]))
    try FileManager.default.removeItem(at: root.appendingPathComponent("theme/old.htm"))
    // A server shows this page at any address.
    try write("{{<base}}{{$body}}<main id='dxd-main'><a href='index.html'>x</a><a href='{{root}}'>x</a></main>{{/body}}{{/base}}", to: root.appendingPathComponent("theme/not-found.mustache"))
    #expect(try warnings("#dxd-main") == ["404.html: the link 'index.html' only works at the top of the site; write '{{root}}' in front of it"])
    try FileManager.default.removeItem(at: root.appendingPathComponent("theme/not-found.mustache"))
    // One mistake in a template, and not a warning for each page.
    for number in 1...9 { try write("# Page \(number)\n\nText.\n", to: root.appendingPathComponent("Guide.docc/Page\(number).md")) }
    try write("", to: root.appendingPathComponent("theme/about/index.html"))
    #expect(try warnings("{{root}}missing") == ["/documentation/guide: a link leads to /missing, which is not on this site (and 12 more pages)"])
}

@Test func filesOfSeveralDocumentationSets() throws {
    let root = try directory(guide(["Other.docc/Other.md": "# Other\n\n@Metadata {\n   @TechnologyRoot\n}\n\nText.\n"]))
    try convert("Guide", in: root)
    try convert("Other", in: root)
    let yaml = "docs:\n  - archive: Guide.doccarchive\n  - archive: Other.doccarchive\n"
    let copy = root.appendingPathComponent("Other.doccarchive/images/Guide/picture.svg")
    try write(image, to: copy)
    #expect(try build(root, yaml).pages == 4)

    try write("<svg xmlns='http://www.w3.org/2000/svg'/>", to: copy)
    let error = #expect(throws: (any Error).self) { try build(root, yaml) }
    #expect("\(try #require(error))".contains("there are different files for images/Guide/picture.svg on the site"))
}

// MARK: - The theme

private let landing = "# Deep\n\n@Metadata {\n   @CustomMetadata(key: \"layout\", value: \"landing\")\n   @CustomMetadata(key: \"team\", value: \"A & <B>\")\n   @PageImage(purpose: card, source: \"picture\")\n}\n\nFar *down*.\n\n## Größe C++\n\nText.\n"

@Test(arguments: [true, false])
func whatOtherSitesShow(directoryURLs: Bool) throws {
    let root = try directory(guide(["Guide.docc/Deep.md": landing]))
    _ = try build(root, "directory_urls: \(directoryURLs)\ndocs:\n  - catalog: Guide.docc\n")
    let site = root.appendingPathComponent("site")
    let (middle, deep) = directoryURLs ? ("middle/", "deep/") : ("middle.html", "deep.html")
    let html = try text(site.appendingPathComponent("documentation/guide/" + (directoryURLs ? "deep/index.html" : deep)))
    for tag in [
        "<meta name=\"description\" content=\"Far down.\">", "<meta property=\"og:title\" content=\"Deep\">",
        "<meta property=\"og:url\" content=\"https://example.org/project/documentation/guide/\(deep)\">",
        "<meta property=\"og:image\" content=\"https://example.org/project/images/Guide/picture.svg\">",
    ] {
        #expect(html.contains(tag))
    }
    let first = directoryURLs ? "documentation/guide/" : "documentation/guide/index.html"
    #expect(try text(site.appendingPathComponent("sitemap.xml")) == """
    <?xml version="1.0" encoding="UTF-8"?>
    <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
    <url><loc>https://example.org/project/\(first)</loc></url>
    <url><loc>https://example.org/project/documentation/guide/\(deep)</loc></url>
    <url><loc>https://example.org/project/documentation/guide/\(middle)</loc></url>
    </urlset>

    """)
}

/// GitHub Pages shows this page at any address, so only links from the top of the domain work.
@Test func aPageForAddressesThatDoNotExist() throws {
    let root = try directory(guide())
    _ = try build(root, "docs:\n  - catalog: Guide.docc\n")
    let page = root.appendingPathComponent("site/404.html")
    #expect(try text(page).contains("<a href=\"/project/\">Go to the first page</a>"))
    #expect(try !text(page).contains("rel=\"canonical\""))
    #expect(try brokenLinks(in: root.appendingPathComponent("site")) == [])

    _ = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: A\nsearch: false\ndocs:\n  - catalog: Guide.docc\n"))
        .build(to: root.appendingPathComponent("site"), strict: true)
    #expect(try text(page).contains("<link rel=\"stylesheet\" href=\"/assets/doxiedocs.css\">"))
    #expect(try !files(in: root.appendingPathComponent("site")).contains("sitemap.xml"))
}

@Test func layouts() throws {
    let root = try directory(guide(["Guide.docc/Deep.md": landing]))
    let page = root.appendingPathComponent("site/documentation/guide/deep/index.html")
    _ = try build(root, "docs:\n  - catalog: Guide.docc\n")
    #expect(try text(page).contains("<body class=\"landing\">"))
    #expect(try !text(page).contains("class=\"sidebar\""))
    #expect(try text(page).contains("<img src=\"../../../images/Guide/picture.svg\" alt=\"\">"))
    #expect(try brokenLinks(in: root.appendingPathComponent("site")) == [])

    // A template of the same name replaces the built-in one, and can show anything that the author writes.
    try write("{{<base}}{{$main}}<b>{{custom.team}}</b>{{{content}}}{{/main}}{{/base}}", to: root.appendingPathComponent("theme/landing.mustache"))
    try write("<footer>© {{site_name}}</footer>", to: root.appendingPathComponent("theme/footer.mustache"))
    let theme = "theme:\n  custom_dir: theme\ndocs:\n  - catalog: Guide.docc\n"
    _ = try build(root, theme)
    #expect(try text(page).contains("<main id=\"dxd-main\">\n<b>A &amp; &lt;B&gt;</b><h2 id=\"Größe-C++\">"))
    let other = try text(root.appendingPathComponent("site/documentation/guide/index.html"))
    #expect(other.contains("<footer>© My &lt;Docs&gt;</footer>") && other.contains("<body class=\"article\">"))

    // A name without a template.
    try write(landing.replacing("landing", with: "wide"), to: root.appendingPathComponent("Guide.docc/Deep.md"))
    #expect(try build(root, theme, strict: false).warnings == [
        "/documentation/guide/deep: there is no layout 'wide'; the layouts are article, landing, symbol",
    ])
    #expect(try text(page).contains("<body class=\"article\">"))
    // A template that is only a part of a page.
    for part in ["footer", "base", "not-found"] {
        try write(landing.replacing("landing", with: part), to: root.appendingPathComponent("Guide.docc/Deep.md"))
        #expect(try build(root, theme, strict: false).warnings.map { $0.contains("there is no layout '\(part)'") } == [true])
        #expect(try text(page).contains("<body class=\"article\">"))
    }
    try write(landing.replacing("landing", with: "wide"), to: root.appendingPathComponent("Guide.docc/Deep.md"))
    try write("{{> article}}", to: root.appendingPathComponent("theme/wide.mustache"))
    #expect(try build(root, theme).warnings == [])
    #expect(try text(page).contains("<body class=\"wide\">"))
}

@Test func ownFiles() throws {
    let root = try directory(guide([
        "theme/CNAME": "docs.example.org", "theme/index.html": "my home", "theme/assets/doxiedocs.js": "// mine", "theme/css/extra.css": "a {}",
        "theme/base.mustache": "{{> head}}{{#stylesheets}}<{{root}}{{.}}>{{/stylesheets}}", "styles/more & more.css": "b {}",
    ]))
    let yaml = "docs:\n  - catalog: Guide.docc\ntheme:\n  custom_dir: ./theme\nextra_css:\n  - theme/css/extra.css\n"
    _ = try build(root, yaml + "  - styles/more & more.css\n")
    let site = root.appendingPathComponent("site")
    #expect(try text(site.appendingPathComponent("CNAME")) == "docs.example.org")
    #expect(try text(site.appendingPathComponent("index.html")) == "my home")
    #expect(try text(site.appendingPathComponent("assets/doxiedocs.js")) == "// mine")
    #expect(try text(site.appendingPathComponent("assets/more & more.css")) == "b {}")
    #expect(try !files(in: site).contains { $0.hasSuffix(".mustache") })
    #expect(try text(site.appendingPathComponent("documentation/guide/index.html")).contains("<../../css/extra.css><../../assets/more%20&amp;%20more.css>"))

    func message(_ yaml: String) throws -> String { "\(try #require(#expect(throws: (any Error).self) { try build(root, yaml) }))" }
    #expect(try message(yaml + "  - nothing.css\n").contains("'extra_css': there is no file "))
    #expect(try message(yaml + "  - styles\n").contains("'extra_css': there is no file "))
    for file in ["theme/linked.css", "styles/linked.css"] {
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent(file), withDestinationURL: root.appendingPathComponent("styles/more & more.css"))
        #expect(try message(yaml + "  - \(file)\n").hasSuffix("/\(file) is a symbolic link; replace it with the file itself"))
    }
    try FileManager.default.removeItem(at: root.appendingPathComponent("theme/linked.css"))
    try write("d {}", to: root.appendingPathComponent("theme/.css/hidden.css"))
    #expect(try message(yaml + "  - theme/.css/hidden.css\n").contains("'extra_css': .css/hidden.css is not copied to the site"))
    #expect(try message("docs:\n  - catalog: Guide.docc\ntheme:\n  custom_dir: nothing\n").contains("'custom_dir': there is no directory "))
    try write("c {}", to: root.appendingPathComponent("doxiedocs.css"))
    #expect(try message(yaml + "  - doxiedocs.css\n").contains("there are different files for assets/doxiedocs.css"))
    try FileManager.default.moveItem(at: root.appendingPathComponent("theme"), to: site.appendingPathComponent("theme"))
    #expect(try message("docs:\n  - catalog: Guide.docc\ntheme:\n  custom_dir: site/theme\n").contains("would delete"))
}

/// Files of the theme replace others, but not a whole directory of pages.
@Test(arguments: ["documentation", "assets", "documentation/guide/middle"])
func ownFilesDoNotReplaceDirectories(path: String) throws {
    let root = try directory(guide(["theme/\(path)": "x"]))
    let error = #expect(throws: (any Error).self) { try build(root, "docs:\n  - catalog: Guide.docc\ntheme:\n  custom_dir: theme\n") }
    #expect("\(try #require(error))".contains("would replace the directory \(path) of the site"))
}

/// Each build would copy the previous site.
@Test func sitesAreNotPartOfTheTheme() throws {
    let root = try directory(guide(["logo.svg": image]))
    let error = #expect(throws: (any Error).self) { try build(root, "docs:\n  - catalog: Guide.docc\ntheme:\n  custom_dir: .\n") }
    #expect("\(try #require(error))".contains("are copied to the site, so the site cannot be in there"))
}

@Test func diagramsLoadMermaid() throws {
    let root = try directory(guide(["Guide.docc/Deep.md": "# Deep\n\nText.\n\n```mermaid\nflowchart LR\n  A --> B\n```\n", "Guide.docc/Middle.md": "# Middle\n\nText.\n"]))
    func script(_ page: String) throws -> String? {
        try text(root.appendingPathComponent("site/documentation/guide/\(page)/index.html")).firstMatch(of: /data-mermaid="([^"]*)"/).map { String($0.1) }
    }
    _ = try build(root, "docs:\n  - catalog: Guide.docc\n")
    #expect(try script("deep")?.wholeMatch(of: /https:\/\/cdn\.jsdelivr\.net\/npm\/mermaid@[0-9.]+\/dist\/mermaid\.esm\.min\.mjs/) != nil)
    #expect(try script("middle") == nil)

    // A copy of it on the site itself.
    try write("", to: root.appendingPathComponent("theme/assets/mermaid/mermaid.esm.min.mjs"))
    _ = try build(root, "docs:\n  - catalog: Guide.docc\ntheme:\n  custom_dir: theme\n")
    #expect(try script("deep") == "../../../assets/mermaid/mermaid.esm.min.mjs")
}

@Test(arguments: [true, false])
func aPageNamedIndex(directoryURLs: Bool) throws {
    let root = try directory(guide(["Guide.docc/Index.md": "# The Index\n\nText.\n"]))
    #expect(try build(root, "directory_urls: \(directoryURLs)\ndocs:\n  - catalog: Guide.docc\n").pages == 4)
    let site = root.appendingPathComponent("site")
    #expect(try text(site.appendingPathComponent("documentation/guide/index.html")).contains("<h1>The Guide</h1>"))
    #expect(try text(site.appendingPathComponent("documentation/guide/index/index.html")).contains("<h1>The Index</h1>"))
    #expect(try brokenLinks(in: site) == [])
}

/// DocC takes a link without 'doc:' for one to another website, and does not check it.
@Test(arguments: [true, false])
func linksWithoutDoc(directoryURLs: Bool) throws {
    let middle = directoryURLs ? "../middle/" : "middle.html"
    let home = directoryURLs ? "../../.." : "../.."
    let good = [home, home + "/", home + "/index.html", "/index.html", "/documentation/guide/", ".", "#Größe-C++", "#", "#top", middle, middle + "#A-heading", "/documentation/guide/middle#A-heading", "/documentation/guide", "/", "/images/Guide/picture.svg", "//example.org/x", "mailto:a@example.org"]
    let bad = ["#Nothing", "missing.html", "/missing", "../../../../missing", "Middle", "/images", "/images/", "/documentation/Guide/Middle", directoryURLs ? "../middle/index.html/" : "middle.html/", home + "/../"]
    func links(_ urls: [String]) -> String { urls.map { "[x](\($0))" }.joined(separator: " ") }
    let root = try directory(guide([
        "Guide.docc/Deep.md": "# Deep\n\nFar down.\n\n## Größe C++\n\n![a picture](picture) \(links(good))\n\n\(links(bad)) [y](\(middle)#Nothing)\n",
    ]))
    let outcome = try build(root, "directory_urls: \(directoryURLs)\ndocs:\n  - catalog: Guide.docc\n", strict: false)
    let page = "/documentation/guide/deep: "
    let targets = [
        "documentation/guide/\(directoryURLs ? "deep/" : "")missing.html", "missing", directoryURLs ? "../missing" : "../../missing",
        "documentation/guide/\(directoryURLs ? "deep/" : "")Middle", "images", "images/index.html", "documentation/Guide/Middle",
        "documentation/guide/" + (directoryURLs ? "middle/index.html/index.html" : "middle.html/index.html"), "../index.html",
    ]
    #expect(Set(outcome.warnings) == Set(targets.map { page + "a link leads to /\($0), which is not on this site" } + [
        page + "there is no heading 'Nothing' on this page", page + "there is no heading 'Nothing' on /documentation/guide/middle",
    ]))
}

/// Foundation lists the files of a directory without the symbolic links in its path.
@Test func sitesBelowASymbolicLink() throws {
    let root = try directory(guide(["real/file": ""]))
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: root.appendingPathComponent("real"))
    // Without search, which needs Pagefind.
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: A\nsearch: false\ndocs:\n  - catalog: Guide.docc\n"))
    #expect(try builder.build(to: root.appendingPathComponent("link/site"), strict: true).warnings == [])
    #expect(try files(in: root.appendingPathComponent("real/site")).contains("images/Guide/picture.svg"))
}

/// DocC copies a symbolic link as it is. It can lead anywhere, even to private files if the archive is from somebody else.
@Test func symbolicLinks() throws {
    let root = try directory(guide(["secret.svg": image]))
    try FileManager.default.removeItem(at: root.appendingPathComponent("Guide.docc/picture.svg"))
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Guide.docc/picture.svg"), withDestinationURL: root.appendingPathComponent("secret.svg"))
    let outcome = try build(root, "docs:\n  - catalog: Guide.docc\n", strict: false)
    #expect(outcome.warnings == [
        "images/Guide/picture.svg is a symbolic link, which is left out; replace it with the file itself",
        "/documentation/guide/deep: the file images/Guide/picture.svg is missing",
    ])
    #expect(try !FileManager.default.subpathsOfDirectory(atPath: root.appendingPathComponent("site").path).contains("images/Guide/picture.svg"))
}

@Test func missingFiles() throws {
    let root = try directory(guide())
    try convert("Guide", in: root)
    try FileManager.default.removeItem(at: root.appendingPathComponent("Guide.doccarchive/images/Guide/picture~dark.svg"))
    let outcome = try build(root, "docs:\n  - archive: Guide.doccarchive\n")
    #expect(outcome.warnings == ["/documentation/guide/deep: the file images/Guide/picture~dark.svg is missing"])
    #expect(outcome.pages == 0)
}

@Test func unusualFileNames() throws {
    let root = try directory(guide([
        "Guide.docc/Deep.md": "# Deep\n\nFar down.\n\n## Größe C++\n\n![a](<my pic>) ![b](Größe) ![c](<50%>) ![d](<c#d>)\n",
        "Guide.docc/my pic.svg": image, "Guide.docc/Größe.svg": image, "Guide.docc/50%.svg": image, "Guide.docc/c#d.svg": image,
    ]))
    #expect(try build(root, "docs:\n  - catalog: Guide.docc\n").warnings == [])
    let site = root.appendingPathComponent("site")
    #expect(try brokenLinks(in: site) == [])
    let deep = try text(site.appendingPathComponent("documentation/guide/deep/index.html"))
    #expect(deep.contains("src=\"../../../images/Guide/my%20pic.svg\""))
}

@Test func summariesIncludeTheTextOfLinks() throws {
    let root = try directory(guide([
        "Guide.docc/Deep.md": "# Deep\n\nBelow <doc:Middle>, and *far* down.\n\n## Größe C++\n",
        "Other.docc/Other.md": "# Other\n\n@Metadata {\n   @TechnologyRoot\n}\n\nSee <doc:Page> first.\n",
        "Other.docc/Page.md": "# A page\n\nText.\n",
    ]))
    #expect(try build(root, "docs:\n  - catalog: Guide.docc\n  - catalog: Other.docc\n", strict: false).warnings == [])
    let site = root.appendingPathComponent("site")
    #expect(try text(site.appendingPathComponent("documentation/guide/deep/index.html"))
        .contains("<meta name=\"description\" content=\"Below Middle &amp; more, and far down.\">"))
    #expect(try text(site.appendingPathComponent("index.html")).contains("<p>See A page first.</p>"))
}

/// The sidebar opens the shortest way to a page that is part of several topic groups.
@Test func pagesInSeveralPlaces() throws {
    let start = "# The Guide\n\n@Metadata {\n   @TechnologyRoot\n}\n\nText.\n\n## Topics\n\n- <doc:Middle>\n- <doc:Deep>\n"
    let root = try directory(guide(["Guide.docc/Guide.md": start]))
    #expect(try build(root, "docs:\n  - catalog: Guide.docc\n").warnings == [])
    let deep = try text(root.appendingPathComponent("site/documentation/guide/deep/index.html"))
    let sidebar = try #require(deep.firstMatch(of: /(?s)<nav class="sidebar".*?<\/nav>/)).0
    #expect(sidebar.matches(of: />([^<>\n]+)<\/a>/).map { String($0.1) } == ["The Guide", "Middle &amp; more", "Deep"])
}

@Test func tutorialsAreReported() throws {
    let tutorial = "@Tutorial(time: 5) {\n   @Intro(title: \"First\") { Text. }\n   @Section(title: \"S\") {\n      @ContentAndMedia { Text. }\n      @Steps { @Step { Do it. } }\n   }\n}\n"
    let root = try directory(guide(["Guide.docc/First.tutorial": tutorial]))
    let contents = "@Tutorials(name: \"All\") {\n   @Intro(title: \"All\") { Text. }\n   @Chapter(name: \"C\") {\n      Text.\n      @TutorialReference(tutorial: \"doc:First\")\n   }\n}\n"
    try write(contents, to: root.appendingPathComponent("Guide.docc/All.tutorial"))
    let outcome = try build(root, "docs:\n  - catalog: Guide.docc\n", strict: false)
    #expect(outcome.pages == 3)
    #expect(outcome.warnings == ["/tutorials/all: tutorials are not supported", "/tutorials/guide/first: tutorials are not supported"])
}

/// DocC prints why, and exits with status 0 but without a result.
@Test(arguments: [
    ["A.docc/A.md": "# A\n\nText.\n", "A.docc/B.tutorial": "@Tutorial(time: 5) {\n   @Intro(title: \"B\") { Text. }\n}\n"],
    ["A.docc/A.md": "# ``Module``\n\nText.\n"],
])
func anEmptyResultIsAnError(files: [String: String]) throws {
    let root = try directory(files)
    let error = try #require(#expect(throws: (any Error).self) { try build(root, "docs:\n  - catalog: A.docc\n", strict: false) })
    #expect("\(error)".contains("DocC built no articles from") && "\(error)".contains("use 'target' instead"))
}

#if compiler(>=6.2.1)  // Earlier versions of DocC do not allow this, and look up snippets differently.
/// DocC leaves the link out of the page's own data, and the image out of the data of the page that shows the summary.
@Test func linksAndImagesInTheFirstParagraph() throws {
    let root = try directory(guide(["Guide.docc/Deep.md": "# Deep\n\nWith ![a picture](picture), [a link](https://swift.org/about) and <doc:Guide>.\n\n## Größe C++\n"]))
    #expect(try build(root, "docs:\n  - catalog: Guide.docc\n").warnings == [])
    let site = root.appendingPathComponent("site/documentation/guide")
    let link = ", <a href=\"https://swift.org/about\">a link</a> and <a href="
    let deep = try text(site.appendingPathComponent("deep/index.html"))
    #expect(deep.contains(link) && deep.contains("picture.svg"))
    let middle = try text(site.appendingPathComponent("middle/index.html"))
    #expect(middle.contains(link) && !middle.contains("picture.svg"))
}

@Test func snippetsShowProductionCode() throws {
    let root = try directory(guide([
        "Sources/M/M.swift": "func f() {\n    let a = 1 < 2\n}\n",
        "Guide.docc/Deep.md": "# Deep\n\nText.\n\n@Snippet(path: \"M.f()#body\")\n",
        "Guide.docc/Middle.md": "# Middle\n\nText.\n",
    ]))
    #expect(try build(root, "docs:\n  - catalog: Guide.docc\n").pages == 3)
    let page = root.appendingPathComponent("site/documentation/guide/deep/index.html")
    #expect(try text(page).contains("<pre><code class=\"language-swift\"><span class=\"keyword\">let</span> a = <span class=\"number\">1</span> &lt; <span class=\"number\">2</span>\n</code></pre>"))

    // A broken reference names the line, and leaves the site as it was.
    try write("# Deep\n\nText.\n\n@Snippet(path: \"M.g()\")\n", to: root.appendingPathComponent("Guide.docc/Deep.md"))
    let outcome = try build(root, "docs:\n  - catalog: Guide.docc\n", strict: false)
    #expect(outcome.errors.count == 1 && outcome.errors.first?.contains("Guide.docc/Deep.md:5: error: ") == true)
    #expect(try text(page).contains("<span class=\"keyword\">let</span> a = <span class=\"number\">1</span>"))
}

/// The manifest, not the directory 'Sources', says where the modules are.
@Test func snippetsFromTargetsElsewhere() throws {
    let manifest = "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [.target(name: \"Kit-Core\", path: \"Modules/Core\")])\n"
    let root = try directory(guide([
        "Package.swift": manifest,
        "Modules/Core/Core.swift": "func f() {\n    let a = 1\n}\n/// Text.\npublic struct Box {}\n",
        "Modules/Core/Docs.docc/Core.md": "# ``Kit_Core``\n\nText.\n\n@Snippet(path: \"Kit_Core.f()#body\")\n",
        "Guide.docc/Deep.md": "# Deep\n\nText.\n\n## Größe C++\n\n@Snippet(path: \"f()#body\")\n",
    ]))
    let code = "<pre><code class=\"language-swift\"><span class=\"keyword\">let</span> a = <span class=\"number\">1</span>\n</code></pre>"
    for (docs, page) in [("catalog: Guide.docc", "guide/deep"), ("target: Kit-Core", "kit_core")] {
        let outcome = try build(root, "docs:\n  - \(docs)\n")
        #expect(outcome.errors + outcome.warnings == [])
        #expect(try text(root.appendingPathComponent("site/documentation/\(page)/index.html")).contains(code))
    }
    // A file that the target excludes.
    try write("func f() {\n    let a = 2\n}\n", to: root.appendingPathComponent("Modules/Core/Old/Core.swift"))
    #expect(try build(root, "docs:\n  - catalog: Guide.docc\n").errors.count == 1)
    try write(manifest.replacing("path: \"Modules/Core\"", with: "path: \"Modules/Core\", exclude: [\"Old\"]"), to: root.appendingPathComponent("Package.swift"))
    #expect(try build(root, "docs:\n  - catalog: Guide.docc\n").errors == [])

    // An explicit setting wins.
    #expect(try build(root, "docs:\n  - catalog: Guide.docc\nmodules:\n  Docs: Guide.docc\n").errors.count == 1)
}
#endif

@Test func onlyAGoodSiteReplacesTheLastOne() throws {
    let root = try directory(guide())
    let yaml = "docs:\n  - catalog: Guide.docc\n"
    let site = root.appendingPathComponent("site")
    _ = try build(root, yaml)
    let before = try files(in: site)

    // DocC warns about the link, and 'strict' makes that an error.
    try write("# Deep\n\nText <doc:Nowhere>.\n", to: root.appendingPathComponent("Guide.docc/Deep.md"))
    #expect(throws: (any Error).self) { try build(root, yaml) }
    #expect(try files(in: site) == before)
    #expect(try text(site.appendingPathComponent("documentation/guide/deep/index.html")).contains("Far down"))

    // Without it, the new site replaces the old one, including files that are gone.
    _ = try build(root, yaml, strict: false)
    #expect(try !files(in: site).contains("images/Guide/picture.svg") || text(site.appendingPathComponent("documentation/guide/deep/index.html")).contains("Nowhere"))
    #expect(try Set(FileManager.default.contentsOfDirectory(atPath: root.path)) == ["Guide.docc", "site"])
}

/// Not even a file that nobody can delete gets in the way of the new site, or damages the old one.
/// A broken marker does not say what dxd wrote, so the directory can have anything.
@Test func brokenMarkers() throws {
    let root = try directory(guide())
    let yaml = "docs:\n  - catalog: Guide.docc\n"
    let site = root.appendingPathComponent("site")
    let marker = site.appendingPathComponent(".doxiedocs")
    _ = try build(root, yaml)
    try write(String(try text(marker).dropLast(20)), to: marker)
    try write("x", to: site.appendingPathComponent("added.txt"))
    let error = #expect(throws: (any Error).self) { try build(root, yaml) }
    #expect("\(try #require(error))".contains("already exists, and dxd did not create it"))
    #expect(FileManager.default.fileExists(atPath: site.appendingPathComponent("added.txt").path))
    // One from before dxd 0.3 has no list.
    try write("dxd created this directory, and replaces it with each build.\n", to: marker)
    #expect(try build(root, yaml).pages > 0)
    #expect(!FileManager.default.fileExists(atPath: site.appendingPathComponent("added.txt").path))
}

/// A file that somebody added can have the name of one that dxd wrote, in another Unicode form.
@Test(.enabled(if: tellsEncodingsApart)) func namesInAnotherUnicodeForm() throws {
    let root = try directory(guide(["theme/caf\u{E9}.txt": "x"]))
    let yaml = "theme:\n  custom_dir: theme\ndocs:\n  - catalog: Guide.docc\n"
    #expect(try build(root, yaml).pages > 0)
    try write("y", to: root.appendingPathComponent("site/cafe\u{301}.txt"))
    let error = #expect(throws: (any Error).self) { try build(root, yaml) }
    #expect("\(try #require(error))".contains("dxd did not write"))
}

/// dxd knows which files it wrote, also with a line break in the name.
@Test func namesWithLineBreaks() throws {
    let root = try directory(guide(["theme/odd\nname.txt": "x"]))
    let yaml = "theme:\n  custom_dir: theme\ndocs:\n  - catalog: Guide.docc\n"
    #expect(try build(root, yaml).pages > 0)
    #expect(try build(root, yaml).pages > 0)
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("site/odd\nname.txt").path))
}

@Test func thePreviousSiteIsReplacedAsAWhole() throws {
    let root = try directory(guide())
    let yaml = "docs:\n  - catalog: Guide.docc\n"
    let site = root.appendingPathComponent("site")
    _ = try build(root, yaml)
    // A directory that dxd wrote, whose files cannot be deleted then.
    let locked = site.appendingPathComponent("assets").path
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked)
    let outcome = try build(root, yaml)
    #expect(outcome.pages == 3)
    #expect(try files(in: site).count == 11)
    // The administrator, as whom tests run in a container, can delete everything.
    if geteuid() != 0 {
        #expect(outcome.warnings.count == 1 && outcome.warnings.first?.contains("could not delete the previous site") == true)
        // So that it can be deleted after the tests.
        for path in try FileManager.default.subpathsOfDirectory(atPath: root.path) where path.hasSuffix("/assets") {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appendingPathComponent(path).path)
        }
    }
}

@Test func aFailedReplacementIsUndone() throws {
    let root = try directory(["site/index.html": "old"])
    #expect(throws: (any Error).self) {
        try SiteBuilder.replace(root.appendingPathComponent("site"), with: root.appendingPathComponent("missing"))
    }
    #expect(try files(in: root) == ["site/index.html"])

    try write("new", to: root.appendingPathComponent("new/index.html"))
    #expect(try SiteBuilder.replace(root.appendingPathComponent("site"), with: root.appendingPathComponent("new")) == nil)
    #expect(try files(in: root) == ["site/index.html"])
    #expect(try text(root.appendingPathComponent("site/index.html")) == "new")
}

@Test func foreignFilesAreNotDeleted() throws {
    let hidden = try directory(guide([".site.new/thesis.txt": "Years of work"]))
    #expect(try build(hidden, "docs:\n  - catalog: Guide.docc\n").pages == 3)
    #expect(try text(hidden.appendingPathComponent(".site.new/thesis.txt")) == "Years of work")

    let root = try directory(guide(["site/thesis.txt": "Years of work"]))
    let error = #expect(throws: (any Error).self) { try build(root, "docs:\n  - catalog: Guide.docc\n") }
    #expect("\(try #require(error))".contains("dxd did not create it"))
    #expect(try text(root.appendingPathComponent("site/thesis.txt")) == "Years of work")
}

/// The name of the marker alone does not prove that 'dxd' created a directory.
@Test(arguments: ["site/.doxiedocs", "site/.doxiedocs/file"])
func markersFromElsewhere(path: String) throws {
    let root = try directory(guide([path: "Years of work"]))
    let error = #expect(throws: (any Error).self) { try build(root, "docs:\n  - catalog: Guide.docc\n") }
    #expect("\(try #require(error))".contains("dxd did not create it"))
    #expect(try text(root.appendingPathComponent(path)) == "Years of work")
}

@Test func sitesDoNotReplaceWhatTheyAreBuiltFrom() throws {
    let root = try directory(guide())
    _ = try build(root, "docs:\n  - catalog: Guide.docc\n")
    try FileManager.default.moveItem(at: root.appendingPathComponent("Guide.docc"), to: root.appendingPathComponent("site/Guide.docc"))
    let error = #expect(throws: (any Error).self) { try build(root, "docs:\n  - catalog: site/Guide.docc\n") }
    #expect("\(try #require(error))".contains("would delete"))
    #expect(try files(in: root).contains("site/Guide.docc/Guide.md"))
}

@Test(arguments: ["target: Kit", "catalog: Guide.docc\nmodules:\n  Kit: site/Kit"])
func sitesDoNotReplaceCode(docs: String) throws {
    let root = try directory(guide(["Sources/Kit/Kit.swift": "public struct Box {}\n"]))
    _ = try build(root, "docs:\n  - catalog: Guide.docc\n")
    try FileManager.default.moveItem(at: root.appendingPathComponent("Sources/Kit"), to: root.appendingPathComponent("site/Kit"))
    try write("// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [.target(name: \"Kit\", path: \"site/Kit\")])\n", to: root.appendingPathComponent("Package.swift"))
    let error = #expect(throws: (any Error).self) { try build(root, "docs:\n  - \(docs)\n") }
    #expect("\(try #require(error))".contains("would delete"))
    #expect(try files(in: root).contains("site/Kit/Kit.swift"))
}

/// A directory can also contain the catalogs of other targets, and some that the target excludes.
@Test func catalogsOfOtherTargets() throws {
    let root = try directory(guide([
        "Package.swift": """
        // swift-tools-version: 6.0
        import PackageDescription
        let package = Package(name: "P", targets: [
            .target(name: "Kit", path: ".", exclude: ["Guide.docc", "./Docs"], sources: ["Kit.swift"]), .target(name: "Sub"), .target(name: "Plain", path: "Plain", exclude: ["Old"]),
        ])
        """,
        "Kit.swift": "public struct Box {}\n", "Kit.docc/Kit.md": "# ``Kit``\n\nText.\n", "Docs/Other.docc/Other.md": "# Other\n\nText.\n",
        "Sources/Sub/Sub.swift": "public struct Sub {}\n", "Sources/Sub/Sub.docc/Sub.md": "# ``Sub``\n\nText.\n",
        "Plain/Plain.swift": "public struct Plain {}\n", "Plain/Old/Old.docc/Old.md": "# Old\n\nText.\n",
    ]))
    let outcome = try build(root, "docs:\n  - target: Kit\n  - target: Sub\n  - target: Plain\n")
    #expect(outcome.errors + outcome.warnings == [])
    #expect(try files(in: root.appendingPathComponent("site/documentation")) == [
        "kit/index.html", "kit/box/index.html", "sub/index.html", "sub/sub/index.html", "plain/index.html", "plain/plain/index.html",
    ])
}

/// Both would delete and create the same intermediate files.
@Test func buildsOfOnePackageWaitForEachOther() async throws {
    let root = try directory([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [.target(name: \"A\")])\n",
        "Sources/A/A.swift": "public struct A {}\n", ".build/doxiedocs.lock": "",
    ])
    let descriptor = open(root.appendingPathComponent(".build/doxiedocs.lock").path, O_RDWR)
    #expect(flock(descriptor, LOCK_EX) == 0)
    let other = Task.detached { try build(root, "docs:\n  - target: A\n").pages }
    try await Task.sleep(for: .seconds(4))
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("site").path))
    close(descriptor)
    #expect(try await other.value == 2)
}

/// 'dxd' deletes its intermediate files, possibly while it builds another site.
@Test(arguments: [".build/doxiedocs/site", ".build/doxiedocs", "Link/site"])
func sitesAmongIntermediateFiles(output: String) throws {
    let root = try directory(guide([".build/doxiedocs/file": ""]))
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Link"), withDestinationURL: root.appendingPathComponent(".build/doxiedocs"))
    let builder = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: A\ndocs:\n  - catalog: Guide.docc\n"))
    let error = #expect(throws: (any Error).self) { try builder.build(to: root.appendingPathComponent(output), strict: true) }
    #expect("\(try #require(error))".contains("dxd keeps intermediate files"))
}

/// SwiftPM also finds a manifest further up, but the paths in it would be relative to that directory.
@Test func targetsNeedAPackageNextToTheConfiguration() throws {
    let root = try directory([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [.target(name: \"A\")])\n",
        "Sources/A/A.swift": "public struct A {}\n", "Sources/A/A.docc/A.md": "# ``A``\n\nText.\n", "Docs/doxie.yml": "",
    ])
    let error = #expect(throws: (any Error).self) { try build(root.appendingPathComponent("Docs"), "docs:\n  - target: A\n") }
    #expect("\(try #require(error))".contains("there is no Package.swift in"))
}

@Test(arguments: [
    ("catalog: Missing.docc", "there is no documentation catalog at"), ("archive: Missing.doccarchive", "is not a documentation archive"),
    ("target: Missing", "the package has no target 'Missing'; it has A, B"), ("target: A", "more than one documentation catalog"),
])
func mistakesInDocs(entry: String, message: String) throws {
    let root = try directory([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [.target(name: \"A\"), .target(name: \"B\")])\n",
        "Sources/A/A.swift": "", "Sources/B/B.swift": "", "Sources/A/One.docc/One.md": "# One\n", "Sources/A/Two.docc/Two.md": "# Two\n",
    ])
    let error = #expect(throws: (any Error).self) { try build(root, "docs:\n  - \(entry)\n") }
    #expect("\(try #require(error))".contains(message))
}

@Test func targetsThatDoNotCompileOrHaveNoSwift() throws {
    let root = try directory([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"P\", targets: [.target(name: \"A\"), .target(name: \"C\")])\n",
        "Sources/A/A.swift": "let a: Int = \"\"\n", "Sources/C/c.c": "int c;\n", "Sources/C/include/c.h": "extern int c;\n",
    ])
    let compiler = #expect(throws: (any Error).self) { try build(root, "docs:\n  - target: A\n") }
    #expect("\(try #require(compiler))" == "'swift build' failed; see its messages above")
    let language = #expect(throws: (any Error).self) { try build(root, "docs:\n  - target: C\n") }
    #expect("\(try #require(language))".contains("target 'C' has no Swift code to document"))
}
