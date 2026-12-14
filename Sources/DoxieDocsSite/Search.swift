import DoxieDocsCore
import Foundation

/// Makes a site searchable with [Pagefind](https://pagefind.app). The search runs in the browser and needs no server.
struct Search {
    /// The version to get through `npx`. Newer ones could change what the script of the site relies on.
    private static let version = "1.6.0"

    private let command: [String]
    /// `npx`, if Pagefind comes through it.
    private let npx: String?
    private let fromNpx: PagefindFromNpx?

    /// - Parameters:
    ///   - path: The directories to look in, as in the environment variable `PATH`.
    ///   - fromNpx: Where `npx` put Pagefind, which `dxd serve` keeps from one build to the next.
    /// - Returns: `nil` if neither `pagefind` nor `npx` is installed.
    init?(path: String? = ProcessInfo.processInfo.environment["PATH"], fromNpx: PagefindFromNpx? = nil) {
        self.fromNpx = fromNpx
        // Absolute, because the program runs in the directory of the site.
        if let pagefind = executable("pagefind", path: path) {
            command = [pagefind.path]
            npx = nil
        } else if let npx = executable("npx", path: path) {
            command = [npx.path, "--yes", "--loglevel=error", "pagefind@\(Self.version)"]
            self.npx = npx.path
        } else {
            return nil
        }
    }

    /// Writes the index to the directory `pagefind` of the site.
    func index(_ site: URL, log: FileHandle = .standardError) throws {
        let options = ["--quiet", "--site", "."]
        guard let pagefind = pagefindFromNpx(log: log) else { return try run(command + options, in: site, log: log) }
        do {
            try run([pagefind] + options, in: site, log: log)
        } catch {
            // If Pagefind works through 'npx' but not alone, the builds go through 'npx' from now on. Otherwise Pagefind itself
            // failed.
            try run(command + options, in: site, log: log)
            fromNpx?.path = nil
        }
    }

    /// A copy of the program that `npx` runs as Pagefind, as `npx` takes a second or so to start each time. `npx` tells once
    /// where it put Pagefind, and again only if the copy is gone. If `npx` does not tell, the builds go through it.
    ///
    /// The copy is in a directory that only this user can change. Until it is made, it is the file that `npx` would run.
    private func pagefindFromNpx(log: FileHandle) -> String? {
        guard let npx, let fromNpx else { return nil }
        if let path = fromNpx.path, FileManager.default.isExecutableFile(atPath: path) { return path }
        guard fromNpx.path != nil || !fromNpx.asked else { return nil }
        fromNpx.asked = true
        fromNpx.path = nil
        // npm puts the 'node_modules/.bin' of each directory above this one in 'PATH', and would look for its shell there too.
        // Its own directory for Pagefind comes first.
        let question = [
            npx, "--yes", "--loglevel=error", "--script-shell=/bin/sh", "--package=pagefind@\(Self.version)", "-c", "command -v pagefind",
        ]
        let answer = (try? output(of: question, in: fromNpx.directory, log: log))?.split(whereSeparator: \.isNewline).last.map(String.init)
        guard let program = answer.flatMap({ Self.program(of: $0) }) else { return nil }
        let copy = fromNpx.directory.appendingPathComponent(URL(fileURLWithPath: program).lastPathComponent)
        try? FileManager.default.removeItem(at: copy)
        guard (try? FileManager.default.copyItem(atPath: program, toPath: copy.path)) != nil else { return nil }
        fromNpx.path = copy.path
        return copy.path
    }

    /// The program that Pagefind's launcher at `path` runs, if `path` is the launcher of Pagefind in `node_modules/.bin`, as
    /// `npx` installs it: the one for this system in the package `@pagefind/<system>-<processor>` next to Pagefind's.
    static func program(of path: String, environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        #if os(macOS)
        let system = "darwin"
        #elseif os(Linux)
        let system = "linux"
        #else
        return nil
        #endif
        #if arch(arm64)
        let processor = "arm64"
        #elseif arch(x86_64)
        let processor = "x64"
        #else
        return nil
        #endif
        // The launcher would run another program.
        if ["PAGEFIND_EXTENDED_BINARY_PATH", "PAGEFIND_BINARY_PATH", "npm_config_arch"].contains(where: { environment[$0] != nil }) {
            return nil
        }
        let link = URL(fileURLWithPath: path)
        let bin = link.deletingLastPathComponent()
        let modules = bin.deletingLastPathComponent()
        let platform = modules.appendingPathComponent("@pagefind/\(system)-\(processor)")
        guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path), link.lastPathComponent == "pagefind",
            bin.lastPathComponent == ".bin", modules.lastPathComponent == "node_modules",
            isPackage(modules.appendingPathComponent("pagefind"), named: "pagefind"),
            isPackage(platform, named: "@pagefind/\(system)-\(processor)")
        else { return nil }
        // The launcher's order.
        return ["pagefind_extended", "pagefind"].map { platform.appendingPathComponent("bin/\($0)").path }.first {
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0, isDirectory: &isDirectory) && !isDirectory.boolValue
                && FileManager.default.isExecutableFile(atPath: $0)
        }
    }

    /// Whether `directory` holds the package `name` in the version that `dxd` gets.
    private static func isPackage(_ directory: URL, named name: String) -> Bool {
        guard let data = FileManager.default.contents(atPath: directory.appendingPathComponent("package.json").path),
            let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        return fields["name"] as? String == name && fields["version"] as? String == version
    }
}

/// Where `npx` put Pagefind, which `dxd serve` keeps from one build to the next.
final class PagefindFromNpx {
    /// A directory of its own to ask `npx` in, and for the copy of Pagefind, which only this user can write to.
    ///
    /// npm reads the settings of the project that it runs in, which is the first directory upwards with `package.json` or
    /// `node_modules`. An empty `node_modules` here makes this the project, so that npm does not read settings that somebody
    /// else put in a directory above, as in `/tmp`.
    let directory: URL
    /// The copy of Pagefind.
    fileprivate(set) var path: String?
    fileprivate var asked = false

    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("node_modules"), withIntermediateDirectories: true)
        self.directory = directory
    }
}
