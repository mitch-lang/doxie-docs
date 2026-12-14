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
        guard let pagefind = pagefindFromNpx() else {
            do {
                try run(command + options, in: site, log: log)
            } catch {
                // 'npx' may not have been able to get Pagefind, as without a network. Then it is asked again next time.
                fromNpx?.npxFailed()
                throw error
            }
            fromNpx?.npxWorked()
            return
        }
        do {
            try run([pagefind] + options, in: site, directly: true, log: log)
        } catch is CommandDidNotRun {
            // The copy no longer starts, though it did when it was made. The builds go through 'npx' from now on. A copy that
            // runs and fails, or that somebody stops, is Pagefind failing, which 'npx' would repeat.
            fromNpx?.cannotCopy()
            try run(command + options, in: site, log: log)
        }
    }

    /// A copy of the program that `npx` runs as Pagefind, as `npx` takes a second or so to start each time. `npx` tells once
    /// where it put Pagefind, and again only if the copy is gone. If `npx` does not tell, the builds go through it.
    ///
    /// The copy is in a directory that only this user can change, and nobody else can replace. Until it is made, it is the
    /// file that `npx` would run.
    private func pagefindFromNpx() -> String? {
        guard let npx, let fromNpx, fromNpx.copies, fromNpx.isReady(), let directory = fromNpx.directory else { return nil }
        if let path = fromNpx.path, FileManager.default.isExecutableFile(atPath: path) { return path }
        guard fromNpx.path != nil || !fromNpx.asked else { return nil }
        fromNpx.asked = true
        // Gone, or no longer a program: nothing is left of it.
        fromNpx.retire()
        // npm puts the 'node_modules/.bin' of each directory above this one in 'PATH', and would look for its shell there too.
        // Its own directory for Pagefind comes first. It would also look in the directories above for a workspace, and fail at
        // a broken one. Only in npm's cache: without a network, npm would wait as long again for the build through 'npx',
        // which gets Pagefind.
        let question = [
            npx, "--yes", "--offline", "--loglevel=error", "--workspaces=false", "--script-shell=/bin/sh",
            "--package=pagefind@\(Self.version)", "-c", Self.whichPagefind,
        ]
        // Its messages are of no use, as the builds go through 'npx' if it fails.
        guard let answer = try? output(of: question, in: directory, log: .nullDevice) else {
            fromNpx.failedQuestions += 1
            return nil
        }
        fromNpx.failedQuestions = 0
        guard let program = Self.program(of: answer) else { return nil }
        // A new directory for each copy, so that it replaces nothing.
        let place = directory.appendingPathComponent(UUID().uuidString)
        guard mkdir(place.path, 0o700) == 0 else { return nil }
        let copy = place.appendingPathComponent(URL(fileURLWithPath: program).lastPathComponent)
        guard Self.copy(program, to: copy.path) else {
            try? FileManager.default.removeItem(at: place)
            return nil
        }
        // Whether it runs here at all, as programs may not run in some directories, and macOS may stop a program as it starts.
        // If not, the builds go through 'npx' from now on.
        fromNpx.path = copy.path
        guard (try? run([copy.path, "--version"], in: directory, directly: true, log: .nullDevice)) != nil else {
            fromNpx.cannotCopy()
            return nil
        }
        return copy.path
    }

    /// Asks Pagefind's launcher, where `npx` runs it, which program it would run: it depends on settings of npm and on the
    /// processor of Node, which on a Mac with Apple silicon can also be Intel's. Writes where the launcher is, then the program.
    ///
    /// npm puts the `node_modules/.bin` of each directory above in `PATH`, where somebody else could put a `node` or a
    /// `pagefind`. So it runs the Node that runs npm, and the launcher in the directory that `npx` installed the package in,
    /// which npm puts first. Before it loads any of Pagefind's code, that Node checks that the launcher is Pagefind's own,
    /// in the version that `dxd` gets.
    static let whichPagefind = #"""
        case "$npm_node_execpath" in /*) ;; *) exit 1;; esac; p="${PATH%%:*}/pagefind"; case "$p" in /*) ;; *) exit 1;; esac; [ -e "$p" ] && printf '%s\n' "$p" && "$npm_node_execpath" -e 'const fs = require("fs"), path = require("path"); const pagefind = path.join(path.dirname(path.dirname(process.argv[1])), "pagefind"); const manifest = JSON.parse(fs.readFileSync(path.join(pagefind, "package.json"), "utf8")); if (manifest.name !== "pagefind" || manifest.version !== process.argv[2] || fs.realpathSync(process.argv[1]) !== fs.realpathSync(path.join(pagefind, "lib/runner/bin.cjs"))) process.exit(1); import(require("url").pathToFileURL(path.join(pagefind, "lib/resolveBinary.js"))).then(m => console.log(m.resolveBinaryPath(["pagefind_extended", "pagefind"])))' "$p" \#(version)
        """#

    /// The program that Pagefind's launcher runs, from the answer to ``whichPagefind``: if the launcher is the one of Pagefind
    /// in `node_modules/.bin`, as `npx` installs it, and the program is in a package `@pagefind/<system>-<processor>` next to
    /// Pagefind's. The file itself, as a link could lead elsewhere later.
    static func program(of answer: String) -> String? {
        let lines = answer.split(whereSeparator: \.isNewline).suffix(2).map(String.init)
        guard lines.count == 2, lines.allSatisfy({ $0.hasPrefix("/") }) else { return nil }
        let link = URL(fileURLWithPath: lines[0])
        let bin = link.deletingLastPathComponent()
        let modules = bin.deletingLastPathComponent()
        let chosen = URL(fileURLWithPath: lines[1])
        let platform = chosen.deletingLastPathComponent().deletingLastPathComponent()
        guard link.lastPathComponent == "pagefind", bin.lastPathComponent == ".bin", modules.lastPathComponent == "node_modules",
            isPackage(modules.appendingPathComponent("pagefind"), named: "pagefind"),
            // Pagefind's own launcher, and not something else that runs in its place.
            let launcher = realPath(link.path), launcher == realPath(modules.appendingPathComponent("pagefind/lib/runner/bin.cjs").path),
            // One of Pagefind's programs, in a package of Pagefind's for a system, next to Pagefind's.
            ["pagefind_extended", "pagefind"].contains(chosen.lastPathComponent), chosen.deletingLastPathComponent().lastPathComponent == "bin",
            platform.deletingLastPathComponent().lastPathComponent == "@pagefind",
            let place = realPath(platform.deletingLastPathComponent().deletingLastPathComponent().path), place == realPath(modules.path),
            isPackage(platform, named: "@pagefind/\(platform.lastPathComponent)"),
            let file = realPath(chosen.path)
        else { return nil }
        let type = (try? FileManager.default.attributesOfItem(atPath: file))?[.type] as? FileAttributeType
        return type == .typeRegular && FileManager.default.isExecutableFile(atPath: file) ? file : nil
    }

    /// Copies the regular file `program` to the new file `copy`, which only this user may run. Not a link that is at `program`
    /// by now: the file that was opened is the one that is checked and copied. Opening a pipe does not wait for a writer.
    static func copy(_ program: String, to copy: String) -> Bool {
        let source = open(program, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard source >= 0 else { return false }
        let input = FileHandle(fileDescriptor: source, closeOnDealloc: true)
        var info = stat()
        guard fstat(source, &info) == 0, info.st_mode & 0o170000 == 0o100000, info.st_mode & 0o111 != 0 else { return false }
        #if canImport(Darwin)
        // macOS checks a program with this mark when it runs, which it would not do for the copy.
        guard fgetxattr(source, "com.apple.quarantine", nil, 0, 0, 0) < 0, errno == ENOATTR || errno == ENOTSUP else { return false }
        #endif
        let target = open(copy, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o700)
        guard target >= 0 else { return false }
        let output = FileHandle(fileDescriptor: target, closeOnDealloc: true)
        do {
            while let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty { try output.write(contentsOf: chunk) }
            return true
        } catch {
            try? FileManager.default.removeItem(atPath: copy)
            return false
        }
    }

    /// Whether `path` has no links in it, and nobody but this user or the system can change what is there, or replace it or a
    /// directory above it. Others may write to a directory with the sticky bit, such as `/tmp`, as they cannot replace what is
    /// in it.
    ///
    /// - Parameter isParent: Whether `path` is only for what this user makes in it, which may also have the sticky bit.
    static func isSafe(_ path: String, isParent: Bool = false) -> Bool {
        guard let real = realPath(path), real.utf8.elementsEqual(path.utf8) else { return false }
        var path = real
        var isLast = !isParent
        while true {
            var info = stat()
            guard lstat(path, &info) == 0, info.st_uid == getuid() || info.st_uid == 0,
                info.st_mode & 0o022 == 0 || (!isLast && info.st_mode & 0o1000 != 0), !mayHaveRulesThatAllow(path)
            else { return false }
            // Not by characters: a name that starts with an accent would make one of it and the slash before.
            guard path != "/", let slash = path.unicodeScalars.lastIndex(of: "/") else { return path == "/" }
            path = slash == path.startIndex ? "/" : String(path.unicodeScalars[..<slash])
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

/// The path that `path` leads to, without links.
func realPath(_ path: String) -> String? {
    guard let resolved = realpath(path, nil) else { return nil }
    defer { free(resolved) }
    return String(cString: resolved)
}

/// Where `npx` put Pagefind, which `dxd serve` keeps from one build to the next.
final class PagefindFromNpx {
    /// A directory of its own to ask `npx` in, and for the copy of Pagefind, which only this user can write to.
    ///
    /// npm reads the settings of the project that it runs in, which is the first directory upwards with `package.json` or
    /// `node_modules`. An empty `node_modules` here makes this the project, so that npm does not read settings that somebody
    /// else put in a directory above, as in `/tmp`.
    ///
    /// Its path without links: in the real path that the directory above had when this was made, which nobody else could
    /// change since. `nil` if there was none, and then the builds go through `npx`.
    let directory: URL?
    /// The copy of Pagefind.
    fileprivate(set) var path: String?
    fileprivate(set) var asked = false
    /// Whether copies of Pagefind run here.
    private(set) var copies = true
    /// How many questions to `npx` failed in a row.
    fileprivate var failedQuestions = 0

    /// Makes nothing yet: only builds that go through `npx` need the directory.
    init(directory: URL) {
        self.directory = realPath(directory.deletingLastPathComponent().path).map {
            URL(fileURLWithPath: $0).appendingPathComponent(directory.lastPathComponent)
        }
    }

    /// After a build through `npx` failed, as without a network: `npx` is asked again at the next build.
    fileprivate func npxFailed() {
        asked = false
        failedQuestions = 0
    }

    /// After a build through `npx` worked: if the question failed once, perhaps as Pagefind was not in npm's cache yet, it is
    /// asked once more.
    fileprivate func npxWorked() {
        if failedQuestions == 1 { asked = false }
    }

    /// Removes the copy, and its directory.
    fileprivate func retire() {
        if let path { try? FileManager.default.removeItem(at: URL(fileURLWithPath: path).deletingLastPathComponent()) }
        path = nil
    }

    /// Removes the copy, which does not run here, and makes no more.
    fileprivate func cannotCopy() {
        retire()
        copies = false
    }

    /// Whether the directory is in its place, with nothing on the way that others could replace, and npm's project in it.
    /// Makes them the first time, and again if somebody removed them, but only in a directory that is checked first, and not
    /// through a link.
    func isReady() -> Bool {
        guard let directory else { return false }
        let modules = directory.appendingPathComponent("node_modules").path
        guard Search.isSafe(directory.deletingLastPathComponent().path, isParent: true), mkdir(directory.path, 0o700) == 0 || errno == EEXIST,
            Search.isSafe(directory.path), mkdir(modules, 0o700) == 0 || errno == EEXIST
        else { return false }
        // Without it, npm could read settings from a directory above.
        return (try? FileManager.default.attributesOfItem(atPath: modules))?[.type] as? FileAttributeType == .typeDirectory
    }
}
