import DoxieDocsCore
@testable import DoxieDocsSite
import Foundation
import Testing

@Test func allSettings() throws {
    let configuration = try Configuration(yaml: """
    # A comment
    site_name: "Acme: Docs"
    site_url: https://acme.github.io/kit
    docs:
      - catalog: Docs/Guide.docc
      - target: AcmeAuth
      - archive: build/App.doccarchive
    modules:
      Shop: App/Shop
    link_format: https://gitlab.com/a/b/-/blob/{commit}/{path}#L{first}-{last}
    directory_urls: false
    search: false
    theme:
      custom_dir: theme
      accent: "#7c3aed"
    extra_css: [theme/extra.css]
    snippets:
      documentation_comments: true
      hide_access_levels: [package, public]
    book:
      title: The Book
      author: Jane Doe
      cover: Docs/cover.png
    """)
    #expect(configuration.siteName == "Acme: Docs")
    #expect(configuration.siteURL == "https://acme.github.io/kit/")
    #expect(configuration.sources == [.catalog("Docs/Guide.docc"), .target("AcmeAuth"), .archive("build/App.doccarchive")])
    #expect(configuration.modules == ["Shop": "App/Shop"])
    #expect(configuration.linkFormat == "https://gitlab.com/a/b/-/blob/{commit}/{path}#L{first}-{last}")
    #expect(!configuration.directoryURLs)
    #expect(!configuration.search)
    #expect(configuration.theme == .init(customDirectory: "theme", accent: "#7c3aed"))
    #expect(configuration.extraCSS == ["theme/extra.css"])
    #expect(configuration.snippets == SnippetStyle(documentationComments: true, hiddenAccessLevels: ["package", "public"]))
    #expect(configuration.book == .init(title: "The Book", author: "Jane Doe", cover: "Docs/cover.png"))

    let defaults = try Configuration(yaml: "site_name: A\ndocs: [target: B]")
    #expect(defaults.directoryURLs && defaults.search && defaults.theme == .init() && defaults.extraCSS == [])
    #expect(defaults.snippets == SnippetStyle() && defaults.book == .init())
    for color in ["teal", "oklch(0.6 0.2 300 / 90%)", "rgb(10, 20, 30)", "color(display-p3 1 .5 0)"] {
        #expect(try Configuration(yaml: "site_name: A\ndocs: [target: B]\ntheme: {accent: '\(color)'}").theme.accent == color)
    }
}

@Test func anotherAddress() throws {
    var configuration = try Configuration(yaml: "site_name: A\nsite_url: https://example.org/a\ndocs: [target: B]")
    try configuration.setSiteURL("https://docs.example.org")
    #expect(configuration.siteURL == "https://docs.example.org/" && configuration.basePath == "/")
    try configuration.setSiteURL("https://acme.github.io/kit/")
    #expect(configuration.siteURL == "https://acme.github.io/kit/" && configuration.basePath == "/kit/")
    for wrong in ["", "acme.github.io/kit", "https://acme.github.io/kit?a=b"] {
        #expect(throws: (any Error).self) { try configuration.setSiteURL(wrong) }
    }
}

@Test(arguments: [
    ("", 1, "expected settings such as 'site_name: My Docs'"),
    ("just text", 1, "expected settings such as 'site_name: My Docs'"),
    ("docs:\n  - target: A", 1, "'site_name' is missing"),
    ("site_name: A", 1, "'docs' is missing"),
    ("site_name: A\nsite_nam: B", 2, "unknown setting 'site_nam'"),
    ("site_name: [A]", 1, "'site_name' has to be a text"),
    ("site_name:\ndocs:\n  - target: A", 1, "'site_name' has to be a text"),
    ("site_name: A\nsite_url: acme.com", 2, "'site_url' has to be an address such as https://example.org/docs"),
    ("site_name: A\nsite_url: 'https:acme.com'", 2, "'site_url' has to be an address such as https://example.org/docs"),
    ("site_name: A\nsite_url: 'https://acme.com/?a=b'", 2, "'site_url' has to be an address such as https://example.org/docs"),
    ("site_name: A\nsite_url: 'https://acme.com/#a'", 2, "'site_url' has to be an address such as https://example.org/docs"),
    ("site_name: A\nsite_url: 'ftp://acme.com'", 2, "'site_url' has to be an address such as https://example.org/docs"),
    ("site_name: A\ndocs: B", 2, "'docs' has to be a list"),
    ("site_name: A\ndocs: []", 2, "'docs' has to be a list"),
    ("site_name: A\ndocs:\n  - target: B\n  - C", 4, "expected one of 'catalog: …', 'target: …', or 'archive: …'"),
    ("site_name: A\ndocs:\n  - folder: B", 3, "unknown kind of documentation 'folder'; use 'catalog', 'target', or 'archive'"),
    ("site_name: A\ndirectory_urls: maybe", 2, "'directory_urls' has to be true or false"),
    ("site_name: A\nsearch: pagefind", 2, "'search' has to be true or false"),
    ("site_name: A\ntheme: dark", 2, "'theme' has to contain settings such as 'custom_dir: theme'"),
    ("site_name: A\ntheme:\n  color: red", 3, "unknown setting 'color' in 'theme'; use 'custom_dir' or 'accent'"),
    ("site_name: A\ntheme:\n  accent: 'red; } body { display: none'", 3, "'accent' has to be a color such as \"#7c3aed\""),
    ("site_name: A\ntheme:\n  accent: </style>", 3, "'accent' has to be a color such as \"#7c3aed\""),
    ("site_name: A\nextra_css: a.css", 2, "'extra_css' has to be a list of files"),
    ("site_name: A\nmodules: Sources", 2, "'modules' has to contain lines such as 'Shop: Sources/Shop'"),
    ("site_name: A\nsnippets: true", 2, "'snippets' has to contain settings such as 'documentation_comments: true'"),
    ("site_name: A\nsnippets:\n  comments: true", 3, "unknown setting 'comments' in 'snippets'; use 'documentation_comments' or 'hide_access_levels'"),
    ("site_name: A\nsnippets:\n  documentation_comments: yes please", 3, "'documentation_comments' has to be true or false"),
    ("site_name: A\nsnippets:\n  hide_access_levels: package", 3, "'hide_access_levels' has to be a list such as [package]"),
    ("site_name: A\nsnippets:\n  hide_access_levels:\n    - package\n    - static", 5,
     "'static' is not an access level; use one of fileprivate, internal, open, package, private, public"),
    ("site_name: A\nbook: Mine", 2, "'book' has to contain settings such as 'author: Jane Doe'"),
    ("site_name: A\nbook:\n  isbn: 1", 3, "unknown setting 'isbn' in 'book'; use 'title', 'author', or 'cover'"),
    ("site_name: A\nbook:\n  author: [A, B]", 3, "'author' has to be a text"),
])
func mistakesInTheConfiguration(yaml: String, line: Int, message: String) {
    #expect(throws: Configuration.Problem(line: line, message: message)) { try Configuration(yaml: yaml) }
}

@Test func invalidYAMLNamesTheLine() throws {
    let root = try directory(["doxie.yml": "site_name: A\ndocs:\n  - target: [B\n"])
    let error = #expect(throws: (any Error).self) { try Configuration(contentsOf: root.appendingPathComponent("doxie.yml")) }
    #expect("\(try #require(error))".contains("doxie.yml:4: error: "))
}
