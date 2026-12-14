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
            // It may need what only 'npx' gives it, such as Node. If Pagefind works through 'npx', the builds go through it from
            // now on. Otherwise Pagefind itself failed.
            try run(command + options, in: site, log: log)
            fromNpx?.path = nil
        }
    }

    /// Pagefind where `npx` put it, which `npx` tells once, as it takes a second or so to start each time. Again only if that
    /// file is gone. If `npx` does not tell, the builds go through it.
    private func pagefindFromNpx(log: FileHandle) -> String? {
        guard let npx, let fromNpx else { return nil }
        if let path = fromNpx.path, let program = Self.pagefind(at: path) { return program }
        guard fromNpx.path != nil || !fromNpx.asked else { return nil }
        fromNpx.asked = true
        // npm puts the 'node_modules/.bin' of each directory above this one in 'PATH', and would look for its shell there too.
        // Its own directory for Pagefind comes first.
        let question = [
            npx, "--yes", "--loglevel=error", "--script-shell=/bin/sh", "--package=pagefind@\(Self.version)", "-c", "command -v pagefind",
        ]
        let answer = (try? output(of: question, in: fromNpx.directory, log: log))?.split(whereSeparator: \.isNewline).last.map(String.init)
        let program = answer.flatMap(Self.pagefind)
        fromNpx.path = program == nil ? nil : answer
        return program
    }

    /// The file that `path` leads to, if `path` is the program of Pagefind in a package of the right version, as `npx` installs
    /// it, and nobody but this user or the system can change it.
    ///
    /// The file and not `path`, which could lead elsewhere by the time it runs.
    static func pagefind(at path: String) -> String? {
        let link = URL(fileURLWithPath: path)
        let bin = link.deletingLastPathComponent()
        let modules = bin.deletingLastPathComponent()
        guard path.hasPrefix("/"), link.lastPathComponent == "pagefind", bin.lastPathComponent == ".bin",
            modules.lastPathComponent == "node_modules",
            let package = realPath(modules.appendingPathComponent("pagefind").path), let program = realPath(path),
            program.hasPrefix(package + "/"), FileManager.default.isExecutableFile(atPath: program),
            isSafe(program), isSafe(package + "/package.json"),
            let data = FileManager.default.contents(atPath: package + "/package.json"),
            let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return fields["name"] as? String == "pagefind" && fields["version"] as? String == version ? program : nil
    }

    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Whether only this user or the system can change the file at the real path `path`, or replace it or a directory above
    /// it. Others may write to a directory with the sticky bit, such as `/tmp`, as they cannot replace what is in it.
    private static func isSafe(_ path: String) -> Bool {
        var path = path
        var isFile = true
        while true {
            var info = stat()
            guard lstat(path, &info) == 0, info.st_uid == getuid() || info.st_uid == 0,
                info.st_mode & 0o022 == 0 || (!isFile && info.st_mode & 0o1000 != 0)
            else { return false }
            guard path != "/", let slash = path.lastIndex(of: "/") else { return path == "/" }
            path = slash == path.startIndex ? "/" : String(path[..<slash])
            isFile = false
        }
    }
}

/// Where `npx` put Pagefind, which `dxd serve` keeps from one build to the next.
final class PagefindFromNpx {
    /// A directory of its own to ask `npx` in, which only this user can write to.
    ///
    /// npm reads the settings of the project that it runs in, which is the first directory upwards with `package.json` or
    /// `node_modules`. An empty `node_modules` here makes this the project, so that npm does not read settings that somebody
    /// else put in a directory above, as in `/tmp`.
    let directory: URL
    fileprivate var path: String?
    fileprivate var asked = false

    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("node_modules"), withIntermediateDirectories: true)
        self.directory = directory
    }
}
