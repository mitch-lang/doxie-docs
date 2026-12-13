@testable import DoxieDocsSite
import Foundation
import Testing

/// The book contains `/documentation/kit`, `/documentation/kit/page`, and `/documentation/kit/other`. The documentation also
/// has `/documentation/kit/symbol`, which the book leaves out.
private func book(siteURL: String? = nil, drawsDiagrams: Bool = false, directoryURLs: Bool = true) throws -> BookIndex {
    let yaml = "site_name: Kit\ndocs:\n  - catalog: Kit.docc\n" + (siteURL.map { "site_url: \($0)\n" } ?? "")
        + (directoryURLs ? "" : "directory_urls: false\n")
    let chapters = ["/documentation/kit", "/documentation/kit/page", "/documentation/kit/other"]
    return BookIndex(chapters: chapters, pages: chapters + ["/documentation/kit/symbol"], configuration: try Configuration(yaml: yaml), root: URL(fileURLWithPath: "/project"), drawsDiagrams: drawsDiagrams)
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
    // The archive has all files in its folders, except those named `missing`, and those of another archive, which are on the
    // website. The theme has two files.
    let siteFile = { (path: String) -> SourceFile? in
        let isInFolder = ["images", "videos", "downloads"].contains(path.prefix { $0 != "/" }) && path.split(separator: "/").last?.contains(".") == true
            && !path.hasSuffix("/index.html")
        let isOfTheme = ["documentation/reference.pdf", "documentation/examples/index.html", "guide.pdf", "examples/index.html", "downloads/examples/index.html"]
            .contains(path)
        // On Linux, the archive can spell a name in another Unicode form.
        for spelled in ["images/cafe\u{301}.png", "downloads/cafe\u{301}.zip"] where path == spelled {
            return SourceFile(path: spelled, file: URL(fileURLWithPath: "/archive").appendingPathComponent(spelled))
        }
        guard !path.contains("missing"), isInFolder || isOfTheme else { return nil }
        return SourceFile(path: path, file: URL(fileURLWithPath: "/archive").appendingPathComponent(path))
    }
    let archiveFile = { (path: String) in path.contains("/Other/") ? nil : siteFile(path) }
    let renderer = MarkdownRenderer(path: "/documentation/kit/page", node: node, book: book, archiveFile: archiveFile, siteFile: siteFile) {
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
        ("Table: a", "Table\\: a"), ("table: a", "table\\: a"), ("Tables: a", "Tables: a"),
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
        See\\![Title \\<o>](#kit-other) ^Title\\ \\\\\\<o>^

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
        // Text that looks like a checkbox stays text.
        #expect(try markdown(list("unorderedList", [paragraph("[x] is an array"), paragraph("[ ] too")])) == "-   []{}\\[x\\] is an array\n-   []{}\\[ \\] too\n")
        #expect(try markdown(#"{"type": "unorderedList", "items": [{"checked": true, "content": [\#(paragraph("[x] twice"))]}]}"#) == "-   [x] \\[x\\] twice\n")
        // Otherwise, Pandoc would read the code after the checkbox as text.
        let listing = #"{"type": "codeListing", "syntax": "swift", "code": ["a", "b"]}"#
        let task = try markdown(#"{"type": "unorderedList", "items": [{"checked": true, "content": [\#(listing)]}]}"#)
        #expect(task == "-   [x]\n\n    ```swift\n    a\n    b\n    ```\n")
        // Pandoc's Markdown reader starts a list inside a list item at 1, so the book's filter starts it where the span says.
        let continued = list("orderedList", [paragraph("c"), paragraph("d")], #", "start": 3"#)
        #expect(try markdown(list("unorderedList", [paragraph("a") + ", " + continued])) == """
        -   a
            1.  []{start="3"}c
            2.  d

        """)
        #expect(try markdown(list("unorderedList", [list("orderedList", [code], #", "start": 3"#)])) == """
        -   1.  []{start="3"}

                ```
                x

                y
                ```

        """)
        // Otherwise, they would become one list.
        #expect(try markdown(list("orderedList", [paragraph("a")]) + ", " + list("orderedList", [paragraph("b")])) == "1.  a\n\n```{=typst}\n#v(0pt)\n```\n\n1.  b\n")
        #expect(try markdown(list("orderedList", [paragraph("a")]) + ", " + list("unorderedList", [paragraph("b")])) == "1.  a\n\n-   b\n")

        let term = #"{"term": {"inlineContent": [{"type": "text", "text": "- a"}]}, "definition": {"content": [\#(paragraph("b")), \#(paragraph("c"))]}}"#
        #expect(try markdown(#"{"type": "termList", "items": [\#(term)]}"#) == "\\- a\n\n:   b\n\n    c\n")
        // Pandoc's Markdown reader reads a definition as it reads a list item.
        let defined = #"{"term": {"inlineContent": [{"type": "text", "text": "a"}]}, "definition": {"content": [\#(paragraph("b")), \#(continued)]}}"#
        #expect(try markdown(#"{"type": "termList", "items": [\#(defined)]}"#) == "a\n\n:   b\n    1.  []{start=\"3\"}c\n    2.  d\n")
        // Text that looks like a checkbox stays text there too.
        let array = #"{"term": {"inlineContent": [{"type": "text", "text": "a"}]}, "definition": {"content": [\#(paragraph("[x] is an array"))]}}"#
        #expect(try markdown(#"{"type": "termList", "items": [\#(array)]}"#) == "a\n\n:   []{}\\[x\\] is an array\n")

        // Two lists of the same kind in an item need space between them, or they would become one.
        let two = list("unorderedList", [paragraph("a") + ", " + list("orderedList", [paragraph("b")]) + ", " + list("orderedList", [paragraph("c")], #", "start": 7"#)])
        #expect(try markdown(two) == """
        -   a

            1.  b

            ```{=typst}
            #v(0pt)
            ```

            1.  []{start="7"}c

        """)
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
        // Strong text in a header stays strong text, without its own asterisks.
        let strong = #"{"type": "paragraph", "inlineContent": [{"type": "strong", "inlineContent": [{"type": "text", "text": "y"}]}, {"type": "text", "text": " z"}]}"#
        let column = #"{"type": "table", "header": "column", "rows": [[[\#(strong)], \#(cell("w"))]]}"#
        let header = try markdown(column)
        #expect(header == "|  |  |\n| :-- | :-- |\n| **y z** | w |\n")
        let none = #"{"type": "table", "header": "none", "rows": [[\#(cell("a"))]]}"#
        #expect(try markdown(none) == "|  |\n| :-- |\n| a |\n")
    }

    /// An archive can have any number at the start of a list.
    @Test func listsThatStartAnywhere() throws {
        let list = #"{"type": "orderedList", "start": 9223372036854775807, "items": [{"content": [\#(paragraph("a"))]}, {"content": [\#(paragraph("b"))]}]}"#
        #expect(try markdown(list) == "9223372036854775807. a\n9223372036854775807. b\n")
    }

    /// Lists in two columns stay two.
    @Test func listsInColumns() throws {
        let list = #"{"type": "orderedList", "items": [{"content": [\#(paragraph("a"))]}]}"#
        let row = #"{"type": "row", "numberOfColumns": 2, "columns": [{"size": 1, "content": [\#(list)]}, {"size": 1, "content": [\#(list)]}]}"#
        let separator = "\n\n```{=typst}\n#v(0pt)\n```\n\n"
        #expect(try markdown(row) == "1.  a" + separator + "1.  a\n")
        // Also with lists before and after the row, or after tabs.
        #expect(try markdown([list, row, list].joined(separator: ",")) == ["1.  a", "1.  a", "1.  a", "1.  a"].joined(separator: separator) + "\n")
        let tabs = #"{"type": "tabNavigator", "tabs": [{"title": "One", "content": [\#(list)]}]}"#
        #expect(try markdown([list, tabs, list].joined(separator: ",")) == "1.  a\n\n**One**\n\n1.  a" + separator + "1.  a\n")
        let empty = #"{"type": "tabNavigator", "tabs": [{"title": "One", "content": []}]}"#
        #expect(try markdown([empty, list].joined(separator: ",")) == "**One**\n\n1.  a\n")
        // A list of links is a bullet list too.
        let links = #"{"type": "links", "style": "list", "items": ["o"]}"#
        let bullets = #"{"type": "unorderedList", "items": [{"content": [\#(paragraph("a"))]}]}"#
        #expect(try markdown([bullets, links, bullets].joined(separator: ","), references: topic("o", "/documentation/kit/other"))
            == ["-   a", "-   [Title \\<o>](#kit-other)", "-   a"].joined(separator: separator) + "\n")
        // Pandoc would make the definition of a single term the caption of a table after it.
        let terms = #"{"type": "termList", "items": [{"term": {"inlineContent": [{"type": "text", "text": "a"}]}, "definition": {"content": [\#(paragraph("b"))]}}]}"#
        let table = #"{"type": "table", "header": "row", "rows": [[[\#(paragraph("c"))]], [[\#(paragraph("d"))]]]}"#
        let caption = try markdown([terms, table].joined(separator: ","))
        #expect(caption == "a\n\n:   b" + separator + "| c |\n| :-- |\n| d |\n")
        let termsInTabs = #"{"type": "tabNavigator", "tabs": [{"title": "One", "content": [\#(terms)]}]}"#
        let tableInRow = #"{"type": "row", "numberOfColumns": 1, "columns": [{"size": 1, "content": [\#(table)]}]}"#
        #expect(try markdown([termsInTabs, tableInRow].joined(separator: ",")) == "**One**\n\na\n\n:   b" + separator + "| c |\n| :-- |\n| d |\n")
    }

    /// Names can come out the same, such as those without Latin letters. The next number is after the last one for the name.
    @Test func idsOfTheSameName() throws {
        let book = try book()
        let pages = ["page", "page-3", "Page", "PAGE", "pAge"].map { book.heading(on: "/documentation/kit/\($0)", anchor: nil) }
        #expect(pages == ["kit-page", "kit-page-3", "kit-page-2", "kit-page-4", "kit-page-5"])
        let anchors = ["見出し", "概要", "使い方"].map { book.heading(on: "/documentation/kit/page", anchor: $0) }
        #expect(anchors == ["kit-page--", "kit-page---2", "kit-page---3"])
        // Headings with the same text on a page, as the website numbers them.
        let headings = ["Same", "Same-3", "Same", "Same", "Same"].map { book.heading(on: "/documentation/kit/other", anchor: $0) }
        #expect(headings == ["kit-other--same", "kit-other--same-3", "kit-other--same-2", "kit-other--same-4", "kit-other--same-5"])
    }

    /// A broken archive can have a link whose title has the link itself.
    @Test func linkInItsOwnTitle() throws {
        let references = #""e": {"type": "link", "identifier": "e", "title": "E", "titleInlineContent": [{"type": "text", "text": "See "}, {"type": "reference", "identifier": "e", "isActive": true}], "url": "https://example.com/"}"#
        let small = #"{"type": "paragraph", "inlineContent": [{"type": "superscript", "inlineContent": [{"type": "reference", "identifier": "e", "isActive": true}]}]}"#
        let (markdown, renderer) = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(link("e")), \#(small)]}]"#, references: references)
        #expect(markdown.hasSuffix("[See E](https://example.com/)\n\n^See\\ E^\n"))
        #expect(renderer.warnings == ["the title of the link 'e' contains the link itself"])
    }

    @Test func columnsTabsAndSmallPrint() throws {
        let row = #"{"type": "row", "numberOfColumns": 2, "columns": [{"size": 1, "content": [\#(paragraph("a"))]}, {"size": 1, "content": [\#(paragraph("b"))]}]}"#
        let tabs = #"{"type": "tabNavigator", "tabs": [{"title": "One", "content": [\#(paragraph("c"))]}, {"title": "*Two*", "content": [\#(paragraph("d"))]}]}"#
        // The tabs on the website have IDs, which the headings after them cannot have.
        let afterTabs = #"{"type": "heading", "level": 2, "text": "tabs-1-2", "anchor": "tabs-1-2"}"#
        #expect(try markdown(tabs + ", " + afterTabs).hasSuffix("## tabs-1-2 {#kit-page--tabs-1-2-2}\n"))
        // Tabs in a tab have the next number, and those after them the one before.
        let nested = #"{"type": "tabNavigator", "tabs": [{"title": "One", "content": [\#(tabs)]}, {"title": "Two", "content": []}]}"#
        #expect(try markdown(nested + ", " + afterTabs).hasSuffix("## tabs-1-2 {#kit-page--tabs-1-2-2}\n"))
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
        // The book copies a file with the name that it has in the archive, which a link can spell in another Unicode form.
        let spelled = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(alone)]}]"#, references: media("image", ("/images/caf\u{E9}.png", "1x")))
        #expect(spelled.markdown.hasSuffix("![](images/cafe%CC%81.png)\\ \n"))
        #expect(spelled.renderer.files.map { Array($0.utf8) } == [Array("images/cafe\u{301}.png".utf8)])
        let found = SourceFile("images/caf\u{E9}.png", in: ["images/cafe\u{301}.png": URL(fileURLWithPath: "/archive/images/cafe\u{301}.png")])
        #expect(found.map { Array($0.path.utf8) } == Array("images/cafe\u{301}.png".utf8))
        // If the archive lacks a variant, the book shows another one, for the same scale first.
        let variants = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(alone)]}]"#, references: media("image",
            ("/images/missing.png", "1x"), ("/images/a@2x.png", "2x"), ("/images/d.png", "1x dark"), ("/images/missing-d@2x.png", "2x dark"), ("/images/e@2x.png", "2x dark")))
        #expect(variants.markdown.hasSuffix(#"\#n![](images/a%402x.png){.light-only}`<img src="images/e%402x.png" alt="" class="dark-only" />`{=html}\#n"#))
        #expect(variants.renderer.warnings == ["the file images/missing.png is missing", "the file images/missing-d@2x.png is missing"])
        // A dark one, if the archive has none of the others.
        let onlyDark = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(alone)]}]"#,
                                   references: media("image", ("/images/missing.png", "1x"), ("/images/d.png", "1x dark")))
        #expect(onlyDark.markdown.hasSuffix("\n![](images/d.png)\\ \n"))
        #expect(onlyDark.renderer.warnings == ["the file images/missing.png is missing"])
        // Without a file, the description is left.
        let empty = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(alone)]}]"#,
                                references: media("image", extra: #""alt": "- A", "#))
        #expect(empty.markdown.hasSuffix("\n\n\\- A\n"))
        #expect(empty.renderer.warnings == ["the image 'm' has no file"])
        // An image on the web that could run code is only its description.
        let unsafe = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(alone)]}]"#,
                                 references: media("image", ("javascript:alert(1)", "1x"), extra: #""alt": "A", "#))
        #expect(unsafe.markdown.hasSuffix("\n\nA\n"))
        #expect(unsafe.renderer.warnings == ["the link to 'javascript:alert(1)' is left out, because it can run code"])
        // Also in the summary of a page.
        let summary = try chapter(#""abstract": [\#(image)], "primaryContentSections": []"#, references: media("image", ("/images/a.png", "1x"), extra: #""alt": "A diagram", "#))
        #expect(summary.markdown.hasSuffix("{#kit-page}\n\n![A diagram](images/a.png)\\ \n"))
        // Without the image, its description is a paragraph, which should not start another block.
        for (alt, text) in [("# Architecture", "\\# Architecture"), ("1. Diagram", "1\\. Diagram")] {
            let missing = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(alone)]}]"#,
                                      references: media("image", ("/images/missing.png", "1x"), extra: #""alt": "\#(alt)", "#))
            #expect(missing.markdown.hasSuffix("\n\n" + text + "\n"))
        }
        // Pandoc shows a link in a link as Markdown, so there it is only text. An image of the book stays.
        let linked = #"{"type": "paragraph", "inlineContent": [{"type": "reference", "identifier": "e", "isActive": true}]}"#
        let ci = #""e": {"type": "link", "identifier": "e", "title": "E", "titleInlineContent": [\#(image)], "url": "https://example.com/ci"}"#
        #expect(try markdown(linked, references: media("image", ("https://example.com/badge.svg", "1x"), extra: #""alt": "CI", "#) + "," + ci)
            == "[CI](https://example.com/ci)\n")
        #expect(try markdown(linked, references: media("image", ("/images/a.png", "1x")) + "," + ci) == "[![](images/a.png)](https://example.com/ci)\n")
        let titled = #"{"type": "paragraph", "inlineContent": [{"type": "reference", "identifier": "e", "isActive": true, "overridingTitleInlineContent": [{"type": "reference", "identifier": "o", "isActive": true}]}]}"#
        #expect(try markdown(titled, references: ci + "," + topic("o", "/documentation/kit/other")) == "[Title \\<o>](https://example.com/ci)\n")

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
        // A link that a reader can see, without a description.
        #expect(try markdown(video, references: references.replacing(#""alt": "b""#, with: #""alt": " ""#), book: book(siteURL: "https://example.org/kit"))
            == "![](images/p.png)\\ \n\n[Video](https://example.org/kit/videos/l.mp4)\n\n[a]{.caption}\n")
        // A video on the web that could run code is only its poster.
        let unsafe = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(video)]}]"#,
                                 references: references.replacing("/videos/l.mp4", with: "javascript:alert(1)"))
        #expect(unsafe.markdown.hasSuffix("\n![](images/p.png)\\ \n\n[a]{.caption}\n"))
        #expect(unsafe.renderer.warnings == ["the link to 'javascript:alert(1)' is left out, because it can run code"])
        // Without a poster or a website, only the description is left.
        let bare = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(video)]}]"#,
                               references: media("video", ("/videos/l.mp4", "1x"), extra: #""alt": "1. b", "#))
        #expect(bare.markdown.hasSuffix("\n1\\. b\n\n[a]{.caption}\n"))
        #expect(bare.renderer.warnings == ["the book shows neither a poster of the video 'm' nor a link to it on the website"])

        // A missing poster, or a missing video, which the website leaves out.
        let lostPoster = media("video", ("/videos/l.mp4", "1x"), extra: #""alt": "b", "poster": "p", "#)
            + ", " + media("image", ("/images/missing.png", "1x")).replacing("\"m\"", with: "\"p\"")
        let posterless = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(video)]}]"#, references: lostPoster)
        #expect(posterless.markdown.hasSuffix("\nb\n\n[a]{.caption}\n"))
        #expect(posterless.renderer.warnings == [
            "the file images/missing.png is missing", "the book shows neither a poster of the video 'm' nor a link to it on the website",
        ])
        // A poster that is not there is a missing image, also with a link to the video.
        let site = try book(siteURL: "https://example.org/kit")
        for (poster, warning) in [
            ("", "the image 'p' is missing"), (", " + topic("p", "/documentation/kit/other"), "the image 'p' is missing"),
            (", " + media("image").replacing("\"m\"", with: "\"p\""), "the image 'p' has no file"),
        ] {
            let unseen = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(video)]}]"#,
                                     references: media("video", ("/videos/l.mp4", "1x"), extra: #""alt": "b", "poster": "p", "#) + poster, book: site)
            #expect(unseen.markdown.hasSuffix("\n[b](https://example.org/kit/videos/l.mp4)\n\n[a]{.caption}\n"), "\(warning)")
            #expect(unseen.renderer.warnings == [warning])
        }
        let lost = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(video)]}]"#,
                               references: media("video", ("/videos/missing.mp4", "1x"), extra: #""alt": "b", "#), book: site)
        #expect(lost.markdown.hasSuffix("\nb\n\n[a]{.caption}\n"))
        #expect(lost.renderer.warnings == [
            "the file videos/missing.mp4 is missing", "the book shows neither a poster of the video 'm' nor a link to it on the website",
        ])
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

        // In a table, `|` would end a cell, and Pandoc would read `&copy;` as `©`.
        #expect(MarkdownRenderer.destination("https://example.org/a|b?c&copy;=d") == #"https://example.org/a%7Cb?c\&copy;=d"#)

        // An author chose these pages, so the list keeps them, as text if they are neither in the book nor on the website.
        let chosen = #"{"type": "links", "style": "list", "items": ["s", "o"]}"#
        #expect(try markdown(chosen, references: [symbol, topic("o", "/documentation/kit/other")].joined(separator: ","))
            == "-   Title \\<s>\n-   [Title \\<o>](#kit-other)\n")

        // The website leaves out a download that the archive does not have.
        func download(_ url: String) -> String { #""d": {"type": "download", "identifier": "d", "url": "\#(url)"}"# }
        #expect(try markdown(link("d"), references: download("/downloads/a.zip"), book: book(siteURL: "https://example.org/kit"))
            == "[/downloads/a.zip](https://example.org/kit/downloads/a.zip)\n")
        let lost = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(link("d"))]}]"#,
                               references: download("/downloads/missing.zip"), book: book(siteURL: "https://example.org/kit"))
        #expect(lost.markdown.hasSuffix("\n/downloads/missing.zip\n"))
        #expect(lost.renderer.warnings == ["the file downloads/missing.zip is missing"])
        // The website contains the files of all archives.
        let other = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(link("d"))]}]"#,
                                references: download("/downloads/Other/a.zip"), book: book(siteURL: "https://example.org/kit"))
        #expect(other.markdown.hasSuffix("\n[/downloads/Other/a.zip](https://example.org/kit/downloads/Other/a.zip)\n"))
        #expect(other.renderer.warnings == [])
        // Nor does it link to one that DocC does not, nor look for the file.
        let unlinked = #"{"type": "paragraph", "inlineContent": [{"type": "reference", "identifier": "d", "isActive": false}]}"#
        #expect(try markdown(unlinked, references: download("/downloads/missing.zip"), book: book(siteURL: "https://example.org/kit")) == "/downloads/missing.zip\n")

        // Pandoc would read two pieces of code that follow each other as one, with two backticks in it.
        let code = #"{"type": "paragraph", "inlineContent": [{"type": "codeVoice", "code": "Type"}, {"type": "codeVoice", "code": ".member"}]}"#
        #expect(try markdown(code) == "`Type`[]{}`.member`\n")
        // Emphasis too, which would be text, or one.
        func styled(_ type: String, _ text: String) -> String { #"{"type": "\#(type)", "inlineContent": [{"type": "text", "text": "\#(text)"}]}"# }
        let emphasis = #"{"type": "paragraph", "inlineContent": [\#(styled("emphasis", "a")), \#(styled("emphasis", "b")), \#(styled("strong", "c")), \#(styled("strong", "d")), \#(styled("strikethrough", "e")), \#(styled("strikethrough", "f"))]}"#
        #expect(try markdown(emphasis) == "*a*[]{}*b*[]{}**c**[]{}**d**~~e~~[]{}~~f~~\n")
        // A style inside the same style looks the same as only the outer one, which Markdown can say.
        func nested(_ outer: String, _ inner: String) -> String {
            #"{"type": "paragraph", "inlineContent": [{"type": "\#(outer)", "inlineContent": [{"type": "text", "text": "See "}, \#(styled(inner, "it"))]}]}"#
        }
        #expect(try markdown(nested("emphasis", "emphasis")) == "*See it*\n")
        #expect(try markdown(nested("strong", "strong")) == "**See it**\n")
        #expect(try markdown(nested("emphasis", "strong")) == "*See **it***\n")
        // Such as a link to a symbol that is neither in the book nor on the website.
        let linked = #"{"type": "paragraph", "inlineContent": [{"type": "reference", "identifier": "s", "isActive": true, "overridingTitleInlineContent": [{"type": "codeVoice", "code": "Type"}]}, {"type": "codeVoice", "code": ".member"}]}"#
        #expect(try markdown(linked, references: symbol) == "`Type`[]{}`.member`\n")
    }

    @Test func linksWithoutDoc() throws {
        func web(_ url: String) -> String { #""w": {"type": "link", "identifier": "w", "title": "x", "url": "\#(url)"}"# }
        func site() throws -> BookIndex { try book(siteURL: "https://example.org/kit") }
        #expect(try markdown(link("w"), references: web("../other/"), book: site()) == "[x](#kit-other)\n")
        #expect(try markdown(link("w"), references: web("/documentation/kit#Top"), book: site()) == "[x](#kit)\n")
        #expect(try markdown(link("w"), references: web("/documentation/kit/symbol"), book: site()) == "[x](https://example.org/kit/documentation/kit/symbol/)\n")
        // The theme of the website can have files there, and elsewhere.
        #expect(try markdown(link("w"), references: web("/documentation/reference.pdf"), book: site()) == "[x](https://example.org/kit/documentation/reference.pdf)\n")
        #expect(try markdown(link("w"), references: web("/guide.pdf"), book: site()) == "[x](https://example.org/kit/guide.pdf)\n")
        #expect(try markdown(link("w"), references: web("/examples"), book: site()) == "[x](https://example.org/kit/examples)\n")
        #expect(try markdown(link("w"), references: web("/documentation/examples"), book: site()) == "[x](https://example.org/kit/documentation/examples)\n")
        #expect(try markdown(link("w"), references: web("/downloads/examples"), book: site()) == "[x](https://example.org/kit/downloads/examples)\n")
        // Pagefind writes the script that the website loads, and other files with names that change from version to version.
        #expect(try markdown(link("w"), references: web("/pagefind/pagefind.js"), book: site()) == "[x](https://example.org/kit/pagefind/pagefind.js)\n")
        let search = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(link("w"))]}]"#, references: web("/pagefind/missing.pdf"), book: site())
        #expect(search.markdown.hasSuffix("[x](https://example.org/kit/pagefind/missing.pdf)\n"))
        #expect(search.renderer.warnings == ["dxd cannot tell whether Pagefind writes pagefind/missing.pdf, for the link to '/pagefind/missing.pdf'"])
        // With the name that the website has, which the link can spell in another Unicode form.
        #expect(try markdown(link("w"), references: web("/downloads/caf%C3%A9.zip"), book: site()) == "[x](https://example.org/kit/downloads/cafe%CC%81.zip)\n")
        // The website writes some files itself.
        #expect(try markdown(link("w"), references: web("/sitemap.xml"), book: site()) == "[x](https://example.org/kit/sitemap.xml)\n")
        let unknown = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(link("w"))]}]"#, references: web("/missing.pdf"), book: site())
        #expect(unknown.markdown.hasSuffix("\nx\n"))
        #expect(unknown.renderer.warnings == ["the website has no file missing.pdf for the link to '/missing.pdf'"])
        // A page that the book leaves out has the headings that the website gives it.
        let anchored = try site()
        anchored.anchorsOnWebsite = { $0 == "/documentation/kit/symbol" ? ["Some-Heading"] : nil }
        // If dxd cannot tell, the link keeps its anchor, with a warning.
        struct Broken: Error, CustomStringConvertible { var description: String { "broken" } }
        let uncertain = try book(siteURL: "https://example.org/kit")
        uncertain.anchorsOnWebsite = { _ in throw Broken() }
        let unchecked = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(link("w"))]}]"#, references: web("/documentation/kit/symbol#Gone"), book: uncertain)
        #expect(unchecked.markdown.hasSuffix("[x](https://example.org/kit/documentation/kit/symbol/#Gone)\n"))
        #expect(unchecked.renderer.warnings == ["dxd cannot tell whether /documentation/kit/symbol has the heading 'Gone': broken"])
        #expect(try markdown(link("w"), references: web("/documentation/kit/symbol#Some%20Heading"), book: anchored)
            == "[x](https://example.org/kit/documentation/kit/symbol/#Some-Heading)\n")
        #expect(try markdown(link("w"), references: web("/documentation/kit/symbol#top"), book: anchored) == "[x](https://example.org/kit/documentation/kit/symbol/#top)\n")
        let gone = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(link("w"))]}]"#, references: web("/documentation/kit/symbol#Gone"), book: anchored)
        #expect(gone.markdown.hasSuffix("[x](https://example.org/kit/documentation/kit/symbol/)\n"))
        #expect(gone.renderer.warnings == ["there is no heading 'Gone' on /documentation/kit/symbol"])
        // Also a reference that DocC resolved, from an archive that is out of date, or with a template that leaves out a heading.
        let stale = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(link("o"))]}]"#, references: topic("o", "/documentation/kit/symbol#Gone"), book: anchored)
        #expect(stale.markdown.hasSuffix("[Title \\<o>](https://example.org/kit/documentation/kit/symbol/)\n"))
        #expect(stale.renderer.warnings == ["there is no heading 'Gone' on /documentation/kit/symbol"])
        #expect(try markdown(link("w"), references: web("/documentation/kit/symbol?view=source#a%20b"), book: site())
            == "[x](https://example.org/kit/documentation/kit/symbol/?view=source#a-b)\n")
        #expect(try markdown(link("w"), references: web("/downloads/a.zip?b#c"), book: site()) == "[x](https://example.org/kit/downloads/a.zip?b#c)\n")
        #expect(try markdown(link("w"), references: web("../other/")) == "[x](#kit-other)\n")
        #expect(try markdown(link("w"), references: web("/downloads/a.zip")) == "x\n")
        // The website leaves out a file that the archive does not have.
        let lost = try chapter(#""primaryContentSections": [{"kind": "content", "content": [\#(link("w"))]}]"#, references: web("/downloads/missing.zip"), book: site())
        #expect(lost.markdown.hasSuffix("\nx\n"))
        #expect(lost.renderer.warnings == ["the file downloads/missing.zip is missing"])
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

    /// Pandoc's Markdown reader would drop the spaces at the ends, so the book's filter puts in the code from the span. Without
    /// the filter, the code is still there.
    @Test func codeWithSpacesAtTheEnds() {
        #expect(MarkdownRenderer.code(" a`b") == #"[``a`b``]{code="%20a%60b"}"#)
        #expect(MarkdownRenderer.code("<\"\\> ") == #"[`<"\>`]{code="%3C%22%5C%3E%20"}"#)
        #expect(MarkdownRenderer.code("  ") == #"[]{code="%20%20"}"#)
        #expect(MarkdownRenderer.code("a b") == "`a b`")
        // Other spaces, and lines, which code in a paragraph cannot have.
        #expect(MarkdownRenderer.code("a\r") == #"[`a`]{code="a%20"}"#)
        #expect(MarkdownRenderer.code("\u{2029}b\r\nc") == #"[`b c`]{code="%20b%20c"}"#)
        #expect(MarkdownRenderer.code("\u{A0}d") == #"[`d`]{code="%C2%A0d"}"#)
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

        // As on the website, the second heading with the same anchor gets `-2`, and an anchor has no spaces.
        let example = #"{"type": "heading", "level": 2, "text": "Example", "anchor": "Example"}"#
        let spaced = #"{"type": "heading", "level": 2, "text": "A b"}"#
        let twice = try DoxieDocsSiteTests.book()
        #expect(try markdown([link("p"), example, example, spaced, link("q"), link("r")].joined(separator: ","), references: [
            topic("p", "/documentation/kit/page#Example-2"), topic("q", "/documentation/kit/page#Example"), topic("r", "/documentation/kit/page#A%20b"),
        ].joined(separator: ","), book: twice) == """
            [Title \\<p>](#kit-page--example-2)

            ## Example {#kit-page--example}

            ## Example {#kit-page--example-2}

            ## A b {#kit-page--a-b}

            [Title \\<q>](#kit-page--example)

            [Title \\<r>](#kit-page--a-b)

            """)
        #expect(twice.brokenLinks() == [])
    }

    /// The website numbers headings with the same anchor in this order.
    @Test func topicGroupWithTheAnchorOfItsSection() throws {
        let (text, _) = try chapter(#""topicSections": [{"title": "Topics", "anchor": "topics", "identifiers": ["o"]}]"#, references: topic("o", "/documentation/kit/other"))
        #expect(text.contains("## Topics {#kit-page--topics}\n\n### Topics {#kit-page--topics-2}\n"))
    }

    /// The website numbers headings with the same anchor, also those of groups that the book leaves out.
    @Test func topicGroupsWithTheSameAnchor() throws {
        // The book leaves out the symbol.
        let references = topic("s", "/documentation/kit/symbol") + "," + topic("o", "/documentation/kit/other")
        let sections = #""topicSections": [{"title": "Things", "identifiers": ["s"]}, {"title": "Things", "identifiers": ["o"]}]"#
        let (text, _) = try chapter(sections, references: references)
        #expect(text.contains("## Topics {#kit-page--topics}\n\n### Things {#kit-page--things-2}\n"))
        #expect(!text.contains("{#kit-page--things}"))
    }

    /// The website numbers the headings that the book leaves out, such as those in the discussion of a group of topics, also
    /// those in other blocks.
    @Test func headingsThatOnlyTheWebsiteHas() throws {
        let references = topic("s", "/documentation/kit/symbol") + "," + topic("o", "/documentation/kit/other")
        let heading = #"{"type": "heading", "level": 3, "text": "Notes", "anchor": "Notes"}"#
        let nested = #"{"type": "aside", "style": "note", "content": [\#(heading)]}"#
        let tabs = #"{"type": "tabNavigator", "tabs": [{"title": "T", "content": [\#(heading)]}]}"#
        // As the heading of a section that only links to pages that the book leaves out.
        let sections = #"""
        "primaryContentSections": [{"kind": "mentions", "mentions": ["s"]}],
        "topicSections": [
            {"title": "A", "discussion": {"content": [\#(heading), \#(nested), \#(tabs)]}, "identifiers": ["s"]},
            {"title": "B", "discussion": {"content": [\#(heading), \#(tabs), {"type": "heading", "level": 3, "text": "X", "anchor": "tabs-2-1"}, {"type": "heading", "level": 3, "text": "Y", "anchor": "mentions"}]}, "identifiers": ["o"]}
        ]
        """#
        let (text, _) = try chapter(sections, references: references)
        // The tabs of the second group are the second on the page, whose first tab has the ID `tabs-2-1`.
        #expect(text.contains("### B {#kit-page--b}\n\n### Notes {#kit-page--notes-4}\n\n**T**\n\n### Notes {#kit-page--notes-5}\n\n### X {#kit-page--tabs-2-1-2}\n\n### Y {#kit-page--mentions-2}\n"))
        #expect(!text.contains("Mentioned In"))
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
