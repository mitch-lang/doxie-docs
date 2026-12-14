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
    private let environment: [String: String]

    /// - Parameters:
    ///   - path: The directories to look in, as in the environment variable `PATH`.
    ///   - fromNpx: Where `npx` put Pagefind, which `dxd serve` keeps from one build to the next.
    ///   - environment: What Pagefind's launcher would see.
    /// - Returns: `nil` if neither `pagefind` nor `npx` is installed.
    init?(
        path: String? = ProcessInfo.processInfo.environment["PATH"], fromNpx: PagefindFromNpx? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.fromNpx = fromNpx
        self.environment = environment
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
        guard let pagefind = pagefindFromNpx(log: log) else {
            do {
                return try run(command + options, in: site, log: log)
            } catch {
                // 'npx' may not have been able to get Pagefind, as for the question. Then it is asked again next time.
                if fromNpx?.path == nil { fromNpx?.asked = false }
                throw error
            }
        }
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
    /// The copy is in a directory that only this user can change, and nobody else can replace. Until it is made, it is the
    /// file that `npx` would run.
    private func pagefindFromNpx(log: FileHandle) -> String? {
        guard let npx, let fromNpx else { return nil }
        // Again, if somebody removed it.
        try? fromNpx.create()
        // The path that was checked, and not one that leads there now.
        guard let path = Self.safePath(fromNpx.directory.path) else { return nil }
        let directory = URL(fileURLWithPath: path)
        if let path = fromNpx.path, path.hasPrefix(directory.path + "/"), FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        guard fromNpx.path != nil || !fromNpx.asked else { return nil }
        fromNpx.asked = true
        fromNpx.path = nil
        // npm puts the 'node_modules/.bin' of each directory above this one in 'PATH', and would look for its shell there too.
        // Its own directory for Pagefind comes first.
        let question = [
            npx, "--yes", "--loglevel=error", "--script-shell=/bin/sh", "--package=pagefind@\(Self.version)", "-c", "command -v pagefind",
        ]
        let answer = (try? output(of: question, in: directory, log: log))?.split(whereSeparator: \.isNewline).last.map(String.init)
        guard let program = answer.flatMap({ Self.program(of: $0, environment: environment) }) else { return nil }
        let copy = directory.appendingPathComponent(URL(fileURLWithPath: program).lastPathComponent)
        try? FileManager.default.removeItem(at: copy)
        guard (try? FileManager.default.copyItem(atPath: program, toPath: copy.path)) != nil else { return nil }
        fromNpx.path = copy.path
        return copy.path
    }

    /// Pagefind's packages for the system that `dxd` runs on, in the order to look for them. npm installs the one for Node's
    /// processor, which on a Mac with Apple silicon can also be Intel's.
    #if os(macOS) && arch(arm64)
    private static let platforms = ["darwin-arm64", "darwin-x64"]
    #elseif os(macOS) && arch(x86_64)
    private static let platforms = ["darwin-x64"]
    #elseif os(Linux) && arch(arm64)
    private static let platforms = ["linux-arm64"]
    #elseif os(Linux) && arch(x86_64)
    private static let platforms = ["linux-x64"]
    #else
    private static let platforms: [String] = []
    #endif

    /// The program that Pagefind's launcher at `path` runs, if `path` is the launcher of Pagefind in `node_modules/.bin`, as
    /// `npx` installs it: the one in the package `@pagefind/<system>-<processor>` next to Pagefind's. The file itself, as a link
    /// could lead elsewhere later.
    static func program(of path: String, environment: [String: String]) -> String? {
        // The launcher would run another program.
        if ["PAGEFIND_EXTENDED_BINARY_PATH", "PAGEFIND_BINARY_PATH", "npm_config_arch"].contains(where: { environment[$0] != nil }) {
            return nil
        }
        let link = URL(fileURLWithPath: path)
        let bin = link.deletingLastPathComponent()
        let modules = bin.deletingLastPathComponent()
        guard path.hasPrefix("/"), link.lastPathComponent == "pagefind", bin.lastPathComponent == ".bin",
            modules.lastPathComponent == "node_modules",
            isPackage(modules.appendingPathComponent("pagefind"), named: "pagefind"),
            // Pagefind's own launcher, and not something else that runs in its place.
            let launcher = realPath(path), launcher == realPath(modules.appendingPathComponent("pagefind/lib/runner/bin.cjs").path),
            let platform = platforms.map({ modules.appendingPathComponent("@pagefind/\($0)") }).first(where: {
                isPackage($0, named: "@pagefind/\($0.lastPathComponent)")
            }),
            // The launcher's order.
            let program = ["pagefind_extended", "pagefind"].map({ platform.appendingPathComponent("bin/\($0)").path }).first(where: {
                FileManager.default.fileExists(atPath: $0)
            }),
            let file = realPath(program)
        else { return nil }
        let type = (try? FileManager.default.attributesOfItem(atPath: file))?[.type] as? FileAttributeType
        return type == .typeRegular && FileManager.default.isExecutableFile(atPath: file) ? file : nil
    }

    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// The real path of `path`, without links, if nobody but this user or the system can change what is there, or replace it
    /// or a directory above it. Others may write to a directory with the sticky bit, such as `/tmp`, as they cannot replace
    /// what is in it.
    static func safePath(_ path: String) -> String? {
        guard let real = realPath(path) else { return nil }
        var path = real
        var isLast = true
        while true {
            var info = stat()
            guard lstat(path, &info) == 0, info.st_uid == getuid() || info.st_uid == 0,
                info.st_mode & 0o022 == 0 || (!isLast && info.st_mode & 0o1000 != 0), !mayHaveRulesThatAllow(path)
            else { return nil }
            guard path != "/", let slash = path.lastIndex(of: "/") else { return path == "/" ? real : nil }
            path = slash == path.startIndex ? "/" : String(path[..<slash])
            isLast = false
        }
    }

    /// Whether macOS's access rules for `path` allow anybody anything, which its mode does not show, or cannot be read. Linux
    /// shows its rules in the mode.
    private static func mayHaveRulesThatAllow(_ path: String) -> Bool {
        #if canImport(Darwin)
        // Only 'ENOENT' says that there are none.
        guard let rules = acl_get_link_np(path, ACL_TYPE_EXTENDED) else { return errno != ENOENT }
        defer { acl_free(UnsafeMutableRawPointer(rules)) }
        var entry: acl_entry_t?
        var which = ACL_FIRST_ENTRY.rawValue
        while acl_get_entry(rules, which, &entry) == 0 {
            var tag = ACL_UNDEFINED_TAG
            if acl_get_tag_type(entry, &tag) == 0, tag == ACL_EXTENDED_ALLOW { return true }
            which = ACL_NEXT_ENTRY.rawValue
        }
        #endif
        return false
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
    fileprivate(set) var asked = false

    init(directory: URL) throws {
        self.directory = directory
        try create()
    }

    /// Creates the directory, unless it is there.
    func create() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("node_modules"), withIntermediateDirectories: true)
    }
}
