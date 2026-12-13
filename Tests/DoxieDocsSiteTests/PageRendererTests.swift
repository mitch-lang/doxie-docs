@testable import DoxieDocsSite
import Foundation
import Testing

/// Renders a page at `/documentation/kit/page`. The other pages of the site are `/documentation/kit` and `/documentation/kit/other`.
private func page(_ fields: String, kind: String = "article", metadata: String = "", references: String = "") throws -> (html: String, renderer: PageRenderer) {
    let json = """
    {"kind": "\(kind)", "hierarchy": {"paths": []}, "references": {\(references)}, "metadata": {\(metadata)}, \(fields)}
    """
    let node = try JSONDecoder().decode(RenderNode.self, from: Data(json.utf8))
    let renderer = PageRenderer(path: "/documentation/kit/page", node: node, locations: Locations()) {
        ["/documentation/kit", "/documentation/kit/page", "/documentation/kit/other"].contains($0)
    } findLink: { $0 == "https://example.com/elsewhere" ? .link(url: $0, title: "Found", content: nil) : nil }
    let (intro, content) = renderer.render()
    return (intro.source + content.source, renderer)
}

/// Renders blocks, without the header of the page.
private func html(_ blocks: String, references: String = "") throws -> String {
    let (html, renderer) = try page(#""primaryContentSections": [{"kind": "content", "content": [\#(blocks)]}]"#, references: references)
    #expect(renderer.warnings == [])
    return String(html.dropFirst("<h1></h1>\n".count))
}

private func paragraph(_ text: String) -> String { #"{"type": "paragraph", "inlineContent": [{"type": "text", "text": "\#(text)"}]}"# }

@Test func textIsEscaped() throws {
    #expect(try html(paragraph(#"a < b & \"c\" 'd' <script>"#)) == "<p>a &lt; b &amp; &quot;c&quot; &#39;d&#39; &lt;script&gt;</p>\n")
}

@Test func inlineContent() throws {
    let content = """
    {"type": "text", "text": "a"}, {"type": "text", "text": "\\n"}, {"type": "codeVoice", "code": "b<T>"},
    {"type": "emphasis", "inlineContent": [{"type": "text", "text": "c"}, {"type": "strong", "inlineContent": [{"type": "text", "text": "d"}]}]},
    {"type": "strikethrough", "inlineContent": [{"type": "text", "text": "e"}]}, {"type": "subscript", "inlineContent": [{"type": "text", "text": "f"}]},
    {"type": "superscript", "inlineContent": [{"type": "text", "text": "g"}]}, {"type": "newTerm", "inlineContent": [{"type": "text", "text": "h"}]}
    """
    #expect(try html(#"{"type": "paragraph", "inlineContent": [\#(content)]}"#) == """
    <p>a<br>
    <code>b&lt;T&gt;</code><em>c<strong>d</strong></em><s>e</s><sub>f</sub><sup>g</sup><dfn>h</dfn></p>

    """)
}

@Test func headings() throws {
    let headings = #"""
    {"type": "heading", "level": 2, "text": "Über <us>", "anchor": "%C3%9Cber-us"},
    {"type": "heading", "level": 3, "text": "Same", "anchor": "Same"}, {"type": "heading", "level": 3, "text": "Same", "anchor": "Same"}
    """#
    #expect(try html(headings) == """
    <h2 id="Über-us">Über &lt;us&gt;</h2>
    <h3 id="Same">Same</h3>
    <h3 id="Same-2">Same</h3>

    """)
}

@Test func code() throws {
    #expect(try html(#"{"type": "codeListing", "syntax": "c, nocopy", "code": ["if a < b {", "", "}"]}"#) == """
    <pre><code class="language-c">if a &lt; b {

    }
    </code></pre>

    """)
    #expect(try html(#"{"type": "codeListing", "syntax": null, "code": ["a"]}"#) == "<pre><code>a\n</code></pre>\n")
}

@Test func swiftCode() throws {
    func swift(_ code: String) -> String { HTML(swift: code).source.replacing(/<span class="(\w+)">(.*?)<\/span>/) { "[\($0.1) \($0.2)]" } }
    #expect(swift("@MainActor public func f<T>(_ a: Int = 0x1F) async -> [String: T] {}") ==
        "[attribute @MainActor] [keyword public] [keyword func] f&lt;T&gt;(_ a: [typeIdentifier Int] = [number 0x1F]) [keyword async] -&gt; [[typeIdentifier String]: [typeIdentifier T]] {}")
    #expect(swift("let s = \"é \\(a) <b>\" // c & d\n") == "[keyword let] s = [string &quot;é ]\\(a)[string  &lt;b&gt;&quot;] [comment // c &amp; d]\n")
    // Nothing gets lost, whatever it is.
    for code in ["", "\n", "}} else ((", ".task { await", "a\r\nb\tc", "🏳️‍🌈 <#x#> \\ \0", "/* open", "\"\"\"\nopen"] {
        #expect(HTML(swift: code).source.replacing(/<[^>]*>/, with: "") == ("\(code)" as HTML).source)
    }
}

@Test func diagrams() throws {
    let listing = #""primaryContentSections": [{"kind": "content", "content": [{"type": "codeListing", "syntax": "Mermaid, nocopy", "code": ["A --> B"]}]}]"#
    let (html, renderer) = try page(listing)
    #expect(html == "<h1></h1>\n<pre class=\"mermaid\" data-pagefind-ignore>A --&gt; B\n</pre>\n")
    #expect(renderer.hasDiagrams)
    #expect(try !page(#""sections": []"#).renderer.hasDiagrams)
}

/// A heading in a tab is not visible until somebody chooses the tab.
@Test func headingsOnThisPage() throws {
    func heading(_ level: Int, _ text: String) -> String { #"{"type": "heading", "level": \#(level), "text": "\#(text)", "anchor": "\#(text)"}"# }
    func toc(_ blocks: String...) throws -> String {
        try page(#""primaryContentSections": [{"kind": "content", "content": [\#(blocks.joined(separator: ","))]}], "seeAlsoSections": []"#).renderer.toc().source
    }
    let tabs = #"{"type": "tabNavigator", "tabs": [{"title": "T", "content": [\#(heading(2, "Tab"))]}]}"#
    #expect(try toc(heading(2, "A & B"), tabs, heading(3, "C"), heading(4, "D")) == """
    <ul>
    <li class="level-2"><a href="#A-&amp;-B">A &amp; B</a></li>
    <li class="level-3"><a href="#C">C</a></li>
    </ul>

    """)
    #expect(try toc(heading(2, "A"), tabs) == "")
}

@Test func trails() throws {
    let json = #"{"kind": "article", "hierarchy": {"paths": [["a", "b"], ["a"]]}, "metadata": {}, "references": {\#([topic("a", "/documentation/kit"), topic("b", "/documentation/kit/other")].joined(separator: ","))}}"#
    let renderer = PageRenderer(path: "/documentation/kit/page", node: try JSONDecoder().decode(RenderNode.self, from: Data(json.utf8)), locations: Locations()) { _ in true } findLink: { _ in nil }
    #expect(renderer.trail() == "Title <a> / Title <b>")
}

@Test func asides() throws {
    #expect(try html(#"{"type": "aside", "style": "note", "name": "My <own>", "content": [\#(paragraph("a"))]}"#) == """
    <aside class="note"><p class="label">My &lt;own&gt;</p>
    <p>a</p>
    </aside>

    """)
}

@Test func lists() throws {
    let nested = #"{"type": "orderedList", "start": 3, "items": [{"content": [\#(paragraph("b"))]}]}"#
    let code = #"{"type": "codeListing", "syntax": null, "code": ["c"]}"#
    #expect(try html("""
    {"type": "unorderedList", "items": [{"content": [\(paragraph("a")), \(nested)]}, {"content": [\(paragraph("d")), \(code)]}, {"checked": true, "content": [\(paragraph("e"))]}]}
    """) == """
    <ul>
    <li>a
    <ol start="3">
    <li>b</li>
    </ol>
    </li>
    <li><p>d</p>
    <pre><code>c
    </code></pre>
    </li>
    <li><input type="checkbox" disabled checked> e</li>
    </ul>

    """)
    #expect(try html(#"{"type": "termList", "items": [{"term": {"inlineContent": [{"type": "text", "text": "a"}]}, "definition": {"content": [\#(paragraph("b"))]}}]}"#) == """
    <dl>
    <dt>a</dt>
    <dd>b</dd>
    </dl>

    """)
}

@Test func tables() throws {
    func cell(_ text: String) -> String { "[\(paragraph(text))]" }
    #expect(try html("""
    {"type": "table", "header": "row", "alignments": ["unset", "right"], "extendedData": {"1_0": {"colspan": 2, "rowspan": 1}, "1_1": {"colspan": 0, "rowspan": 1}},
     "rows": [[\(cell("a")), \(cell("b"))], [\(cell("c")), \(cell(""))], [\(cell("d")), \(cell("e"))]]}
    """) == """
    <div class="table"><table>
    <tr><th scope="col">a</th><th scope="col" style="text-align: right">b</th></tr>
    <tr><td colspan="2">c</td></tr>
    <tr><td>d</td><td style="text-align: right">e</td></tr>
    </table></div>

    """)
    #expect(try html(#"{"type": "table", "header": "both", "rows": [[\#(cell("a")), \#(cell("b"))], [\#(cell("c")), \#(cell("d"))]]}"#) == """
    <div class="table"><table>
    <tr><th scope="col">a</th><th scope="col">b</th></tr>
    <tr><th scope="row">c</th><td>d</td></tr>
    </table></div>

    """)
}

@Test func columnsAndTabs() throws {
    #expect(try html(#"{"type": "row", "numberOfColumns": 3, "columns": [{"size": 2, "content": [\#(paragraph("a"))]}, {"size": 1, "content": []}]}"#) == """
    <div class="row" style="--columns: 3">
    <div style="--span: 2">
    <p>a</p>
    </div>
    <div style="--span: 1">
    </div>
    </div>

    """)
    let tabs = #"{"type": "tabNavigator", "tabs": [{"title": "A & B", "content": [\#(paragraph("a"))]}, {"title": "C", "content": []}]}"#
    // A heading after the tabs cannot have the ID of one, which the book knows too.
    let afterTabs = #"{"type": "heading", "level": 2, "text": "tabs-1-1", "anchor": "tabs-1-1"}"#
    #expect(try html(tabs + "," + afterTabs).hasSuffix("<h2 id=\"tabs-1-1-2\">tabs-1-1</h2>\n"))
    let nested = #"{"type": "tabNavigator", "tabs": [{"title": "One", "content": [\#(tabs)]}, {"title": "Two", "content": []}]}"#
    let afterNested = #"{"type": "heading", "level": 2, "text": "tabs-1-2", "anchor": "tabs-1-2"}"#
    #expect(try html(nested + "," + afterNested).hasSuffix("<h2 id=\"tabs-1-2-2\">tabs-1-2</h2>\n"))
    let result = try html(tabs + "," + tabs)
    #expect(result.hasPrefix("""
    <div class="tabs">
    <input type="radio" name="tabs-1" id="tabs-1-1" checked><label for="tabs-1-1">A &amp; B</label>
    <div class="panel">
    <p>a</p>
    </div>
    <input type="radio" name="tabs-1" id="tabs-1-2"><label for="tabs-1-2">C</label>

    """))
    // Otherwise, the buttons of both would exclude each other.
    #expect(result.contains(#"name="tabs-2" id="tabs-2-1" checked"#))
}

@Test func smallPrintAndBreaks() throws {
    #expect(try html(#"{"type": "small", "inlineContent": [{"type": "text", "text": "a"}]}, {"type": "thematicBreak"}"#)
        == "<p class=\"small\"><small>a</small></p>\n<hr>\n")
}

private func media(_ type: String, _ variants: (url: String, traits: String)..., extra: String = "") -> String {
    let variants = variants.map { #"{"url": "\#($0.url)", "traits": [\#($0.traits.split(separator: " ").map { "\"\($0)\"" }.joined(separator: ","))]}"# }
    return #""m": {"type": "\#(type)", "identifier": "m", \#(extra)"variants": [\#(variants.joined(separator: ","))]}"#
}

@Test func images() throws {
    let image = #"{"type": "image", "identifier": "m"}"#
    let alone = #"{"type": "paragraph", "inlineContent": [\#(image)]}"#
    #expect(try html(alone, references: media("image", ("/images/Kit/a b.png", "1x light"), extra: #""alt": "\"A\"", "#))
        == "<figure><img src=\"../../../images/Kit/a%20b.png\" alt=\"&quot;A&quot;\" loading=\"lazy\"></figure>\n")
    #expect(try html(alone, references: media("image", ("https://example.com/a.png", "1x light"))).contains("src=\"https://example.com/a.png\" alt=\"\""))
    // Without the source set, an image for a Retina display would be twice as large as intended.
    #expect(try html(alone, references: media("image", ("/images/a.png", "1x light"), ("/images/a@2x.png", "2x light")))
        .contains("<picture><source srcset=\"../../../images/a.png 1x, ../../../images/a@2x.png 2x\"><img src=\"../../../images/a.png\""))
    #expect(try html(alone, references: media("image", ("/images/a@2x.png", "2x light"))).contains("srcset=\"../../../images/a@2x.png 2x\""))
    let both = try html(alone, references: media("image", ("/images/l.png", "1x light"), ("/images/d.png", "1x dark")))
    #expect(both.contains("l.png\" alt=\"\" loading=\"lazy\" class=\"light-only\">") && both.contains("d.png\" alt=\"\" loading=\"lazy\" class=\"dark-only\">"))

    #expect(try html(#"{"type": "paragraph", "inlineContent": [{"type": "text", "text": "a"}, \#(image)]}"#, references: media("image", ("/images/a.png", "1x")))
        .hasPrefix("<p>a<img "))
    let caption = #"{"type": "image", "identifier": "m", "metadata": {"abstract": [{"type": "text", "text": "a"}]}}"#
    #expect(try html(#"{"type": "paragraph", "inlineContent": [\#(caption)]}"#, references: media("image", ("/images/a.png", "1x")))
        .hasSuffix("<figcaption>a</figcaption></figure>\n"))
}

@Test func videos() throws {
    #expect(try html(#"{"type": "video", "identifier": "m", "metadata": {"abstract": [{"type": "text", "text": "a"}]}}"#,
                     references: media("video", ("/videos/d.mp4", "1x dark"), ("/videos/l.mp4", "1x light"), extra: #""alt": "b", "#)) == """
    <figure><video src="../../../videos/l.mp4" controls preload="metadata" aria-label="b"></video><figcaption>a</figcaption></figure>

    """)
    let video = #"{"type": "video", "identifier": "v"}"#
    let movie = #""v": {"type": "video", "identifier": "v", "poster": "m", "variants": [{"url": "/videos/l.mp4", "traits": ["1x"]}]}"#
    #expect(try html(video, references: movie + ", " + media("image", ("/images/p.png", "1x dark"), ("/images/l.png", "1x light")))
        == "<figure><video src=\"../../../videos/l.mp4\" controls preload=\"metadata\" poster=\"../../../images/l.png\"></video></figure>\n")
    // A poster that is not there is a missing image.
    for (poster, warning) in [
        ("", "the image 'm' is missing"), (", " + topic("m", "/documentation/kit/other"), "the image 'm' is missing"),
        (", " + media("image"), "the image 'm' has no file"),
    ] {
        let (html, renderer) = try page(#""primaryContentSections": [{"kind": "content", "content": [\#(video)]}]"#, references: movie + poster)
        #expect(html.hasSuffix("<figure><video src=\"../../../videos/l.mp4\" controls preload=\"metadata\"></video></figure>\n"), "\(warning)")
        #expect(renderer.warnings == [warning])
    }
}

private func topic(_ identifier: String, _ url: String, _ fields: String = "") -> String {
    #""\#(identifier)": {"type": "topic", "identifier": "\#(identifier)", "kind": "article", "title": "Title <\#(identifier)>", "url": "\#(url)"\#(fields)}"#
}

/// A broken archive can have a link whose title has the link itself.
@Test func linkInItsOwnTitle() throws {
    let references = #""e": {"type": "link", "identifier": "e", "title": "E", "titleInlineContent": [{"type": "text", "text": "See "}, {"type": "reference", "identifier": "e", "isActive": true}], "url": "https://example.com/"}"#
    let abstract = #""abstract": [{"type": "reference", "identifier": "e", "isActive": true}]"#
    let (html, renderer) = try page(abstract + #", "primaryContentSections": [{"kind": "content", "content": [\#(link("e"))]}]"#, references: references)
    #expect(html.contains(#"<p><a href="https://example.com/">See E</a></p>"#))
    #expect(renderer.summary() == "See E")
    #expect(renderer.warnings == ["the title of the link 'e' contains the link itself"])
}

private func link(_ identifier: String, _ fields: String = "") -> String {
    #"{"type": "paragraph", "inlineContent": [{"type": "reference", "identifier": "\#(identifier)", "isActive": true\#(fields)}]}"#
}

@Test func links() throws {
    #expect(try html(link("o"), references: topic("o", "/documentation/kit/other")) == "<p><a href=\"../other/\">Title &lt;o&gt;</a></p>\n")
    #expect(try html(link("o"), references: topic("o", "/documentation/kit/other", #", "fragments": []"#))
        == "<p><a href=\"../other/\"><code>Title &lt;o&gt;</code></a></p>\n")
    #expect(try html(link("o", #", "overridingTitle": "x", "overridingTitleInlineContent": [{"type": "codeVoice", "code": "x"}]"#),
                     references: topic("o", "/documentation/kit/other#%C3%9C")) == "<p><a href=\"../other/#%C3%9C\"><code>x</code></a></p>\n")
    #expect(try html(link("e"), references: #""e": {"type": "link", "identifier": "e", "title": "E", "titleInlineContent": [{"type": "text", "text": "E & F"}], "url": "https://example.com/?a=1&b=2"}"#)
        == "<p><a href=\"https://example.com/?a=1&amp;b=2\">E &amp; F</a></p>\n")
    #expect(try html(link("u"), references: #""u": {"type": "unresolvable", "identifier": "u", "title": "Swift.Int"}"#) == "<p><code>Swift.Int</code></p>\n")
    #expect(try html(link("https://example.com/elsewhere")) == "<p><a href=\"https://example.com/elsewhere\">Found</a></p>\n")
    let inactive = #"{"type": "paragraph", "inlineContent": [{"type": "reference", "identifier": "o", "isActive": false}]}"#
    #expect(try html(inactive, references: topic("o", "/documentation/kit/other")) == "<p>Title &lt;o&gt;</p>\n")
}

/// A browser ignores the case, and spaces and line breaks around and inside the scheme.
@Test(arguments: ["javascript:alert(1)", "JavaScript:alert(1)", " java\\nscript:alert(1)", "\\u0001javascript:alert(1)", "data:text/html,x", "vbscript:x"])
func linksThatRunCode(url: String) throws {
    for type in ["link", "externalLocation", "download"] {
        let (html, renderer) = try page(#""primaryContentSections": [{"kind": "content", "content": [\#(link("x", #", "overridingTitle": "text""#))]}]"#,
                                        references: #""x": {"type": "\#(type)", "identifier": "x", "title": "x", "url": "\#(url)"}"#)
        #expect(html.hasSuffix("<p>text</p>\n"))
        #expect(renderer.warnings.count == 1 && renderer.warnings.first?.hasSuffix("is left out, because it can run code") == true)
    }
}

/// DocC makes a link inactive where it leads nowhere, such as to the page itself.
@Test func inactiveDownloads() throws {
    let inactive = #"{"type": "paragraph", "inlineContent": [{"type": "reference", "identifier": "d", "isActive": false}]}"#
    #expect(try html(inactive, references: #""d": {"type": "download", "identifier": "d", "url": "/downloads/a.zip"}"#) == "<p>/downloads/a.zip</p>\n")
}

/// Without a colon, it is a path, which can have the name of such a scheme.
@Test func pathsWithTheNamesOfSchemes() {
    #expect(["data", "javascript", "vbscript/x", "data#a", "data?b=c"].filter(runsCode) == [])
    #expect(["Data:x", " data:x", "data :x"].allSatisfy(runsCode))
}

@Test(arguments: ["https://example.com/javascript:x", "mailto:a@example.com", "shortcuts://run", "file.html"])
func otherLinks(url: String) throws {
    #expect(try html(link("x"), references: #""x": {"type": "link", "identifier": "x", "title": "x", "url": "\#(url)"}"#) == "<p><a href=\"\(url)\">x</a></p>\n")
}

/// A path from the root of the site becomes relative, like all links. In the summary of another page, a relative one would
/// lead to the wrong place.
@Test func linksWithoutAScheme() throws {
    func web(_ url: String) -> String { #""\#(url)": {"type": "link", "identifier": "\#(url)", "title": "x", "url": "\#(url)"}"# }
    for (url, expected) in [
        ("#A", "#A"), ("../other/?a#b", "../other/?a#b"), ("/documentation/kit/other", "../other/"), ("/documentation/kit/other/#A%20b", "../other/#A%20b"),
        ("/images/a.png?b", "../../../images/a.png?b"), ("/", "../../../"), ("//example.org/a", "//example.org/a"),
    ] {
        #expect(try html(link(url), references: web(url)) == "<p><a href=\"\(expected)\">x</a></p>\n")
    }
    let abstract = ##"[{"type": "reference", "identifier": "#A", "isActive": true}, {"type": "reference", "identifier": "/documentation/kit", "isActive": true}]"##
    let (html, _) = try page(#""seeAlsoSections": [{"title": "G", "identifiers": ["o"]}]"#, references: [
        topic("o", "/documentation/kit/other", #", "abstract": \#(abstract)"#), web("#A"), web("/documentation/kit"),
    ].joined(separator: ","))
    #expect(html.contains("<p>x<a href=\"../\">x</a></p>"))
}

@Test func declarationsOfSeveralPlatforms() throws {
    func declarations(_ platforms: [String]) throws -> String {
        let list = platforms.map { #"{"platforms": [\#($0)], "languages": ["swift"], "tokens": [{"kind": "text", "text": "f"}]}"# }
        return try page(#""primaryContentSections": [{"kind": "declarations", "declarations": [\#(list.joined(separator: ","))]}]"#).html
    }
    let code = "<pre class=\"declaration\"><code>f</code></pre>\n"
    #expect(try declarations([#""iOS", "iPadOS""#, #""macOS""#]) == "<h1></h1>\n<p class=\"condition\">iOS, iPadOS</p>\n\(code)<p class=\"condition\">macOS</p>\n\(code)")
    #expect(try declarations([#""macOS""#]) == "<h1></h1>\n" + code)
    #expect(try declarations(["null", ""]) == "<h1></h1>\n" + code + code)
}

/// DocC does not repeat these in the declaration.
@Test func conditionsAndRequirements() throws {
    let conformance = #""conformance": {"availabilityPrefix": [{"type": "text", "text": "Available when"}], "conformancePrefix": [{"type": "text", "text": "Conforms when"}], "constraints": [{"type": "codeVoice", "code": "T"}, {"type": "text", "text": " conforms to "}, {"type": "codeVoice", "code": "P"}, {"type": "text", "text": "."}]}"#
    let (html, _) = try page(#"""
    "primaryContentSections": [{"kind": "declarations", "declarations": [{"tokens": [{"kind": "text", "text": "f"}]}]}],
    "topicSections": [{"title": "A", "identifiers": ["o", "d"]}],
    "relationshipsSections": [{"title": "B", "identifiers": ["o"]}]
    """#, kind: "symbol", metadata: #""title": "f", "symbolKind": "method", "required": true, \#(conformance)"#, references: [
        topic("o", "/documentation/kit/other", #", "required": true, \#(conformance)"#),
        topic("d", "/documentation/kit/other", #", "required": true, "defaultImplementations": 1"#),
    ].joined(separator: ","))
    let (available, conforms) = ("<p class=\"condition\">Available when <code>T</code> conforms to <code>P</code>.</p>", "<p class=\"condition\">Conforms when <code>T</code> conforms to <code>P</code>.</p>")
    #expect(html.contains("<h1><code>f</code></h1>\n<p><span class=\"badge\">Required</span></p>\n\(available)\n<pre"))
    #expect(html.contains("<li><a href=\"../other/\">Title &lt;o&gt;</a> <span class=\"badge\">Required</span>\n\(available)</li>"))
    #expect(html.contains("<li><a href=\"../other/\">Title &lt;d&gt;</a> <span class=\"badge\">Required</span> <span class=\"badge\">Default implementation</span></li>"))
    #expect(html.contains("<h3 id=\"B\">B</h3>\n<ul class=\"links list\">\n<li><a href=\"../other/\">Title &lt;o&gt;</a> <span class=\"badge\">Required</span>\n\(conforms)</li>"))
}

/// DocC can produce elements that did not exist when this was written. The rest of the page has to survive.
@Test func problemsAreWarnings() throws {
    let content = """
    {"type": "hologram", "inlineContent": 1}, {"type": "paragraph", "inlineContent": [{"type": "scent"}, {"type": "text", "text": "a"}]},
    \(link("gone")), \(link("missing")), {"type": "paragraph", "inlineContent": [{"type": "image", "identifier": "i"}]}, {"type": "video", "identifier": "v"}
    """
    let (html, renderer) = try page(#""primaryContentSections": [{"kind": "smell"}, {"kind": "content", "content": [\#(content)]}]"#,
                                    references: topic("gone", "/documentation/kit/gone"))
    #expect(html.contains("<p>a</p>") && html.contains("<p>Title &lt;gone&gt;</p>"))
    #expect(renderer.warnings == [
        "the section 'smell' is not supported", "the element 'hologram' is not supported", "the element 'scent' is not supported",
        "there is no page for the link to '/documentation/kit/gone'", "the target of the link 'missing' is missing",
        "the image 'i' is missing", "the video 'v' is missing",
    ])
}

@Test func symbolPage() throws {
    let (html, _) = try page(#"""
    "abstract": [{"type": "text", "text": "Does it."}],
    "deprecationSummary": [{"type": "paragraph", "inlineContent": [{"type": "text", "text": "Use g."}]}],
    "primaryContentSections": [
        {"kind": "declarations", "declarations": [{"tokens": [{"kind": "keyword", "text": "func"}, {"kind": "text", "text": " f(_: "},
            {"kind": "typeIdentifier", "text": "O", "identifier": "o"}, {"kind": "text", "text": "<"}, {"kind": "typeIdentifier", "text": "Int"}, {"kind": "text", "text": ">)"}]}]},
        {"kind": "parameters", "parameters": [{"name": "x", "content": [{"type": "paragraph", "inlineContent": [{"type": "text", "text": "An x."}]}]}]},
        {"kind": "mentions", "mentions": ["o"]}],
    "topicSections": [{"title": "Group", "anchor": "Group", "abstract": [{"type": "text", "text": "About."}], "identifiers": ["s"]}],
    "relationshipsSections": [{"kind": "relationships", "type": "conformsTo", "title": "Conforms To", "identifiers": ["u"]}],
    "seeAlsoSections": [{"title": "Group", "anchor": "Group", "identifiers": ["o"]}]
    """#, kind: "symbol", metadata: #"""
    "title": "f(_:)", "roleHeading": "Method", "symbolKind": "method", "platforms": [
        {"name": "iOS", "introducedAt": "16.0"}, {"name": "macOS", "introducedAt": "12.0", "deprecatedAt": "14.0"},
        {"name": "tvOS", "introducedAt": "26.0", "beta": true}, {"name": "watchOS", "unavailable": true}]
    """#, references: [
        topic("o", "/documentation/kit/other", #", "abstract": [{"type": "text", "text": "An o."}]"#),
        topic("s", "/documentation/kit/other", #", "deprecated": true, "beta": true, "fragments": [{"kind": "keyword", "text": "var"}, {"kind": "text", "text": " s"}]"#),
        #""u": {"type": "unresolvable", "identifier": "u", "title": "Swift.Error"}"#,
    ].joined(separator: ","))
    #expect(html == """
    <p class="eyebrow" data-pagefind-ignore>Method</p>
    <h1><code>f(_:)</code></h1>
    <p class="abstract">Does it.</p>
    <ul class="platforms" aria-label="Availability" data-pagefind-ignore><li>iOS 16.0+</li><li>macOS 12.0–14.0 Deprecated</li><li>tvOS 26.0+ Beta</li></ul>
    <aside class="deprecated"><p class="label">Deprecated</p>
    <p>Use g.</p>
    </aside>
    <pre class="declaration"><code><span class="keyword">func</span> f(_: <a href="../other/">O</a>&lt;<span class="typeIdentifier">Int</span>&gt;)</code></pre>
    <h2 id="parameters">Parameters</h2>
    <dl class="parameters">
    <dt><code>x</code></dt>
    <dd>An x.</dd>
    </dl>
    <h2 id="mentions">Mentioned In</h2>
    <ul><li><a href="../other/">Title &lt;o&gt;</a></li></ul>
    <section class="topics" data-pagefind-ignore>
    <h2 id="topics">Topics</h2>
    <h3 id="Group">Group</h3>
    <p>About.</p>
    <ul class="links list">
    <li><a href="../other/"><code><span class="keyword">var</span> s</code></a> <span class="badge">Deprecated</span> <span class="badge">Beta</span></li>
    </ul>
    </section>
    <section class="relationships" data-pagefind-ignore>
    <h2 id="relationships">Relationships</h2>
    <h3 id="Conforms-To">Conforms To</h3>
    <ul class="links list">
    <li><code>Swift.Error</code></li>
    </ul>
    </section>
    <section class="see-also" data-pagefind-ignore>
    <h2 id="see-also">See Also</h2>
    <h3 id="Group-2">Group</h3>
    <ul class="links list">
    <li><a href="../other/">Title &lt;o&gt;</a>
    <p>An o.</p></li>
    </ul>
    </section>

    """)
}

@Test func topicStyles() throws {
    let references = topic("o", "/documentation/kit/other", #", "abstract": [{"type": "text", "text": "An o."}], "images": [{"type": "card", "identifier": "m"}]"#)
        + "," + media("image", ("/images/a.png", "1x"))
    func topics(_ style: String) throws -> String {
        try page(#""topicSectionsStyle": "\#(style)", "topicSections": [{"title": "G", "identifiers": ["o"]}]"#, references: references).html
    }
    #expect(try topics("list").contains("<li><a href=\"../other/\">Title &lt;o&gt;</a>\n<p>An o.</p></li>"))
    #expect(try topics("detailedGrid").contains("<ul class=\"links detailedGrid\">\n<li><img src=\"../../../images/a.png\" alt=\"\" loading=\"lazy\"><a href=\"../other/\">Title &lt;o&gt;</a>\n<p>An o.</p></li>"))
    #expect(try topics("compactGrid").contains("loading=\"lazy\"><a href=\"../other/\">Title &lt;o&gt;</a></li>"))
    #expect(try topics("hidden") == "<h1></h1>\n")
}
