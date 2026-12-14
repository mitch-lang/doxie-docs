@testable import DoxieDocsSite
import Foundation
import Testing

private let examples: [(html: String, ids: Set<String>, links: [String])] = [
    (#"<h2 id="a">A</h2><a class="x" href="b/#c">B</a>"#, ["a"], ["b/#c"]),
    // Other notations, which somebody can use in a template.
    ("<H2 ID='a'>A</H2><A\nHREF = b#c>B</A><p hidden id=d/>", ["a", "d/"], ["b#c"]),
    ("<a HREF=' b#c\n'>B</a><map><area href=d></map>", [], ["b#c", "d"]),
    // Only links, and only names that are complete.
    (##"<a>B</a><link href="c#d"><a data-href="#e" data_id="e" x:id=e title="href=#f id=f">F</a>"##, [], []),
    // Characters that mean something else in a value and in text.
    (##"<a title="1 > 0" href="#&quot;a&amp;&lt;T&gt;&#39;">A</a>"##, [], ["#\"a&<T>'"]),
    ("&lt;a href=#b&gt; 1 < 2 <> id=\"c\" <3 id=c> </a id=c>", [], []),
    // Other ways to write a character. Each is replaced once, and what is none stays.
    ("<b id='caf&#233;'><b id='caf&#xE9;s'><b id='&Eacute;&nbsp;&yuml;&apos;'>", ["café", "cafés", "É\u{A0}ÿ'"], []),
    ("<b id='&amp;lt;&#x110000;&unknown;&amp'>", ["&lt;&#x110000;&unknown;&amp"], []),
    // Comments.
    ("<!-- <h2 id=a> --><h2 id=b><!--><h2 id=c><!---><h2 id=d><!-- > -- <a href=#a>", ["b", "c", "d"], []),
    // Elements that contain only text.
    ("<script>if (1 <a && b.id = 'x') { '</b><b id=c>' }</SCRIPT><b id=d><title><b id=e></title>", ["d"], []),
    ("<style>/* <b id=c> */</style><textarea><a href=#a></textarea ><b id=d>", ["d"], []),
    ("<textarea></textarea-example><a href=#a></textareas><b id=c></textarea/><b id=d><title></title\n><b id=e>", ["d", "e"], []),
    // Not finished.
    ("<a id=\"b", ["b"], []),
    ("<a id=", [""], []),
    ("<a id", [], []),
    ("<script><b id=c>", [], []),
    ("<script></script", [], []),
    ("<", [], []),
    ("", [], []),
]

@Test(arguments: examples)
func idsAndLinks(html: String, ids: Set<String>, links: [String]) {
    let scanner = HTMLScanner(Data(html.utf8))
    #expect(scanner.ids == ids)
    #expect(scanner.links == links)
}

@Test func baseOfTheLinks() {
    func base(_ html: String) -> String? { HTMLScanner(Data(html.utf8)).base }
    #expect(base("<a href='a'><link href='b'>") == nil)
    // Not 'src' of an image, nor a script in text. A canonical address is not loaded with the page.
    let html = "<script src=' a.js'></script><link href=b&amp;c.css rel='icon Stylesheet'><link rel=canonical href=/c/ rel=stylesheet>"
        + "<img src=d.png><code>&lt;script src=e.js&gt;</code>"
    #expect(HTMLScanner(Data(html.utf8)).resources.map { "\($0.address) \($0.loadsWithThePage)" } == ["a.js true", "b&c.css true", "/c/ false"])
    #expect(base("<!-- <base href='a'> --><base target=_top><base href=' /b&amp;c/ '><base href='d'>") == "/b&c/")
}
