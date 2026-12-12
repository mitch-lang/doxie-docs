@testable import DoxieDocsSite
import Foundation
import Testing

private func templates(_ files: [String: String]) throws -> Templates { try Templates(customDirectory: directory(files)) }

private func page(_ layout: String, _ change: (inout Page) -> Void = { _ in }) -> Page {
    var page = Page()
    page.layout = layout
    page.site_name = "Docs"
    page.root = "./"
    change(&page)
    return page
}

@Test func builtInTemplates() throws {
    let templates = try Templates(customDirectory: nil)
    for layout in ["article", "symbol", "landing", "not-found"] {
        let html = templates.render(page(layout) { ($0.intro, $0.content) = ("<h1>A</h1>", "<pre>a\n  b</pre>") })
        #expect(html.hasPrefix("<!DOCTYPE html>\n"))
        #expect(html.hasSuffix("</html>\n"))
        // The spaces in code matter.
        #expect(html.contains("<h1>A</h1>") && html.contains("\n<pre>a\n  b</pre>\n") || layout == "not-found")
        // Nothing is left of what has no value.
        #expect(!html.contains("{{") && !html.contains("\"\"") || html.contains("data-trail=\"\""))
        #expect(!html.contains("class=\"toc\"") && !html.contains("<dialog") && !html.contains("og:image") && !html.contains("<style>"))
    }
    #expect(templates.render(page("article") { $0.accent = "teal" }).contains("<style>:root { --accent-color: teal; }</style>"))
    #expect(templates.render(page("article") { $0.search = true }).contains("<dialog id=\"dxd-search\""))
    #expect(templates.render(page("article") { $0.toc = "<ul></ul>" }).contains("<p id=\"dxd-toc\">On this page</p>\n<ul></ul>"))
}

@Test func valuesAreEscaped() throws {
    let templates = try templates(["a.mustache": "{{title}} {{{title}}} {{{content}}}{{^toc}} no toc{{/toc}}{{#custom.x}} {{.}}{{/custom.x}}{{custom.y}}", "sub/b.mustache": "b{{> a}}"])
    let page = page("sub/b") { ($0.title, $0.content, $0.custom) = ("<i> & \"j\"", "<b>", ["x": "<k>"]) }
    #expect(templates.render(page) == "b&lt;i&gt; &amp; &quot;j&quot; <i> & \"j\" <b> no toc &lt;k&gt;")
}

/// Mustache itself would silently show nothing in most of these cases.
@Test(arguments: [
    ("a\n{{> footr}}", 2, "there is no template 'footr'; the templates are a, article, base, footer, head, header, landing, not-found, symbol"),
    ("{{<bas}}{{/bas}}", 1, "there is no template 'bas'"),
    ("{{! {{title}} }}\n\n{{#titel}}x{{/titel}}", 3, "there is no value 'titel'; the values are accent, breadcrumbs, content, custom, "),
    ("{{{ contents }}}", 1, "there is no value 'contents'"),
    ("{{team}}", 1, "there is no value 'team'"),
    ("{{#title}}\n\n", 3, "a section has no end"),
    ("{{#title}}\n{{/toc}}", 2, "this tag does not end the section that is open"),
    ("{{title", 1, "a tag has no end"),
    ("{{ti tle}}", 1, "this is not a complete tag"),
    // These would hide from the search for templates that include themselves, which never end.
    ("x\n{{> *layout}}", 2, "the name of a template cannot come from a value, as in '*layout'"),
    ("{{<*layout}}{{/*layout}}", 1, "the name of a template cannot come from a value"),
    ("{{=<% %>=}}<%> a %>", 1, "a template cannot change the delimiters '{{' and '}}'"),
    ("{{<base}}{{title}}{{/base}}", 1, "only blocks, such as '{{$main}}…{{/main}}', can be inside a '{{<…}}' tag"),
])
func mistakesInTemplates(template: String, line: Int, message: String) throws {
    let error = #expect(throws: (any Error).self) { try templates(["a.mustache": template]) }
    #expect("\(try #require(error))".contains("/a.mustache:\(line): error: \(message)"))
}

@Test func templatesThatIncludeThemselves() throws {
    let error = #expect(throws: (any Error).self) { try templates(["a.mustache": "{{> b}}", "b.mustache": "{{title}}{{> c}}", "c.mustache": "{{<a}}{{/a}}"]) }
    #expect("\(try #require(error))".hasSuffix("/a.mustache: error: the template includes itself: a → b → c → a"))
    // Not a circle, only a template that several others include.
    #expect(try templates(["a.mustache": "{{> b}}{{> c}}", "b.mustache": "{{> c}}", "c.mustache": "x"]).render(page("a")) == "xx")
}

@Test func templatesAreNotSymbolicLinks() throws {
    let directory = try directory(["private.txt": "secret", "theme/a.mustache": "a"])
    let theme = directory.appendingPathComponent("theme")
    #expect(try Templates(customDirectory: theme).render(page("a")) == "a")
    try FileManager.default.createSymbolicLink(at: theme.appendingPathComponent("footer.mustache"), withDestinationURL: directory.appendingPathComponent("private.txt"))
    let error = #expect(throws: (any Error).self) { try Templates(customDirectory: theme) }
    #expect("\(try #require(error))".hasSuffix("/theme/footer.mustache is a symbolic link; replace it with the file itself"))
}

@Test func functionsInTemplates() throws {
    #expect(try templates(["a.mustache": "{{uppercased(title)}}"]).render(page("a") { $0.title = "t" }) == "T")
    #expect(throws: (any Error).self) { try templates(["a.mustache": "{{uppercased(titel)}}"]) }
}
