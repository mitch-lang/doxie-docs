@testable import DoxieDocsSite
import Foundation
import Testing

/// The book contains `/documentation/kit`, `/documentation/kit/page`, and `/documentation/kit/other`. The documentation also
/// has `/documentation/kit/symbol`, which the book leaves out.
private func book(siteURL: String? = nil, drawsDiagrams: Bool = false, directoryURLs: Bool = true) throws -> BookIndex {
    let yaml = "site_name: Kit\ndocs:\n  - catalog: Kit.docc\n" + (siteURL.map { "site_url: \($0)\n" } ?? "")
        + (directoryURLs ? "" : "directory_urls: false\n")
    let chapters = ["/documentation/kit", "/documentation/kit/page", "/documentation/kit/other"]
    return BookIndex(chapters: chapters, pages: chapters + ["/documentation/kit/symbol"], configuration: try Configuration(yaml: yaml), drawsDiagrams: drawsDiagrams)
}

/// Renders the page `/documentation/kit/page`.
private func chapter(
    _ fields: String, kind: String = "article", metadata: String = #""title": "Page""#, references: String = "", book: BookIndex? = nil
) throws -> (markdown: String, renderer: MarkdownRenderer) {
    let json = """
    {"kind": "\(kind)", "hierarchy": {"paths": []}, "references": {\(references)}, "metadata": {\(metadata)}, \(fields)}
    """
    let node = try JSONDecoder().decode(RenderNode.self, from: Data(json.utf8))
    let book = try book ?? DoxieDocsSiteTests.book()
    // All files are in the archive, except those named `missing`.
    let archiveFile = { (path: String) in path.contains("missing") ? nil : URL(fileURLWithPath: "/archive").appendingPathComponent(path) }
    let renderer = MarkdownRenderer(path: "/documentation/kit/page", node: node, book: book, archiveFile: archiveFile) {
        $0 == "https://example.com/elsewhere" ? .link(url: $0, title: "Found", content: nil) : nil
    }
    return (book.resolvingLinks(in: renderer.render()), renderer)
}

/// Renders blocks, without the title of the page.
private func markdown(_ blocks: String, references: String = "", book: BookIndex? = nil) throws -> String {
    let (markdown, renderer) = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(blocks)]}]"#, references: references, book: book)
    #expect(renderer.warnings == [])
    let title = "# Page {#kit-page}\n\n"
    #expect(markdown.hasPrefix(title))
    return String(markdown.dropFirst(title.count))
}

private func paragraph(_ text: String) -> String { #"{"type": "paragraph", "inlineContent": [{"type": "text", "text": "\#(text)"}]}"# }

private func media(_ type: String, _ variants: (url: String, traits: String)..., extra: String = "") -> String {
    let variants = variants.map { #"{"url": "\#($0.url)", "traits": [\#($0.traits.split(separator: " ").map { "\"\($0)\"" }.joined(separator: ","))]}"# }
    return #""m": {"type": "\#(type)", "identifier": "m", \#(extra)"variants": [\#(variants.joined(separator: ","))]}"#
}

private func topic(_ identifier: String, _ url: String, _ fields: String = "") -> String {
    #""\#(identifier)": {"type": "topic", "identifier": "\#(identifier)", "kind": "article", "title": "Title <\#(identifier)>", "url": "\#(url)"\#(fields)}"#
}

private func link(_ identifier: String, _ fields: String = "") -> String {
    #"{"type": "paragraph", "inlineContent": [{"type": "reference", "identifier": "\#(identifier)", "isActive": true\#(fields)}]}"#
}

@Suite struct MarkdownRendererTests {
    @Test func escaping() {
        #expect(MarkdownRenderer.escape(#"a*b_c `d` [e](f) <g> {h} $i$ @j ^k^ ~l~ m|n o&amp; p\q"#)
            == #"a\*b\_c \`d\` \[e\](f) \<g> \{h\} \$i\$ \@j \^k\^ \~l\~ m\|n o\&amp; p\\q"#)
        // Pandoc would make dashes and an ellipsis of these.
        #expect(MarkdownRenderer.escape("a-b a--b a---b 1.5 a... b. c") == #"a-b a\-\-b a\-\-\-b 1.5 a\.\.\. b. c"#)
        #expect(MarkdownRenderer.escape("Größe – “quoted” 'single' ✓") == "Größe – “quoted” 'single' ✓")
        // A link could follow.
        #expect(MarkdownRenderer.escape("Wow! Wow!") == #"Wow! Wow\!"#)
        #expect(MarkdownRenderer.headingText("C# #1") == ##"C\# \#1"##)
    }

    @Test(arguments: [
        ("# Heading", "\\# Heading"), ("> Quote", "\\> Quote"), ("- item", "\\- item"), ("+ item", "\\+ item"),
        ("1. item", "1\\. item"), ("10) item", "10\\) item"), ("b. item", "b\\. item"), ("iv. item", "iv\\. item"), ("2.", "2\\."),
        (": definition", "\\: definition"), ("(1) item", "\\(1) item"), ("=== ", "\\=== "), ("% title", "\\% title"),
        ("    code", "code"), ("1.5 is fine", "1.5 is fine"), ("Word. Next", "Word\\. Next"), ("a\n- b\n  1. c", "a\n\\- b\n1\\. c"),
    ])
    func startsOfLines(line: String, guarded: String) {
        #expect(MarkdownRenderer.guarded(line) == guarded)
    }

    @Test func inlineContent() throws {
        func text(_ text: String) -> String { #"{"type": "text", "text": "\#(text)"}"# }
        func span(_ type: String, _ content: String...) -> String { #"{"type": "\#(type)", "inlineContent": [\#(content.joined(separator: ","))]}"# }
        let content = [
            text("a"), text("\\n"), #"{"type": "codeVoice", "code": "b`c"}"#, text(" "), span("emphasis", text(" c "), span("strong", text("d"))),
            text(" "), span("strikethrough", text("e")), text(" "), span("subscript", text("f g")), text(" "), span("superscript", text("h")),
            text(" "), span("newTerm", text("i")), text("\\n"), text("1. j "), #"{"type": "codeVoice", "code": "`k`"}"#, span("emphasis"), text("\\n"),
            text("See!"), #"{"type": "reference", "identifier": "o", "isActive": true}"#, text(" "),
            span("superscript", #"{"type": "reference", "identifier": "o", "isActive": true}"#),
        ]
        // Emphasis cannot start or end with a space, and a line break at the end would be a backslash.
        // Pandoc would make an image of `!` and a link.
        #expect(try markdown(#"{"type": "paragraph", "inlineContent": [\#(content.joined(separator: ","))]}"#, references: topic("o", "/documentation/kit/other")) == """
        a\\
        ``b`c``  *c **d*** ~~e~~ ~f\\ g~ ^h^ *i*\\
        1\\. j `` `k` ``\\
        See\\![Title \\<o>](#kit-other) ^Title\\ \\<o>^

        """)
    }

    @Test func headings() throws {
        let headings = #"""
        {"type": "heading", "level": 2, "text": "Über <us>", "anchor": "%C3%9Cber-us"},
        {"type": "heading", "level": 3, "text": "Same", "anchor": "Same"}, {"type": "heading", "level": 3, "text": "Same", "anchor": "Same"},
        {"type": "heading", "level": 1, "text": "1. One", "anchor": "1.-One"}, {"type": "heading", "level": 7, "text": "Learn C #", "anchor": "Learn-C-#"}
        """#
        #expect(try markdown(headings) == """
        ## Über \\<us> {#kit-page--ber-us}

        ### Same {#kit-page--same}

        ### Same {#kit-page--same-2}

        ## 1. One {#kit-page--1-one}

        ###### Learn C \\# {#kit-page--learn-c}

        """)
        // Otherwise, the title would end before `#`.
        let title = try chapter(#""primaryContentSections": []"#, metadata: #""title": "About C#""#)
        #expect(title.markdown.hasPrefix("# About C\\# {#kit-page}\n"))
    }

    @Test func code() throws {
        #expect(try markdown(#"{"type": "codeListing", "syntax": "swift, nocopy", "code": ["let a = \"```\"", "", "b"]}"#) == """
        ````swift
        let a = "```"

        b
        ````

        """)
        let caption = #""metadata": {"title": "A <title>", "abstract": [{"type": "text", "text": "More."}]}"#
        #expect(try markdown(#"{"type": "codeListing", "code": ["a"], \#(caption)}"#) == "```\na\n```\n\n[**A \\<title>** More.]{.caption}\n")
    }

    @Test func diagrams() throws {
        let diagram = #"{"type": "codeListing", "syntax": "mermaid", "code": ["graph LR", "  a --> b"]}"#
        #expect(try markdown(diagram) == "```mermaid\ngraph LR\n  a --> b\n```\n")
        let book = try book(drawsDiagrams: true)
        #expect(try markdown(diagram + ", " + diagram, book: book) == """
        ![Diagram](diagrams/diagram-1.png){.light-only}`<img src="diagrams/diagram-1-dark.png" alt="Diagram" class="dark-only" />`{=html}

        ![Diagram](diagrams/diagram-2.png){.light-only}`<img src="diagrams/diagram-2-dark.png" alt="Diagram" class="dark-only" />`{=html}

        """)
        #expect(book.diagrams == ["graph LR\n  a --> b", "graph LR\n  a --> b"])
    }

    @Test func asides() throws {
        let content = #""content": [\#(paragraph("a")), \#(paragraph("b"))]"#
        #expect(try markdown(#"{"type": "aside", "style": "warning", \#(content)}, {"type": "aside", "style": "note", "name": "1. Remember", \#(content)}"#) == """
        > **Warning**
        >
        > a
        >
        > b

        > **1. Remember**
        >
        > a
        >
        > b

        """)
    }

    @Test func lists() throws {
        func list(_ type: String, _ items: [String], _ extra: String = "") -> String {
            #"{"type": "\#(type)"\#(extra), "items": [\#(items.map { #"{"content": [\#($0)]}"# }.joined(separator: ","))]}"#
        }
        let nested = list("unorderedList", [paragraph("c")])
        #expect(try markdown(list("unorderedList", [paragraph("a"), paragraph("1. b") + ", " + nested])) == """
        -   a
        -   1\\. b
            -   c

        """)
        // A second paragraph, or code, needs space.
        let code = #"{"type": "codeListing", "code": ["x", "", "y"]}"#
        #expect(try markdown(list("orderedList", [paragraph("a") + ", " + code, paragraph("b")], #", "start": 9"#)) == """
        9.  a

            ```
            x

            y
            ```

        10. b

        """)
        #expect(try markdown(#"{"type": "unorderedList", "items": [{"checked": true, "content": [\#(paragraph("a"))]}, {"checked": false, "content": []}]}"#)
            == "-   [x] a\n-   [ ]\n")
        // Otherwise, they would become one list.
        #expect(try markdown(list("orderedList", [paragraph("a")]) + ", " + list("orderedList", [paragraph("b")])) == "1.  a\n\n<!-- -->\n\n1.  b\n")
        #expect(try markdown(list("orderedList", [paragraph("a")]) + ", " + list("unorderedList", [paragraph("b")])) == "1.  a\n\n-   b\n")

        let term = #"{"term": {"inlineContent": [{"type": "text", "text": "- a"}]}, "definition": {"content": [\#(paragraph("b")), \#(paragraph("c"))]}}"#
        #expect(try markdown(#"{"type": "termList", "items": [\#(term)]}"#) == "\\- a\n\n:   b\n\n    c\n")
    }

    @Test func tables() throws {
        func cell(_ text: String) -> String { "[\(paragraph(text))]" }
        let rows = "[[\(cell("a")), \(cell("b|c")), \(cell("1"))], [\(cell("d")), \(cell("e")), \(cell("2"))], [\(cell("f")), [{\"type\": \"codeListing\", \"code\": [\"g\"]}], \(cell("3"))]]"
        let table = #"{"type": "table", "header": "row", "alignments": ["unset", "center", "right"], "rows": \#(rows)}"#
        let (text, renderer) = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(table)]}]"#)
        #expect(text.hasSuffix("""
        | a | b\\|c | 1 |
        | :-- | :-: | --: |
        | d | e | 2 |
        | f |  | 3 |

        """))
        #expect(renderer.warnings == ["a table cell in the book can only contain text"])

        let both = #"{"type": "table", "header": "both", "rows": [[\#(cell("")), \#(cell("x"))], [\#(cell("y")), \#(cell("z"))]], "extendedData": {"1_0": {"colspan": 2, "rowspan": 1}, "1_1": {"colspan": 0, "rowspan": 1}}}"#
        #expect(try markdown(both) == "|  | x |\n| :-- | :-- |\n| **y** |  |\n")
        let none = #"{"type": "table", "header": "none", "rows": [[\#(cell("a"))]]}"#
        #expect(try markdown(none) == "|  |\n| :-- |\n| a |\n")
    }

    @Test func columnsTabsAndSmallPrint() throws {
        let row = #"{"type": "row", "numberOfColumns": 2, "columns": [{"size": 1, "content": [\#(paragraph("a"))]}, {"size": 1, "content": [\#(paragraph("b"))]}]}"#
        let tabs = #"{"type": "tabNavigator", "tabs": [{"title": "One", "content": [\#(paragraph("c"))]}, {"title": "*Two*", "content": [\#(paragraph("d"))]}]}"#
        let small = #"{"type": "small", "inlineContent": [{"type": "text", "text": "e"}]}"#
        #expect(try markdown([row, tabs, small, #"{"type": "thematicBreak"}"#].joined(separator: ",")) == """
        a

        b

        **One**

        c

        **\\*Two\\***

        d

        [e]{.small}

        * * *

        """)
    }

    @Test func images() throws {
        let image = #"{"type": "image", "identifier": "m"}"#
        let alone = #"{"type": "paragraph", "inlineContent": [\#(image)]}"#
        // Pandoc would make a figure with the alternative text as the caption.
        let (text, renderer) = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(alone)]}]"#,
                                           references: media("image", ("/images/Kit/a%20b(1).png", "1x light"), extra: #""alt": "A [b]", "#))
        #expect(text.hasSuffix("\n![A \\[b\\]](images/Kit/a%20b%281%29.png)\\ \n"))
        #expect(renderer.files == ["images/Kit/a b(1).png"])

        let both = media("image", ("/images/l.png", "1x light"), ("/images/l@2x.png", "2x light"), ("/images/d@2x.png", "2x dark"), ("/images/d.png", "1x dark"), extra: #""alt": "\"A\" & <b>", "#)
        #expect(try markdown(alone, references: both) == """
        !["A" \\& \\<b>](images/l.png){.light-only}`<img src="images/d.png" alt="&quot;A&quot; &amp; &lt;b&gt;" class="dark-only" />`{=html}

        """)
        let caption = #"{"type": "image", "identifier": "m", "metadata": {"abstract": [{"type": "text", "text": "a"}]}}"#
        #expect(try markdown(#"{"type": "paragraph", "inlineContent": [\#(caption)]}"#, references: media("image", ("/images/a.png", "1x")))
            == "![](images/a.png)\\ \n\n[a]{.caption}\n")
        #expect(try markdown(#"{"type": "paragraph", "inlineContent": [{"type": "text", "text": "a "}, \#(image)]}"#, references: media("image", ("/images/a.png", "1x")))
            == "a ![](images/a.png)\n")
        // Pandoc would download it.
        #expect(try markdown(alone, references: media("image", ("https://example.com/a.png", "1x"))) == "[https://example.com/a.png](https://example.com/a.png)\n")

        // Pandoc decodes the path of a file.
        let encoded = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(alone)]}]"#,
                                  references: media("image", ("/images/a%25b%23%C3%A4.png", "1x"), ("/images/d%2520.png", "1x dark")))
        #expect(encoded.markdown.hasSuffix(#"\#n![](images/a%25b%23%C3%A4.png){.light-only}`<img src="images/d%2520.png" alt="" class="dark-only" />`{=html}\#n"#))
        #expect(encoded.renderer.files == ["images/a%b#ä.png", "images/d%20.png"])

        // Pandoc would put any file into the book.
        for url in ["/images/../../secret.png", "/images/%2E%2E/secret.png", "/images//../secret.png", "/"] {
            let outside = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(alone)]}]"#,
                                      references: media("image", (url, "1x"), ("/images/../d.png", "1x dark"), extra: #""alt": "A", "#))
            #expect(outside.markdown.hasSuffix("\nA\n"), "\(url)")
            #expect(outside.renderer.files == [])
            #expect(outside.renderer.warnings.first?.hasSuffix("because its path could lead outside the documentation") == true)
        }
        // Typst would fail on a missing picture.
        let missing = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(alone)]}]"#,
                                  references: media("image", ("/images/missing.png", "1x"), extra: #""alt": "A", "#))
        #expect(missing.markdown.hasSuffix("\nA\n"))
        #expect(missing.renderer.warnings == ["the file images/missing.png is missing"])
        let missingDark = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(alone)]}]"#,
                                      references: media("image", ("/images/l.png", "1x"), ("/images/missing.png", "1x dark")))
        #expect(missingDark.markdown.hasSuffix("\n![](images/l.png)\\ \n"))
        #expect(missingDark.renderer.files == ["images/l.png"])

        // A book has no scheme for these to use.
        #expect(try markdown(alone, references: media("image", ("//example.com/a.png", "1x"))) == "[https://example.com/a.png](https://example.com/a.png)\n")

        let darkOutside = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(alone)]}]"#,
                                      references: media("image", ("/images/l.png", "1x"), ("/images/./d.png", "1x dark")))
        #expect(darkOutside.markdown.hasSuffix("\n![](images/l.png)\\ \n"))
        #expect(darkOutside.renderer.warnings == ["the file 'images/./d.png' is left out, because its path could lead outside the documentation"])
    }

    @Test func videos() throws {
        let references = media("video", ("/videos/d.mp4", "1x dark"), ("/videos/l.mp4", "1x light"), extra: #""alt": "b", "poster": "p", "#)
            + ", " + media("image", ("/images/p.png", "1x")).replacing("\"m\"", with: "\"p\"")
        let video = #"{"type": "video", "identifier": "m", "metadata": {"abstract": [{"type": "text", "text": "a"}]}}"#
        #expect(try markdown(video, references: references) == "![](images/p.png)\\ \n\n[a]{.caption}\n")
        #expect(try markdown(video, references: references, book: book(siteURL: "https://example.org/kit"))
            == "![](images/p.png)\\ \n\n[b](https://example.org/kit/videos/l.mp4)\n\n[a]{.caption}\n")
        // Without a poster or a website, only the description is left.
        let bare = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(video)]}]"#,
                               references: media("video", ("/videos/l.mp4", "1x"), extra: #""alt": "1. b", "#))
        #expect(bare.markdown.hasSuffix("\n1\\. b\n\n[a]{.caption}\n"))
        #expect(bare.renderer.warnings == ["the video 'm' has no poster, and the book cannot lead to it without 'site_url'"])
    }

    @Test func links() throws {
        #expect(try markdown(link("o"), references: topic("o", "/documentation/kit/other")) == "[Title \\<o>](#kit-other)\n")
        #expect(try markdown(link("o"), references: topic("o", "/documentation/kit/other", #", "fragments": []"#)) == "[`Title <o>`](#kit-other)\n")
        #expect(try markdown(link("o", #", "overridingTitle": "x", "overridingTitleInlineContent": [{"type": "codeVoice", "code": "x"}]"#),
                             references: topic("o", "/documentation/kit/other#%C3%9C-1")) == "[`x`](#kit-other)\n")
        #expect(try markdown(link("e"), references: #""e": {"type": "link", "identifier": "e", "title": "E", "titleInlineContent": [{"type": "text", "text": "E & F"}], "url": "https://example.com/?a=(1)"}"#)
            == "[E \\& F](https://example.com/?a=%281%29)\n")
        #expect(try markdown(link("u"), references: #""u": {"type": "unresolvable", "identifier": "u", "title": "Swift.Int"}"#) == "`Swift.Int`\n")
        #expect(try markdown(link("https://example.com/elsewhere")) == "[Found](https://example.com/elsewhere)\n")
        let inactive = #"{"type": "paragraph", "inlineContent": [{"type": "reference", "identifier": "o", "isActive": false}]}"#
        #expect(try markdown(inactive, references: topic("o", "/documentation/kit/other")) == "Title \\<o>\n")

        // A page that the book leaves out is on the website, if there is one.
        let symbol = topic("s", "/documentation/kit/symbol#a%20b")
        #expect(try markdown(link("s"), references: symbol) == "Title \\<s>\n")
        #expect(try markdown(link("s"), references: symbol, book: book(siteURL: "https://example.org/kit/"))
            == "[Title \\<s>](https://example.org/kit/documentation/kit/symbol/#a-b)\n")
        let missing = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(link("g"))]}]"#, references: topic("g", "/documentation/kit/gone"))
        #expect(missing.renderer.warnings == ["there is no page for the link to '/documentation/kit/gone'"])
    }

    @Test func linksWithoutDoc() throws {
        func web(_ url: String) -> String { #""w": {"type": "link", "identifier": "w", "title": "x", "url": "\#(url)"}"# }
        func site() throws -> BookIndex { try book(siteURL: "https://example.org/kit") }
        #expect(try markdown(link("w"), references: web("../other/"), book: site()) == "[x](#kit-other)\n")
        #expect(try markdown(link("w"), references: web("/documentation/kit#Top"), book: site()) == "[x](#kit)\n")
        #expect(try markdown(link("w"), references: web("/documentation/kit/symbol"), book: site()) == "[x](https://example.org/kit/documentation/kit/symbol/)\n")
        #expect(try markdown(link("w"), references: web("/downloads/a.zip?b#c"), book: site()) == "[x](https://example.org/kit/downloads/a.zip?b#c)\n")
        #expect(try markdown(link("w"), references: web("../other/")) == "[x](#kit-other)\n")
        #expect(try markdown(link("w"), references: web("/downloads/a.zip")) == "x\n")
        // A book has no scheme for these to use.
        #expect(try markdown(link("w"), references: web("//example.org/x")) == "[x](https://example.org/x)\n")
        // With `directory_urls: false`, the website adds `.html`, but a link can name the page as DocC does.
        func flat() throws -> BookIndex { try book(siteURL: "https://example.org/kit", directoryURLs: false) }
        #expect(try markdown(link("w"), references: web("/documentation/kit/other#Top"), book: flat()) == "[x](#kit-other)\n")
        #expect(try markdown(link("w"), references: web("/documentation/kit/other.html"), book: flat()) == "[x](#kit-other)\n")
        #expect(try markdown(link("w"), references: web("/documentation/kit/symbol"), book: flat()) == "[x](https://example.org/kit/documentation/kit/symbol.html)\n")
        // DocC does not check these.
        let missing = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(link("w"))]}]"#, references: web("/documentation/kit/gone#a"), book: site())
        #expect(missing.markdown.hasSuffix("\nx\n"))
        #expect(missing.renderer.warnings == ["there is no page for the link to '/documentation/kit/gone#a'"])
        let unsafe = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(link("w"))]}]"#, references: web("javascript:alert(1)"))
        #expect(unsafe.markdown.hasSuffix("\nx\n"))
        #expect(unsafe.renderer.warnings == ["the link to 'javascript:alert(1)' is left out, because it can run code"])
    }

    @Test func anchors() throws {
        let book = try book()
        let heading = #"{"type": "heading", "level": 2, "text": "Über", "anchor": "%C3%9Cber"}"#
        #expect(try markdown([link("o"), link("p"), heading].joined(separator: ","),
                             references: [topic("o", "/documentation/kit/other#Gone"), topic("p", "/documentation/kit/page#%C3%9Cber")].joined(separator: ","), book: book)
            == "[Title \\<o>](#kit-other)\n\n[Title \\<p>](#kit-page--ber)\n\n## Über {#kit-page--ber}\n")
        #expect(book.brokenLinks() == ["/documentation/kit/page: there is no heading 'Gone' on /documentation/kit/other"])

        // A link to `Top` leads to such a heading if there is one, and otherwise to the top of the page.
        let top = #"{"type": "heading", "level": 2, "text": "Top", "anchor": "Top"}"#
        let topBook = try DoxieDocsSiteTests.book()
        #expect(try markdown([link("o"), link("p"), top].joined(separator: ","),
                             references: [topic("o", "/documentation/kit/other#top"), topic("p", "/documentation/kit/page#Top")].joined(separator: ","), book: topBook)
            == "[Title \\<o>](#kit-other)\n\n[Title \\<p>](#kit-page--top)\n\n## Top {#kit-page--top}\n")
        #expect(topBook.brokenLinks() == [])
    }

    @Test func topicGroups() throws {
        let references = [
            topic("o", "/documentation/kit/other", #", "abstract": [{"type": "text", "text": "1. Other"}, {"type": "image", "identifier": "i"}]"#),
            topic("s", "/documentation/kit/symbol", #", "required": true"#),
            #""u": {"type": "unresolvable", "identifier": "u", "title": "Swift.Sendable"}"#,
        ].joined(separator: ",")
        let sections = #"""
        "topicSections": [{"title": "One", "identifiers": ["o", "s"]}, {"title": "Two", "identifiers": ["s"]}],
        "relationshipsSections": [{"title": "Conforms To", "identifiers": ["u"]}]
        """#
        let (text, renderer) = try chapter(sections, references: references)
        #expect(renderer.warnings == [])
        #expect(text == """
        # Page {#kit-page}

        ## Topics {#kit-page--topics}

        ### One {#kit-page--one}

        -   [Title \\<o>](#kit-other)\\
            1\\. Other

        ## Relationships {#kit-page--relationships}

        ### Conforms To {#kit-page--conforms-to}

        -   `Swift.Sendable`

        """)
        let site = try chapter(sections, references: references, book: book(siteURL: "https://example.org"))
        #expect(site.markdown.contains("""
        -   [Title \\<s>](https://example.org/documentation/kit/symbol/) *Required*

        ### Two {#kit-page--two}

        -   [Title \\<s>](https://example.org/documentation/kit/symbol/) *Required*
        """))
    }

    @Test func symbolPage() throws {
        let references = #""t": {"type": "unresolvable", "identifier": "t", "title": "T"}"#
        let fields = #"""
        "abstract": [{"type": "text", "text": "A box."}],
        "primaryContentSections": [
            {"kind": "declarations", "declarations": [{"tokens": [{"kind": "keyword", "text": "struct"}, {"kind": "text", "text": " "}, {"kind": "identifier", "text": "Box"}, {"kind": "text", "text": "<"}, {"kind": "typeIdentifier", "text": "T", "identifier": "t"}, {"kind": "text", "text": ">"}], "platforms": ["macOS"]}]},
            {"kind": "parameters", "parameters": [{"name": "a", "content": [{"type": "paragraph", "inlineContent": [{"type": "text", "text": "The a."}]}]}]},
            {"kind": "mentions", "mentions": ["o"]}
        ]
        """#
        let metadata = #"""
        "title": "Box", "roleHeading": "Structure", "symbolKind": "struct", "required": true,
        "platforms": [{"name": "macOS", "introducedAt": "13.0"}, {"name": "iOS", "introducedAt": "16.0", "deprecatedAt": "17.0"}, {"name": "tvOS", "unavailable": true}],
        "conformance": {"availabilityPrefix": [{"type": "text", "text": "Available when"}], "conformancePrefix": [], "constraints": [{"type": "codeVoice", "code": "T"}, {"type": "text", "text": " is "}, {"type": "codeVoice", "code": "Equatable"}, {"type": "text", "text": "."}]}
        """#
        let (text, renderer) = try chapter(fields, kind: "symbol", metadata: metadata, references: references + ", " + topic("o", "/documentation/kit/other"))
        #expect(renderer.warnings == [])
        #expect(text == """
        # `Box` {#kit-page}

        *Structure*

        A box.

        Availability: macOS 13.0+, iOS 16.0–17.0 Deprecated

        *Required*

        Available when `T` is `Equatable`.

        ```swift
        struct Box<T>
        ```

        ## Parameters {#kit-page--parameters}

        `a`

        :   The a.

        ## Mentioned In {#kit-page--mentions}

        -   [Title \\<o>](#kit-other)

        """)
    }

    @Test func problemsAreWarnings() throws {
        let (_, renderer) = try chapter(#"""
        "primaryContentSections": [{"kind": "future"}, {"kind": "content", "content": [{"type": "hologram"}, {"type": "paragraph", "inlineContent": [{"type": "smell"}, {"type": "image", "identifier": "gone"}, {"type": "reference", "identifier": "nowhere", "isActive": true}]}]}]
        """#)
        #expect(renderer.warnings == [
            "the section 'future' is not supported", "the element 'hologram' is not supported", "the element 'smell' is not supported",
            "the image 'gone' is missing", "the target of the link 'nowhere' is missing",
        ])
    }
}
