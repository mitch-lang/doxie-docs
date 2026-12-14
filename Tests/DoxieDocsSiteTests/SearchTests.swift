@testable import DoxieDocsSite
import Foundation
import Testing

@Test func toolsForTheSearchIndex() throws {
    let site = try directory(["index.html": ""])
    let write = #"echo "$(basename "$0") $*" > called"#
    // An installed Pagefind goes before one from the internet.
    for (path, command) in [
        (try tools(["npx": write, "pagefind": write]), "pagefind --quiet --site .\n"),
        (try tools(["npx": write]), "npx --yes --loglevel=error pagefind@1.6.0 --quiet --site .\n"),
    ] {
        let search = try #require(Search(path: "/nowhere:" + path))
        #expect(search.throughNpx == command.hasPrefix("npx"))
        try search.index(site)
        #expect(try text(site.appendingPathComponent("called")) == command)
    }
    #expect(Search(path: try directory(["pagefind": "not a program"]).path) == nil)
    #expect(Search(path: nil) == nil)

    // The directories in 'PATH' can be relative to the one that 'dxd' runs in, which is not the one of the site.
    let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).pathComponents.count - 1
    let relative = String(repeating: "../", count: here) + (try tools(["pagefind": "touch found"])).dropFirst()
    try #require(Search(path: relative)).index(site)
    #expect(try files(in: site).contains("found"))

    let error = #expect(throws: (any Error).self) { try #require(Search(path: tools(["npx": "exit 1"]))).index(site) }
    #expect("\(try #require(error))" == "'npx' failed; see its messages above")
}

/// Without search in the settings, nothing looks for Pagefind.
@Test func noSearchNoPagefind() throws {
    let page = "# Guide\n\n@Metadata {\n   @TechnologyRoot\n}\n\nFirst.\n"
    let root = try directory(["Guide.docc/Guide.md": page, "work/.keep": ""])
    let builder = SiteBuilder(root: root, configuration: try Configuration(yaml: "site_name: A\nsearch: false\ndocs:\n  - catalog: Guide.docc\n"))
    var looked = false
    let outcome = try builder.write(to: root.appendingPathComponent("site"), package: nil, strict: false, work: root.appendingPathComponent("work")) {
        looked = true
        return nil
    }
    #expect(outcome.pages > 0 && !looked)
}

private let hasPagefind = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").contains {
    FileManager.default.isExecutableFile(atPath: "\($0)/pagefind")
}

@Test(.enabled(if: hasPagefind, "Pagefind is not installed"))
func searchIndex() throws {
    let root = try directory(["Guide.docc/Guide.md": "# Guide\n\n@Metadata {\n   @TechnologyRoot\n}\n\nText.\n"])
    let site = root.appendingPathComponent("site")
    func build(_ yaml: String) throws {
        let outcome = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: A\n\(yaml)docs:\n  - catalog: Guide.docc\n")).build(to: site, strict: true)
        #expect(outcome.warnings == [])
    }
    try build("")
    #expect(try files(in: site).isSuperset(of: ["pagefind/pagefind.js", "pagefind/pagefind-entry.json"]))
    #expect(try text(site.appendingPathComponent("pagefind/pagefind-entry.json")).contains(#""page_count":1"#))
    #expect(try text(site.appendingPathComponent("documentation/guide/index.html")).contains("data-action=\"search\" aria-label=\"Search\""))

    try build("search: false\n")
    #expect(try !files(in: site).contains("pagefind/pagefind.js"))
    #expect(try !text(site.appendingPathComponent("documentation/guide/index.html")).contains("data-action=\"search\""))

    // The links to the files of the index are checked after Pagefind writes them, and the others before, also those to a
    // page of the theme there.
    try write("# Guide\n\n@Metadata {\n   @TechnologyRoot\n}\n\nText.\n\n[Style](/pagefind/pagefind-ui.css) [Other](/pagefind/other.js) [Gone](/gone.html) [Help](/pagefind/help.html#nowhere)\n",
              to: root.appendingPathComponent("Guide.docc/Guide.md"))
    try write("<h2 id=\"here\">Help</h2>\n", to: root.appendingPathComponent("theme/pagefind/help.html"))
    let yaml = "site_name: A\ntheme:\n  custom_dir: theme\ndocs:\n  - catalog: Guide.docc\n"
    let outcome = try SiteBuilder(root: root, configuration: Configuration(yaml: yaml)).build(to: site, strict: false)
    #expect(outcome.warnings == [
        "/documentation/guide: a link leads to /gone.html, which is not on this site",
        "/documentation/guide: there is no heading 'nowhere' on pagefind/help.html",
        "/documentation/guide: a link leads to /pagefind/other.js, which is not on this site",
    ])
    // A strict build that has failed already writes no index, and does not check the links to it.
    try write("# Guide\n\n@Metadata {\n   @TechnologyRoot\n   @CustomMetadata(key: \"layout\", value: \"nowhere\")\n}\n\nText.\n\n[Style](/pagefind/pagefind-ui.css)\n",
              to: root.appendingPathComponent("Guide.docc/Guide.md"))
    let failed = try SiteBuilder(root: root, configuration: Configuration(yaml: "site_name: A\ndocs:\n  - catalog: Guide.docc\n")).build(to: site, strict: true)
    #expect(failed.warnings.count == 1 && failed.warnings.first?.contains("there is no layout 'nowhere'") == true, "\(failed.warnings)")
}
