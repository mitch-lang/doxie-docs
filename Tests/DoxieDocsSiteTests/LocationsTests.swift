@testable import DoxieDocsSite
import Testing

@Test func directoryAddresses() {
    let locations = Locations()
    #expect(locations.file(of: "/") == "index.html")
    #expect(locations.file(of: "/documentation/kit/page") == "documentation/kit/page/index.html")
    #expect(locations.link(from: "/", toPage: "/documentation/kit") == "documentation/kit/")
    #expect(locations.link(from: "/documentation/kit", toPage: "/") == "../../")
    #expect(locations.link(from: "/documentation/kit", toPage: "/documentation/kit/page") == "page/")
    #expect(locations.link(from: "/documentation/kit/page", toPage: "/documentation/kit") == "../")
    #expect(locations.link(from: "/documentation/kit/page", toPage: "/documentation/kit/page") == "./")
    #expect(locations.link(from: "/documentation/kit/page", toPage: "/documentation/other/page") == "../../other/page/")
    #expect(locations.link(from: "/documentation/kit/page", toFile: "images/Kit/a b#1.png") == "../../../images/Kit/a%20b%231.png")
}

@Test func fileAddresses() {
    let locations = Locations(directoryURLs: false)
    #expect(locations.file(of: "/") == "index.html")
    #expect(locations.file(of: "/documentation/kit") == "documentation/kit/index.html")
    #expect(locations.file(of: "/documentation/kit/page") == "documentation/kit/page.html")
    #expect(locations.link(from: "/documentation/kit/page", toPage: "/") == "../../index.html")
    #expect(locations.link(from: "/documentation/kit", toPage: "/documentation/kit/page") == "page.html")
    #expect(locations.link(from: "/documentation/kit/page/sub", toPage: "/documentation/kit/page") == "../page.html")
    #expect(locations.link(from: "/documentation/kit/page", toPage: "/documentation/kit/page", fragment: "a b") == "#a%20b")
    #expect(locations.link(from: "/documentation/kit/page", toPage: "/documentation/kit/other", fragment: "a") == "other.html#a")
}

/// `index.html` is the first page of the documentation set.
@Test func pagesNamedIndex() {
    let locations = Locations(directoryURLs: false)
    #expect(locations.file(of: "/documentation/kit/index") == "documentation/kit/index/index.html")
    #expect(locations.file(of: "/documentation/kit/index/page") == "documentation/kit/index/page.html")
    #expect(locations.file(of: "/documentation/kit/index/index") == "documentation/kit/index/index/index.html")
    #expect(locations.link(from: "/documentation/kit", toPage: "/documentation/kit/index") == "index/index.html")
    #expect(locations.link(from: "/documentation/kit/index", toPage: "/documentation/kit") == "../index.html")
}

/// A browser takes everything before a colon for the scheme of a URL.
@Test func colonsInAddresses() {
    #expect(Locations().link(from: "/documentation/kit", toPage: "/documentation/kit/set:to:") == "set%3Ato%3A/")
}
