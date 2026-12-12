@testable import DoxieDocsSite
import Foundation
import Testing

private let examples: [(html: String, ids: Set<String>, links: [String])] = [
    (#"<h2 id="a">A</h2><a class="x" href="b/#c">B</a>"#, ["a"], ["b/#c"]),
    // Other notations, which somebody can use in a template.
    ("<H2 ID='a'>A</H2><A\nHREF = b#c>B</A><p hidden id=d/>", ["a", "d/"], ["b#c"]),
    // Only links, and only to a part of a page.
    (##"<a href="b/">B</a><link href="c#d"><a data-href="#e" title="href=#f">F</a>"##, [], []),
    // Characters that mean something else in a value, in text, and in code.
    (##"<a title="1 > 0" href="#&quot;a&amp;&lt;T&gt;&#39;">A</a>"##, [], ["#\"a&<T>'"]),
    ("&lt;a href=#b&gt; 1 < 2 <> id=\"c\" <3 <", [], []),
    ("<script>if (1 <a && b.id = 'x') { '<b id=c>' }</script><b id=\"d\">", ["d"], []),
    // Not finished.
    ("<a id=\"b", ["b"], []),
    ("<a id=", [""], []),
    ("<a id", [], []),
    ("", [], []),
]

@Test(arguments: examples)
func idsAndLinks(html: String, ids: Set<String>, links: [String]) {
    let scanner = HTMLScanner(Data(html.utf8))
    #expect(scanner.ids == ids)
    #expect(scanner.linksToAnchors == links)
}
