import DoxieDocsCore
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
    let asked = #"printf '%s\n' "$*" > "$(dirname "$0")/asked""#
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
        #expect(question == (asks && copiesPagefind ? "--yes --offline --loglevel=error --workspaces=false --script-shell=/bin/sh --package=pagefind@1.6.0 -c \(Search.whichPagefind)\n" : nil))
        // Made only to ask 'npx': only for the owner, and a project of its own for npm.
        let made = try #require(fromNpx.directory)
        if asks && copiesPagefind {
            #expect(try FileManager.default.attributesOfItem(atPath: made.path)[.posixPermissions] as? Int == 0o700)
            #expect(try FileManager.default.contentsOfDirectory(atPath: made.path) == ["node_modules"])
        } else {
            #expect(!FileManager.default.fileExists(atPath: made.path))
        }
    }
}

/// A copy of Pagefind that does not start, or that macOS stops as it starts, is not used, and nothing is left of it: the builds
/// go through 'npx' from then on, and make no more copies. A copy that runs and fails, or that somebody stops, fails the
/// build, without indexing again through 'npx'.
@Test(.enabled(if: copiesPagefind, "the temporary directory is not safe for a copy"))
func pagefindThatOnlyRunsThroughNpx() throws {
    let site = try directory(["index.html": ""])
    let cases: [(shell: String, onVersion: String, script: String, works: Bool, runs: [String])] = [
        ("/nowhere/sh", "exit 0", "", true, ["npx", "npx"]),
        ("/nowhere/sh", "exit 0", "", false, ["npx", "npx"]),
        // As macOS stops a program that it does not trust.
        ("/bin/sh", "kill -KILL $$", "", true, ["npx", "npx"]),
        // It starts when it is made, but not later.
        ("/bin/sh", #"chmod -x "$0"; exit 0"#, "", true, ["npx", "npx"]),
        ("/bin/sh", #"chmod -x "$0"; exit 0"#, "", false, ["npx", "npx"]),
        ("/bin/sh", "exit 0", "echo failed >> LOG; exit 1", true, ["failed", "failed"]),
        ("/bin/sh", "exit 0", "echo stopped >> LOG; kill -KILL $$", true, ["stopped", "stopped"]),
    ]
    for (index, (shell, onVersion, script, works, runs)) in cases.enumerated() {
        let log = try directory([:]).appendingPathComponent("runs")
        let answer = try pagefindPackage(script.replacingOccurrences(of: "LOG", with: "'\(log.path)'"), shell: shell, onVersion: onVersion)
        let npx = "case \"$*\" in *' -c '*) echo asked >> '\(log.path)'; echo '\(answer)';; *) echo npx >> '\(log.path)'; \(works ? "" : "exit 1");; esac"
        let fromNpx = try PagefindFromNpx(directory: directory([:]).appendingPathComponent("npx"))
        let search = try #require(Search(path: tools(["npx": npx]), fromNpx: fromNpx))
        let runsCopy = runs[0] != "npx"
        for _ in 0..<2 {
            if works && !runsCopy { try search.index(site) } else { #expect(throws: (any Error).self) { try search.index(site) } }
        }
        #expect(try text(log).split(separator: "\n") == (["asked"] + runs).map { Substring($0) }, "\(index)")
        let kept = try FileManager.default.contentsOfDirectory(atPath: try #require(fromNpx.directory).path)
        #expect(kept.count == (runsCopy ? 2 : 1) && kept.contains("node_modules"), "\(index)")
    }
}

/// The builds run a copy of the program that Pagefind 1.6.0's launcher chooses where 'npx' runs it, in a directory of their
/// own, so that changes to npm's files no longer count. The copy is made again if it is gone or no longer runs, and nothing is
/// left of the old one. Anything else goes through 'npx'.
@Test func pagefindFromNpxIsACopy() throws {
    let site = try directory(["index.html": ""])
    let log = try directory([:]).appendingPathComponent("runs")
    let program = #"[ "$1" = --version ] && exit 0; echo "$0" >> '\#(log.path)'"#
    /// The answer for Pagefind as `npx` installs it, after `change` to its `node_modules`, which can return another program.
    func package(_ change: (URL) throws -> String? = { _ in nil }) throws -> String {
        let lines = try pagefindPackage(program).split(separator: "\n").map(String.init)
        let chosen = try change(URL(fileURLWithPath: lines[0]).deletingLastPathComponent().deletingLastPathComponent())
        return lines[0] + "\n" + (chosen ?? lines[1])
    }
    let platform = pagefindPlatform
    let elsewhere = try tools(["pagefind": program, "pagefind_extended": program])
    let cases: [(answer: String, copied: String?)] = [
        (try package(), "pagefind_extended"),
        (try package {
            let program = $0.appendingPathComponent("\(platform)/bin/pagefind")
            try FileManager.default.moveItem(at: $0.appendingPathComponent("\(platform)/bin/pagefind_extended"), to: program)
            return program.path
        }, "pagefind"),
        // A package of Pagefind's for another system, which Node's processor or npm's settings can choose.
        (try package {
            let other = $0.appendingPathComponent("@pagefind/other-x64")
            try write(#"{"name": "@pagefind/other-x64", "version": "1.6.0"}"#, to: other.appendingPathComponent("package.json"))
            try FileManager.default.copyItem(at: $0.appendingPathComponent("\(platform)/bin"), to: other.appendingPathComponent("bin"))
            return other.appendingPathComponent("bin/pagefind_extended").path
        }, "pagefind_extended"),
        (try pagefindPackage(program, version: "1.5.0"), nil),
        (try package {
            try write(#"{"name": "other", "version": "1.6.0"}"#, to: $0.appendingPathComponent("pagefind/package.json"))
            return nil
        }, nil),
        (try package {
            try write(#"{"name": "\#(platform)", "version": "1.5.0"}"#, to: $0.appendingPathComponent("\(platform)/package.json"))
            return nil
        }, nil),
        (try package { try FileManager.default.removeItem(at: $0.appendingPathComponent(platform)); return nil }, nil),
        ("\(elsewhere)/pagefind\n\(elsewhere)/pagefind_extended", nil),
        (try package { try FileManager.default.removeItem(at: $0.appendingPathComponent(".bin/pagefind")); return nil }, nil),
        // Something else in the place of Pagefind's launcher.
        (try package {
            try FileManager.default.removeItem(at: $0.appendingPathComponent(".bin/pagefind"))
            try write("#!/bin/sh\n", to: $0.appendingPathComponent(".bin/pagefind"))
            return nil
        }, nil),
        (try package {
            try write("other", to: $0.appendingPathComponent("other/bin.cjs"))
            try FileManager.default.removeItem(at: $0.appendingPathComponent(".bin/pagefind"))
            try FileManager.default.createSymbolicLink(atPath: $0.appendingPathComponent(".bin/pagefind").path, withDestinationPath: "../other/bin.cjs")
            return nil
        }, nil),
        // Something other than a program of a package of Pagefind's next to it.
        (try package { _ in elsewhere + "/pagefind_extended" }, nil),
        (try package {
            let other = $0.appendingPathComponent("\(platform)/bin/other")
            try FileManager.default.copyItem(at: $0.appendingPathComponent("\(platform)/bin/pagefind_extended"), to: other)
            return other.path
        }, nil),
        (try package {
            let nested = $0.appendingPathComponent("pagefind/node_modules/\(platform)")
            try FileManager.default.createDirectory(at: nested.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: $0.appendingPathComponent(platform), to: nested)
            return nested.appendingPathComponent("bin/pagefind_extended").path
        }, nil),
        (String(try package().prefix { $0 != "\n" }), nil),
        // The file that a link leads to.
        (try package {
            let link = $0.appendingPathComponent("\(platform)/bin/pagefind_extended")
            let real = try tools(["real": program]) + "/real"
            try FileManager.default.removeItem(at: link)
            try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: real)
            return nil
        }, "real"),
        (try package {
            let directory = $0.appendingPathComponent("\(platform)/bin/pagefind_extended")
            try FileManager.default.removeItem(at: directory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return nil
        }, nil),
    ]
    for (answer, copiedIfSafe) in cases {
        let copied = copiesPagefind ? copiedIfSafe : nil
        try? FileManager.default.removeItem(at: log)
        let npx = "case \"$*\" in *' -c '*) echo asked >> '\(log.path)'; echo '\(answer)';; *) echo npx >> '\(log.path)';; esac"
        let fromNpx = try PagefindFromNpx(directory: directory([:]).appendingPathComponent("npx"))
        let search = try #require(Search(path: tools(["npx": npx]), fromNpx: fromNpx))
        let source = Search.program(of: answer)
        #expect((source != nil) == (copiedIfSafe != nil), "\(answer)")
        try search.index(site)
        if let source { try write("#!/bin/sh\n[ \"$1\" = --version ] && exit 0\necho changed >> '\(log.path)'\n", to: URL(fileURLWithPath: source)) }
        try search.index(site)
        let copy = fromNpx.path
        #expect(copy.map { URL(fileURLWithPath: $0).lastPathComponent } == copied, "\(answer)")
        if let copy { try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy) }
        try search.index(site)
        if copy != nil { #expect(try FileManager.default.contentsOfDirectory(atPath: try #require(fromNpx.directory).path).count == 2) }
        let runs = copy.map { ["asked", $0, $0, "asked", "changed"] } ?? (copiesPagefind ? ["asked"] : []) + ["npx", "npx", "npx"]
        // Foundation starts a program in '/private/var' as one in '/var', which leads there on macOS.
        func plain(_ line: String) -> String { line.hasPrefix("/private/var/") ? String(line.dropFirst("/private".count)) : line }
        #expect(try text(log).split(separator: "\n").map { plain(String($0)) } == runs.map(plain), "\(answer)")
    }
}

/// The copy is only used where nobody else can replace it or a directory above it. Others may write to a directory with the
/// sticky bit, as they cannot replace what is in it.
@Test(.enabled(if: copiesPagefind, "the temporary directory is not safe for a copy"))
func pagefindFromNpxOnlyWhereSafe() throws {
    let site = try directory(["index.html": ""])
    let log = try directory([:]).appendingPathComponent("runs")
    let answer = try pagefindPackage("echo copy >> '\(log.path)'")
    let npx = try tools(["npx": "case \"$*\" in *' -c '*) echo '\(answer)';; *) echo npx >> '\(log.path)';; esac"])
    var cases: [(under: String, parent: (URL) throws -> Void, runs: String)] = [
        ("", { _ in }, "copy"),
        ("", { try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: $0.path) }, "npx"),
        ("", { try FileManager.default.setAttributes([.posixPermissions: 0o775], ofItemAtPath: $0.path) }, "npx"),
        ("", { try FileManager.default.setAttributes([.posixPermissions: 0o1777], ofItemAtPath: $0.path) }, "copy"),
        // A name that starts with an accent, which makes one character of it and the slash before.
        ("\u{301}x", { try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: $0.path) }, "npx"),
    ]
    #if os(macOS)
    // Rules that the mode does not show.
    cases.append(("", { _ = try output(of: ["/bin/chmod", "+a", "everyone allow add_subdirectory,delete_child", $0.path], in: $0, log: .standardError) }, "npx"))
    cases.append(("", { _ = try output(of: ["/bin/chmod", "+a", "everyone deny delete", $0.path], in: $0, log: .standardError) }, "copy"))
    #endif
    for (index, (under, change, runs)) in cases.enumerated() {
        try? FileManager.default.removeItem(at: log)
        let parent = try directory([:])
        try FileManager.default.createDirectory(at: parent.appendingPathComponent(under), withIntermediateDirectories: true)
        let fromNpx = PagefindFromNpx(directory: parent.appendingPathComponent(under).appendingPathComponent("npx"))
        try change(parent)
        try #require(Search(path: npx, fromNpx: fromNpx)).index(site)
        #expect(try text(log) == runs + "\n", "\(index)")
    }
}

/// The copy is made where the path of its directory led when the preview started, and not through a link that somebody could
/// change since. It replaces nothing. The directory is made again if somebody removes it, but without npm's project in it, the
/// builds go through 'npx'.
@Test(.enabled(if: copiesPagefind, "the temporary directory is not safe for a copy"))
func pagefindFromNpxThroughALink() throws {
    let site = try directory(["index.html": ""])
    let log = try directory([:]).appendingPathComponent("runs")
    let answer = try pagefindPackage("echo copy >> '\(log.path)'")
    let npx = try tools(["npx": "case \"$*\" in *' -c '*) echo asked >> '\(log.path)'; echo '\(answer)';; *) echo npx >> '\(log.path)';; esac"])
    let real = try #require(realPath(directory([:]).path))
    let other = try directory(["npx/pagefind_extended": "other"])
    let link = try directory([:]).appendingPathComponent("link")
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: real)
    let fromNpx = PagefindFromNpx(directory: link.appendingPathComponent("npx"))
    let kept = URL(fileURLWithPath: real + "/npx/pagefind_extended")
    try write("kept", to: kept)
    let search = try #require(Search(path: npx, fromNpx: fromNpx))
    try search.index(site)
    #expect(try #require(fromNpx.path).hasPrefix(real + "/npx/"))

    // The link leads elsewhere now, and the copy is gone.
    try FileManager.default.removeItem(at: link)
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: other.path)
    try FileManager.default.removeItem(atPath: try #require(fromNpx.path))
    try search.index(site)
    #expect(try #require(fromNpx.path).hasPrefix(real + "/npx/"))
    #expect(try text(other.appendingPathComponent("npx/pagefind_extended")) == "other")
    #expect(try FileManager.default.contentsOfDirectory(atPath: other.appendingPathComponent("npx").path) == ["pagefind_extended"])
    #expect(try text(kept) == "kept")

    try FileManager.default.removeItem(atPath: real + "/npx")
    try search.index(site)
    // npm would look for its project in the directories above.
    try FileManager.default.removeItem(atPath: real + "/npx/node_modules")
    try write("", to: URL(fileURLWithPath: real + "/npx/node_modules"))
    try FileManager.default.removeItem(atPath: try #require(fromNpx.path))
    try search.index(site)
    // Nothing is made through a link in the place of the directory.
    let elsewhere = try directory([:])
    try FileManager.default.removeItem(atPath: real + "/npx")
    try FileManager.default.createSymbolicLink(atPath: real + "/npx", withDestinationPath: elsewhere.path)
    try search.index(site)
    #expect(try FileManager.default.contentsOfDirectory(atPath: elsewhere.path) == [])
    #expect(try text(log).split(separator: "\n") == ["asked", "copy", "asked", "copy", "asked", "copy", "npx", "npx"])
}

/// Where the workflow on GitHub says that the temporary directory is safe for a copy of Pagefind, 'dxd' copies it, so that a
/// mistake that keeps it from ever copying fails there.
@Test(.enabled(if: ProcessInfo.processInfo.environment["DOXIEDOCS_PAGEFIND_COPIES"] != nil))
func copiesPagefindWhereTheWorkflowSays() {
    #expect(copiesPagefind)
}

/// The question runs the Node that runs npm, and the launcher in the directory that npm puts first in `PATH`, where `npx`
/// installed the package. Not a `node` or a `pagefind` that somebody put in another directory of `PATH`.
@Test func whichPagefindRunsNpmsNode() throws {
    // A backslash in the path, which 'echo' could take for a tab.
    let installed = try directory([#"back\tslash/node"#: "#!/bin/sh\necho planted\n", #"back\tslash/pagefind"#: "#!/bin/sh\n"])
        .appendingPathComponent(#"back\tslash"#).path
    for name in ["node", "pagefind"] { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: installed + "/" + name) }
    let planted = try tools(["node": "echo planted", "pagefind": "true"])
    let npms = try tools(["node": "echo \"npm's node\""])
    func ask(node: String?, first: String = installed) throws -> (String, Int32) {
        try askWhichPagefind(path: [first, planted, "/usr/bin", "/bin"].joined(separator: ":"), node: node)
    }
    #expect(try ask(node: npms + "/node") == ("\(installed)/pagefind\nnpm's node\n", 0))
    // The package has no launcher where 'npx' installed it.
    #expect(try ask(node: npms + "/node", first: directory([:]).path) == ("", 1))
    #expect(try ask(node: "node").1 != 0)
    #expect(try ask(node: nil).1 != 0)
}

/// The question checks Pagefind's launcher and package with the Node that runs npm, before it loads any of their code.
@Test(.enabled(if: node != nil, "Node is not installed"))
func whichPagefindChecksBeforeItLoads() throws {
    let loaded = try directory([:]).appendingPathComponent("loaded")
    func ask(_ change: (URL) throws -> Void) throws -> (launcher: String, answer: String, status: Int32) {
        let launcher = String(try pagefindPackage("").prefix { $0 != "\n" })
        let modules = URL(fileURLWithPath: launcher).deletingLastPathComponent().deletingLastPathComponent()
        try write("""
            import fs from "fs";
            fs.writeFileSync("\(loaded.path)", "loaded");
            export function resolveBinaryPath(names) { return "chosen " + names.join(" "); }
            """, to: modules.appendingPathComponent("pagefind/lib/resolveBinary.js"))
        try change(modules)
        let (answer, status) = try askWhichPagefind(path: modules.appendingPathComponent(".bin").path + ":/usr/bin:/bin", node: node)
        return (launcher, answer, status)
    }
    let asked = try ask { _ in }
    #expect(asked.answer == asked.launcher + "\nchosen pagefind_extended pagefind\n" && asked.status == 0)
    let changes: [(URL) throws -> Void] = [
        { try write(#"{"name": "pagefind", "version": "1.5.0", "type": "module"}"#, to: $0.appendingPathComponent("pagefind/package.json")) },
        { try write(#"{"name": "other", "version": "1.6.0", "type": "module"}"#, to: $0.appendingPathComponent("pagefind/package.json")) },
        {
            try FileManager.default.removeItem(at: $0.appendingPathComponent(".bin/pagefind"))
            try write("#!/bin/sh\n", to: $0.appendingPathComponent(".bin/pagefind"))
        },
        {
            try write("other", to: $0.appendingPathComponent("other/lib/runner/bin.cjs"))
            try FileManager.default.removeItem(at: $0.appendingPathComponent(".bin/pagefind"))
            try FileManager.default.createSymbolicLink(atPath: $0.appendingPathComponent(".bin/pagefind").path, withDestinationPath: "../other/lib/runner/bin.cjs")
        },
    ]
    for (index, change) in changes.enumerated() {
        try? FileManager.default.removeItem(at: loaded)
        #expect(try ask(change).status != 0, "\(index)")
        #expect(!FileManager.default.fileExists(atPath: loaded.path), "\(index)")
    }
}

/// Runs the question to `npx` with `PATH` and the Node that runs npm.
private func askWhichPagefind(path: String, node: String?) throws -> (String, Int32) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", Search.whichPagefind]
    process.environment = ["PATH": path].merging(node.map { ["npm_node_execpath": $0] } ?? [:]) { $1 }
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    let answer = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (String(decoding: answer, as: UTF8.self), process.terminationStatus)
}

private let node = executable("node")?.path

/// The copy is of the file that was checked, and never of a link that is there by now.
@Test func pagefindCopy() throws {
    let files = try directory(["program": "#!/bin/sh\n", "other": "other"])
    let program = files.appendingPathComponent("program").path
    let pipe = files.appendingPathComponent("pipe").path
    #expect(mkfifo(pipe, 0o700) == 0)
    for path in [program, pipe] { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) }
    try FileManager.default.createSymbolicLink(atPath: files.appendingPathComponent("link").path, withDestinationPath: program)
    let copy = files.appendingPathComponent("copy").path
    #expect(Search.copy(program, to: copy))
    #expect(try text(URL(fileURLWithPath: copy)) == "#!/bin/sh\n")
    #expect(try FileManager.default.attributesOfItem(atPath: copy)[.posixPermissions] as? Int == 0o700)
    // A link, a file that does not run, a directory, a pipe, and a copy that is there already.
    for (source, target) in [("link", "a"), ("other", "b"), (".", "c"), ("pipe", "d"), ("program", "copy")] {
        #expect(!Search.copy(files.appendingPathComponent(source).path, to: files.appendingPathComponent(target).path), "\(source)")
    }
    #expect(Set(try FileManager.default.contentsOfDirectory(atPath: files.path)) == ["program", "other", "pipe", "link", "copy"])
    #expect(try text(URL(fileURLWithPath: copy)) == "#!/bin/sh\n")

    #if os(macOS)
    // macOS would check it when it runs, but not the copy.
    let mark = "0081;00000000;Test;"
    #expect(setxattr(program, "com.apple.quarantine", mark, mark.utf8.count, 0, 0) == 0)
    #expect(!Search.copy(program, to: files.appendingPathComponent("marked").path))
    #endif
}

/// If neither the question nor 'npx' worked, perhaps for want of a network, 'npx' is asked again at the next build.
@Test(.enabled(if: copiesPagefind, "the temporary directory is not safe for a copy"))
func pagefindFromNpxAfterAFailure() throws {
    let site = try directory(["index.html": ""])
    let log = try directory([:]).appendingPathComponent("runs")
    let works = log.deletingLastPathComponent().appendingPathComponent("works")
    let answer = try pagefindPackage("echo copy >> '\(log.path)'")
    let npx = """
        [ -f '\(works.path)' ] || { echo failed >> '\(log.path)'; exit 1; }
        case "$*" in *' -c '*) echo asked >> '\(log.path)'; echo '\(answer)';; *) echo npx >> '\(log.path)';; esac
        """
    let search = try #require(Search(path: tools(["npx": npx]), fromNpx: PagefindFromNpx(directory: directory([:]).appendingPathComponent("npx"))))
    #expect(throws: (any Error).self) { try search.index(site) }
    try write("", to: works)
    try search.index(site)
    #expect(try text(log).split(separator: "\n") == ["failed", "failed", "asked", "copy"])
}

/// The question only looks in npm's cache, where Pagefind is not before 'npx' first gets it. Then it is asked once more. If it
/// fails again, the builds go through 'npx'.
@Test(.enabled(if: copiesPagefind, "the temporary directory is not safe for a copy"))
func pagefindFromNpxOnceItIsCached() throws {
    let site = try directory(["index.html": ""])
    for (cached, runs) in [
        ("[ -f CACHED ]", ["not cached", "npx", "asked", "copy", "copy"]),
        ("false", ["not cached", "npx", "not cached", "npx", "npx"]),
    ] {
        let log = try directory([:]).appendingPathComponent("runs")
        let marker = log.deletingLastPathComponent().appendingPathComponent("cached").path
        let answer = try pagefindPackage("echo copy >> '\(log.path)'")
        let npx = """
            case "$*" in
            *' -c '*) \(cached.replacingOccurrences(of: "CACHED", with: "'\(marker)'")) || { echo 'not cached' >> '\(log.path)'; exit 1; }
                echo asked >> '\(log.path)'; echo '\(answer)';;
            *) echo npx >> '\(log.path)'; touch '\(marker)';;
            esac
            """
        let search = try #require(Search(path: tools(["npx": npx]), fromNpx: PagefindFromNpx(directory: directory([:]).appendingPathComponent("npx"))))
        for _ in 0..<3 { try search.index(site) }
        #expect(try text(log).split(separator: "\n") == runs.map { Substring($0) }, "\(cached)")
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
