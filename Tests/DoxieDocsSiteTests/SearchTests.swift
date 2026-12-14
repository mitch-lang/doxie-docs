@testable import DoxieDocsSite
import Foundation
import Testing

@Test func toolsForTheSearchIndex() throws {
    let site = try directory(["index.html": ""])
    let write = #"echo "$(basename "$0") $*" > called"#
    // An installed Pagefind goes before one from the internet.
    for (path, command) in [
        (try tools(["npx": write, "pagefind": write]), "pagefind --quiet --site ."),
        (try tools(["npx": write]), "npx --yes --loglevel=error pagefind@1.6.0 --quiet --site ."),
    ] {
        let search = try #require(Search(path: "/nowhere:" + path))
        try search.index(site)
        #expect(try text(site.appendingPathComponent("called")) == command + "\n")
        // Or to another directory in the site first.
        try search.indexAside(site)
        #expect(try text(site.appendingPathComponent("called")).hasPrefix("\(command) --output-path \(site.path)/.pagefind-"))
    }
    #expect(Search(path: try directory(["pagefind": "not a program"]).path) == nil)
    #expect(Search(path: nil) == nil)

    // The directories in 'PATH' can be relative to the one that 'dxd' runs in, which is not the one of the site.
    let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).pathComponents.count - 1
    let relative = String(repeating: "../", count: here) + (try tools(["pagefind": "touch found"])).dropFirst()
    try #require(Search(path: relative)).index(site)
    #expect(try files(in: site).contains("found"))

    // Pagefind gets the variables, and only those.
    let variables = try tools(["pagefind": #"echo "${PAGEFIND_OUTPUT_SUBDIR-none} ${HOME-none}" > called"#])
    try #require(Search(path: variables, environment: ["PAGEFIND_OUTPUT_SUBDIR": "search"])).index(site)
    #expect(try text(site.appendingPathComponent("called")) == "search none\n")
    try #require(Search(path: variables, environment: ["HOME": "/home"])).indexAside(site)
    #expect(try text(site.appendingPathComponent("called")) == "none /home\n")

    let error = #expect(throws: (any Error).self) { try #require(Search(path: tools(["npx": "exit 1"]))).index(site) }
    #expect("\(try #require(error))" == "'npx' failed; see its messages above")
}

/// Pagefind writes the index to another directory first only for the preview, and only if nothing can tell it to write the
/// index elsewhere.
@Test func searchIndexAside() throws {
    let site = try directory(["index.html": ""])
    let path = try tools(["pagefind": ""])
    func resource(_ address: String, _ file: String?, loads: Bool = true) -> Site.Resource { .init(address: address, file: file, loadsWithThePage: loads) }
    let resources: Set = [
        resource("assets/custom_pagefind.css", "assets/custom_pagefind.css"), resource("/pagefind.js", "pagefind.js"),
        resource("pagefind/a.css", "docs/pagefind/a.css"), resource("/pagefind/", "pagefind/index.html", loads: false),
        resource("https://example.com/pagefind/a.js", nil),
    ]
    #expect(try #require(Search(path: path, environment: ["PATH": path])).canIndexAside(site, resources: resources))
    // A file of the index that a page loads as it opens, in any case, or Pagefind's old place for the index.
    for resource in [
        resource("ui.css", "pagefind/ui.css"), resource("/PageFind/ui.js?v=1", "PageFind/ui.js"),
        resource("../_pagefind/ui.js", "_pagefind/ui.js", loads: false), resource("https://example.com/_pagefind/ui.js", nil),
    ] {
        #expect(try !#require(Search(path: path, environment: ["PATH": path])).canIndexAside(site, resources: [resource]), "\(resource)")
    }
    // Pagefind reads its variables in any case.
    for name in ["PAGEFIND_OUTPUT_SUBDIR", "PAGEFIND_output_subdir", "pagefind_bundle_dir"] {
        #expect(try !#require(Search(path: path, environment: [name: "search"])).canIndexAside(site, resources: resources))
    }
    let settings = try directory(["index.html": "", "pagefind.yml": "output_subdir: search\n"])
    #expect(try !#require(Search(path: path, environment: [:])).canIndexAside(settings, resources: resources))

    // Otherwise the pages are there only after the index, as they always are for 'dxd build'.
    let page = "# Guide\n\n@Metadata {\n   @TechnologyRoot\n}\n\nPagefind 1.0 no longer writes to `/_pagefind/`.\n"
    let legacy = "<script src=\"/_pagefind/pagefind-ui.js\"></script>\n"
    // Addresses of the index, read as the browser reads them, unless the browser does not load them with the page.
    let based = "<base href=\"/pagefind/\"><script src=\"pagefind-ui.js\"></script>\n"
    let encoded = "<link rel=\"stylesheet\" href=\"/%70agefind/pagefind-ui.css\">\n"
    let canonical = "<link rel=\"canonical\" href=\"/pagefind/\">\n"
    for (theme, written, aside) in [
        (["pagefind.yml": "output_subdir: search\n"], true, false), ([:], false, false), (["old.html": legacy], true, false), ([:], true, true),
        (["based.html": based], true, false), (["encoded.html": encoded], true, false), (["canonical.html": canonical], true, true),
    ] {
        let files = theme.reduce(into: ["Guide.docc/Guide.md": page, "theme/.keep": "", "work/.keep": ""]) { $0["theme/" + $1.key] = $1.value }
        let root = try directory(files)
        let yaml = "site_name: A\ntheme:\n  custom_dir: theme\ndocs:\n  - catalog: Guide.docc\n"
        let builder = SiteBuilder(root: root, configuration: try Configuration(yaml: yaml))
        let site = root.appendingPathComponent("site")
        let environment = ["PATH": try tools(["pagefind": "echo \"$*\" > called\n"])]
        var indexedFirst: Bool?
        let outcome = try builder.write(to: site, package: nil, strict: false, work: root.appendingPathComponent("work"), environment: environment, written: written ? { _ in
            indexedFirst = FileManager.default.fileExists(atPath: site.appendingPathComponent("called").path)
        } : nil)
        #expect(outcome.errors.isEmpty && indexedFirst == (written ? !aside : nil), "\(theme) \(written)")
        let called = try text(site.appendingPathComponent("called"))
        #expect(aside ? called.hasPrefix("--quiet --site . --output-path ") : called == "--quiet --site .\n", "\(theme) \(written)")
    }
}

/// The files of the index move to their places one by one, next to those of the theme, replacing any of the same name.
@Test func movingTheSearchIndex() throws {
    let site = try directory(["index.html": "", "pagefind/help.html": "theme", "pagefind/pagefind.js": "theme"])
    let pagefind = "for output; do :; done\nmkdir -p \"$output/fragment\" && echo index > \"$output/pagefind.js\" && echo a > \"$output/fragment/a\"\n"
    #expect(try #require(Search(path: tools(["pagefind": pagefind]))).indexAside(site))
    #expect(try files(in: site) == ["index.html", "pagefind/help.html", "pagefind/pagefind.js", "pagefind/fragment/a"])
    #expect(try text(site.appendingPathComponent("pagefind/pagefind.js")) == "index\n")
    #expect(try text(site.appendingPathComponent("pagefind/help.html")) == "theme")
    // Without a file of the same name, nothing is replaced.
    try FileManager.default.removeItem(at: site.appendingPathComponent("pagefind"))
    #expect(try !#require(Search(path: tools(["pagefind": pagefind]))).indexAside(site))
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
