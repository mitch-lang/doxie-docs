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
        try #require(Search(path: "/nowhere:" + path)).index(site)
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

/// 'npx' tells where Pagefind is, unless an installed Pagefind goes first. If it does not tell, it runs Pagefind each time.
@Test func pagefindFromNpx() throws {
    let site = try directory(["index.html": ""])
    let write = #"echo "$(basename "$0") $*" > called"#
    let asked = #"echo "$*" > "$(dirname "$0")/asked""#
    let npx = "npx --yes --loglevel=error pagefind@1.6.0 --quiet --site .\n"
    for (path, command, asks) in [
        (try tools(["npx": "exit 1", "pagefind": write]), "pagefind --quiet --site .\n", false),
        (try tools(["npx": "case \"$*\" in *' -c '*) \(asked); echo pagefind;; *) \(write);; esac"]), npx, true),
        (try tools(["npx": "case \"$*\" in *' -c '*) \(asked); exit 1;; *) \(write);; esac"]), npx, true),
    ] {
        let fromNpx = try PagefindFromNpx(directory: directory([:]).appendingPathComponent("npx"))
        try #require(Search(path: path, fromNpx: fromNpx)).index(site)
        #expect(try text(site.appendingPathComponent("called")) == command)
        let question = try? text(URL(fileURLWithPath: path).appendingPathComponent("asked"))
        #expect(question == (asks ? "--yes --loglevel=error --package=pagefind@1.6.0 -c command -v pagefind\n" : nil))
        // Only for the owner, and a project of its own for npm.
        #expect(try FileManager.default.attributesOfItem(atPath: fromNpx.directory.path)[.posixPermissions] as? Int == 0o700)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fromNpx.directory.path) == ["node_modules"])
    }
}

/// If Pagefind from 'npx' does not run without 'npx', the builds go through 'npx', unless Pagefind fails there as well.
@Test func pagefindThatOnlyRunsThroughNpx() throws {
    let site = try directory(["index.html": ""])
    for (works, runs) in [(true, ["found", "npx", "npx"]), (false, ["found", "npx", "found", "npx"])] {
        let npx = "case \"$*\" in *' -c '*) echo \"$(dirname \"$0\")/found\";; *) echo npx >> \"$(dirname \"$0\")/runs\"; \(works ? "" : "exit 1");; esac"
        let path = try tools(["npx": npx, "found": #"echo found >> "$(dirname "$0")/runs"; exit 1"#])
        let search = try #require(Search(path: path, fromNpx: PagefindFromNpx(directory: directory([:]).appendingPathComponent("npx"))))
        for _ in 0..<2 {
            if works { try search.index(site) } else { #expect(throws: (any Error).self) { try search.index(site) } }
        }
        #expect(try text(URL(fileURLWithPath: path).appendingPathComponent("runs")).split(separator: "\n") == runs.map { Substring($0) })
    }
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
