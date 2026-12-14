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
        #expect(question == (asks ? "--yes --loglevel=error --script-shell=/bin/sh --package=pagefind@1.6.0 -c command -v pagefind\n" : nil))
        // Only for the owner, and a project of its own for npm.
        #expect(try FileManager.default.attributesOfItem(atPath: fromNpx.directory.path)[.posixPermissions] as? Int == 0o700)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fromNpx.directory.path) == ["node_modules"])
    }
}

/// If Pagefind from 'npx' does not run without 'npx', the builds go through 'npx', unless Pagefind fails there as well.
@Test func pagefindThatOnlyRunsThroughNpx() throws {
    let site = try directory(["index.html": ""])
    for (works, runs) in [(true, ["found", "npx", "npx"]), (false, ["found", "npx", "found", "npx"])] {
        let log = try directory([:]).appendingPathComponent("runs")
        let found = try pagefindPackage("echo found >> '\(log.path)'; exit 1")
        let npx = "case \"$*\" in *' -c '*) echo '\(found)';; *) echo npx >> '\(log.path)'; \(works ? "" : "exit 1");; esac"
        let fromNpx = try PagefindFromNpx(directory: directory([:]).appendingPathComponent("npx"))
        let search = try #require(Search(path: tools(["npx": npx]), fromNpx: fromNpx, environment: [:]))
        for _ in 0..<2 {
            if works { try search.index(site) } else { #expect(throws: (any Error).self) { try search.index(site) } }
        }
        #expect(try text(log).split(separator: "\n") == runs.map { Substring($0) })
    }
}

/// The builds run a copy of the program that 'npx' runs as Pagefind 1.6.0, in a directory of their own, so that changes to
/// npm's files no longer count. The copy is made again if it is gone. Anything else goes through 'npx'.
@Test func pagefindFromNpxIsACopy() throws {
    let site = try directory(["index.html": ""])
    let log = try directory([:]).appendingPathComponent("runs")
    let program = #"echo "$0" >> '\#(log.path)'"#
    func package(_ change: (URL) throws -> Void) throws -> String {
        let path = try pagefindPackage(program)
        try change(URL(fileURLWithPath: path).deletingLastPathComponent().deletingLastPathComponent())
        return path
    }
    let platform = pagefindPlatform
    var cases: [(answer: String, copied: String?)] = [
        (try pagefindPackage(program), "pagefind_extended"),
        (try package { try FileManager.default.moveItem(at: $0.appendingPathComponent("\(platform)/bin/pagefind_extended"),
                                                        to: $0.appendingPathComponent("\(platform)/bin/pagefind")) }, "pagefind"),
        (try pagefindPackage(program, version: "1.5.0"), nil),
        (try package { try write(#"{"name": "other", "version": "1.6.0"}"#, to: $0.appendingPathComponent("pagefind/package.json")) }, nil),
        (try package { try write(#"{"name": "\#(platform)", "version": "1.5.0"}"#, to: $0.appendingPathComponent("\(platform)/package.json")) }, nil),
        (try package { try FileManager.default.removeItem(at: $0.appendingPathComponent(platform)) }, nil),
        (try tools(["pagefind": program]) + "/pagefind", nil),
        (try package { try FileManager.default.removeItem(at: $0.appendingPathComponent(".bin/pagefind")) }, nil),
        // Something else in the place of Pagefind's launcher.
        (try package {
            try FileManager.default.removeItem(at: $0.appendingPathComponent(".bin/pagefind"))
            try write("#!/bin/sh\n", to: $0.appendingPathComponent(".bin/pagefind"))
        }, nil),
        (try package {
            try write("other", to: $0.appendingPathComponent("other/bin.cjs"))
            try FileManager.default.removeItem(at: $0.appendingPathComponent(".bin/pagefind"))
            try FileManager.default.createSymbolicLink(atPath: $0.appendingPathComponent(".bin/pagefind").path, withDestinationPath: "../other/bin.cjs")
        }, nil),
        // The file that a link leads to.
        (try package {
            let link = $0.appendingPathComponent("\(platform)/bin/pagefind_extended")
            let elsewhere = try tools(["real": program]) + "/real"
            try FileManager.default.removeItem(at: link)
            try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: elsewhere)
        }, "real"),
        (try package {
            let directory = $0.appendingPathComponent("\(platform)/bin/pagefind_extended")
            try FileManager.default.removeItem(at: directory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }, nil),
    ]
    #if os(macOS) && arch(arm64)
    // Node for Intel processors, under Rosetta.
    cases.append((try pagefindPackage(program, platform: "@pagefind/darwin-x64"), "pagefind_extended"))
    #endif
    for (answer, copied) in cases {
        try? FileManager.default.removeItem(at: log)
        let npx = "case \"$*\" in *' -c '*) echo asked >> '\(log.path)'; echo '\(answer)';; *) echo npx >> '\(log.path)';; esac"
        let fromNpx = try PagefindFromNpx(directory: directory([:]).appendingPathComponent("npx"))
        let search = try #require(Search(path: tools(["npx": npx]), fromNpx: fromNpx, environment: [:]))
        let source = Search.program(of: answer, environment: [:])
        #expect((source != nil) == (copied != nil), "\(answer)")
        try search.index(site)
        if let source { try write("#!/bin/sh\necho changed >> '\(log.path)'\n", to: URL(fileURLWithPath: source)) }
        try search.index(site)
        try? FileManager.default.removeItem(at: fromNpx.directory.appendingPathComponent(copied ?? "none"))
        try search.index(site)
        // Where the checked path leads.
        let real = try #require(realpath(fromNpx.directory.path, nil).map { String(cString: $0) })
        let copy = real + "/" + (copied ?? "none")
        let runs = copied == nil ? ["asked", "npx", "npx", "npx"] : ["asked", copy, copy, "asked", "changed"]
        #expect(try text(log).split(separator: "\n").map(String.init) == runs, "\(answer)")
    }

    // Pagefind's launcher would run another program.
    let answer = try pagefindPackage(program)
    #expect(Search.program(of: answer, environment: [:]) != nil)
    for name in ["PAGEFIND_EXTENDED_BINARY_PATH", "PAGEFIND_BINARY_PATH", "npm_config_arch"] {
        #expect(Search.program(of: answer, environment: [name: "x"]) == nil)
    }
}

/// The copy is only used where nobody else can replace it or a directory above it. Others may write to a directory with the
/// sticky bit, as they cannot replace what is in it.
@Test func pagefindFromNpxOnlyWhereSafe() throws {
    let site = try directory(["index.html": ""])
    let log = try directory([:]).appendingPathComponent("runs")
    let answer = try pagefindPackage("echo copy >> '\(log.path)'")
    let npx = try tools(["npx": "case \"$*\" in *' -c '*) echo '\(answer)';; *) echo npx >> '\(log.path)';; esac"])
    var cases: [(parent: (URL) throws -> Void, runs: String)] = [
        ({ _ in }, "copy"),
        ({ try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: $0.path) }, "npx"),
        ({ try FileManager.default.setAttributes([.posixPermissions: 0o775], ofItemAtPath: $0.path) }, "npx"),
        ({ try FileManager.default.setAttributes([.posixPermissions: 0o1777], ofItemAtPath: $0.path) }, "copy"),
    ]
    #if os(macOS)
    // Rules that the mode does not show.
    cases.append(({ _ = try output(of: ["/bin/chmod", "+a", "everyone allow add_subdirectory,delete_child", $0.path], in: $0, log: .standardError) }, "npx"))
    cases.append(({ _ = try output(of: ["/bin/chmod", "+a", "everyone deny delete", $0.path], in: $0, log: .standardError) }, "copy"))
    #endif
    for (index, (change, runs)) in cases.enumerated() {
        try? FileManager.default.removeItem(at: log)
        let parent = try directory([:])
        let fromNpx = try PagefindFromNpx(directory: parent.appendingPathComponent("npx"))
        try change(parent)
        try #require(Search(path: npx, fromNpx: fromNpx, environment: [:])).index(site)
        #expect(try text(log) == runs + "\n", "\(index)")
    }
}

/// The copy is made where the checked path leads, and not through a link that somebody could change. Its directory is made
/// again if somebody removes it.
@Test func pagefindFromNpxThroughALink() throws {
    let site = try directory(["index.html": ""])
    let log = try directory([:]).appendingPathComponent("runs")
    let answer = try pagefindPackage("echo copy >> '\(log.path)'")
    let npx = try tools(["npx": "case \"$*\" in *' -c '*) echo asked >> '\(log.path)'; echo '\(answer)';; *) echo npx >> '\(log.path)';; esac"])
    let real = try directory([:])
    let links = try directory([:])
    try FileManager.default.createSymbolicLink(atPath: links.appendingPathComponent("link").path, withDestinationPath: real.path)
    let fromNpx = try PagefindFromNpx(directory: links.appendingPathComponent("link/npx"))
    let search = try #require(Search(path: npx, fromNpx: fromNpx, environment: [:]))
    try search.index(site)
    let copy = try #require(fromNpx.path)
    #expect(copy.hasPrefix(try #require(realpath(real.path, nil).map { String(cString: $0) }) + "/npx/"))
    try FileManager.default.removeItem(at: real.appendingPathComponent("npx"))
    try search.index(site)
    #expect(try text(log).split(separator: "\n") == ["asked", "copy", "asked", "copy"])
}

/// If neither the question nor 'npx' worked, perhaps for want of a network, 'npx' is asked again at the next build.
@Test func pagefindFromNpxAfterAFailure() throws {
    let site = try directory(["index.html": ""])
    let log = try directory([:]).appendingPathComponent("runs")
    let works = log.deletingLastPathComponent().appendingPathComponent("works")
    let answer = try pagefindPackage("echo copy >> '\(log.path)'")
    let npx = """
        [ -f '\(works.path)' ] || { echo failed >> '\(log.path)'; exit 1; }
        case "$*" in *' -c '*) echo asked >> '\(log.path)'; echo '\(answer)';; *) echo npx >> '\(log.path)';; esac
        """
    let search = try #require(Search(path: tools(["npx": npx]), fromNpx: PagefindFromNpx(directory: directory([:]).appendingPathComponent("npx")), environment: [:]))
    #expect(throws: (any Error).self) { try search.index(site) }
    try write("", to: works)
    try search.index(site)
    #expect(try text(log).split(separator: "\n") == ["failed", "failed", "asked", "copy"])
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
