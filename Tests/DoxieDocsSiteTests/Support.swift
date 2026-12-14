@testable import DoxieDocsSite
import Foundation
import Testing

/// Contains the temporary directories of this run, and is gone at its end.
private let temporary: URL = {
    atexit { try? FileManager.default.removeItem(at: temporary) }
    return FileManager.default.temporaryDirectory.appendingPathComponent("DoxieDocsTests-\(UUID().uuidString)")
}()

/// Writes `files` to a fresh temporary directory.
func directory(_ files: [String: String]) throws -> URL {
    let root = temporary.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    // Only this user may change them, whatever the umask, as 'dxd' checks that for its copy of Pagefind.
    for directory in [temporary, root] { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path) }
    for (path, text) in files { try write(text, to: root.appendingPathComponent(path)) }
    return root
}

/// Whether `dxd` copies Pagefind in the temporary directories of this run: not where others could replace a directory above
/// them, as with some values of `TMPDIR`. They are safe on CI, which then fails if `dxd` never copies it.
let copiesPagefind: Bool = {
    if ProcessInfo.processInfo.environment["CI"] == "true" { return true }
    guard let root = try? directory([:]), let path = realPath(root.path) else { return false }
    return Search.isSafe(path)
}()

/// A directory of shell scripts, as a value for `PATH`.
func tools(_ scripts: [String: String]) throws -> String {
    let directory = try directory(scripts.mapValues { "#!/bin/sh\n" + $0 })
    for name in scripts.keys { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.appendingPathComponent(name).path) }
    return directory.path
}

/// Pagefind's package for this system.
#if os(macOS) && arch(arm64)
let pagefindPlatform = "@pagefind/darwin-arm64"
#elseif os(macOS)
let pagefindPlatform = "@pagefind/darwin-x64"
#elseif arch(arm64)
let pagefindPlatform = "@pagefind/linux-arm64"
#else
let pagefindPlatform = "@pagefind/linux-x64"
#endif

/// Pagefind as `npx` installs it, whose program in `platform` runs `script`, or `onVersion` for `--version`. Returns the answer
/// to ``Search/whichPagefind``: where the launcher is, then the program.
func pagefindPackage(
    _ script: String, version: String = "1.6.0", platform: String = pagefindPlatform, shell: String = "/bin/sh",
    onVersion: String = "exit 0"
) throws -> String {
    let modules = try directory([
        "node_modules/pagefind/package.json": #"{"name": "pagefind", "version": "\#(version)", "type": "module"}"#,
        "node_modules/pagefind/lib/runner/bin.cjs": "launcher",
        "node_modules/\(platform)/package.json": #"{"name": "\#(platform)", "version": "\#(version)"}"#,
        "node_modules/\(platform)/bin/pagefind_extended": "#!\(shell)\n[ \"$1\" = --version ] && { \(onVersion); }\n" + script,
    ]).appendingPathComponent("node_modules")
    let program = modules.appendingPathComponent("\(platform)/bin/pagefind_extended").path
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program)
    try FileManager.default.createDirectory(at: modules.appendingPathComponent(".bin"), withIntermediateDirectories: true)
    let launcher = modules.appendingPathComponent(".bin/pagefind")
    try FileManager.default.createSymbolicLink(atPath: launcher.path, withDestinationPath: "../pagefind/lib/runner/bin.cjs")
    return launcher.path + "\n" + program
}

func write(_ text: String, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
}

func text(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

/// Whether the file system tells apart names that differ only in how their letters are encoded, as Linux's do. To `String`, they
/// are the same.
let tellsEncodingsApart: Bool = {
    // Not as keys of a dictionary, which would be the same.
    guard let directory = try? directory([:]),
          (try? write("composed", to: directory.appendingPathComponent("caf\u{E9}"))) != nil,
          (try? write("decomposed", to: directory.appendingPathComponent("cafe\u{301}"))) != nil else { return false }
    return (try? FileManager.default.contentsOfDirectory(atPath: directory.path).count) == 2
}()

/// The files below `directory`, relative to it. Includes hidden files.
func files(in directory: URL) throws -> Set<String> {
    let paths = try FileManager.default.subpathsOfDirectory(atPath: directory.path)
    return Set(paths.filter {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path, isDirectory: &isDirectory) && !isDirectory.boolValue
    })
}

/// Follows all links of a site like a browser does, and returns the broken ones.
///
/// This deliberately uses nothing from `DoxieDocsSite`, which would only confirm its own mistakes.
func brokenLinks(in site: URL) throws -> [String] {
    let files = try files(in: site)
    var pages: [String: String] = [:]
    for file in files where file.hasSuffix(".html") { pages[file] = try text(site.appendingPathComponent(file)) }
    func unescape(_ text: Substring) -> String {
        [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")].reduce(String(text)) { $0.replacing($1.0, with: $1.1) }
    }
    let ids = pages.mapValues { Set($0.matches(of: /\sid="([^"]*)"/).map { unescape($0.1) }) }

    var broken: [String] = []
    for (file, html) in pages {
        for (_, duplicates) in Dictionary(grouping: html.matches(of: /\sid="([^"]*)"/).map(\.1), by: { $0 }) where duplicates.count > 1 {
            broken.append("\(file): repeated ID \(duplicates[0])")
        }
        // A subdirectory, as on a GitHub project page. The 404 page appears at any address.
        var base = URLComponents(string: "https://example.org/project/")!
        base.path += file == "404.html" ? "some/other/address" : file
        let links = html.matches(of: /\s(?:href|src|poster)="([^"]*)"/).map { unescape($0.1) }
            + html.matches(of: /\ssrcset="([^"]*)"/).flatMap { $0.1.split(separator: ", ").map { unescape($0.prefix { $0 != " " }) } }
        for link in links {
            if link.hasPrefix("#") {
                if ids[file]?.contains(String(link.dropFirst()).removingPercentEncoding!) != true { broken.append("\(file): \(link) leads to a missing heading") }
                continue
            }
            guard let url = URL(string: link, relativeTo: base.url!)?.absoluteURL else {
                broken.append("\(file): invalid \(link)")
                continue
            }
            if url.host != "example.org" { continue }
            let path = URLComponents(url: url, resolvingAgainstBaseURL: true)!.path
            guard path.hasPrefix("/project/") else {
                broken.append("\(file): \(link) leaves the site")
                continue
            }
            var target = String(path.dropFirst("/project/".count))
            if target.isEmpty || target.hasSuffix("/") { target += "index.html" }
            if !files.contains(target) {
                broken.append("\(file): \(link) leads to the missing \(target)")
            } else if let fragment = url.fragment(percentEncoded: false), ids[target]?.contains(fragment) != true {
                broken.append("\(file): \(link) leads to a missing heading")
            }
        }
    }
    return broken.sorted()
}
