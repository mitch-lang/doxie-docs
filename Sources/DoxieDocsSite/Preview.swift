import DoxieDocsCore
import Foundation

/// Shows a site in the browser, and builds it again whenever one of its files changes.
package final class Preview {
    private let configuration: URL
    private let root: URL
    private let report: (String) -> Void
    /// Where to look for Pagefind.
    private let path: String?
    private let work: TemporaryDirectory
    let server: PreviewServer

    /// The state of each file or directory that the site depends on, from before the build.
    private var watched: [URL: Snapshot] = [:]
    /// The names of all files, if SwiftPM does not say where each target is.
    private var names: Snapshot?
    /// The state of the code that the compiled symbols are from.
    private var compiled: [URL: Snapshot] = [:]
    /// The new site, and the one before, which a browser may still be loading. One that failed after the browser got it goes
    /// before the site that worked, so that the next new site replaces it.
    private var sites: [URL] = []

    /// - Parameters:
    ///   - path: The directories to look for Pagefind in, as in the environment variable `PATH`.
    ///   - report: Shows a message to the user.
    package init(
        configuration: URL, port: UInt16, path: String? = ProcessInfo.processInfo.environment["PATH"], report: @escaping (String) -> Void
    ) throws {
        // The address is of no use without it, whereas a mistake in it can be corrected later.
        guard FileManager.default.fileExists(atPath: configuration.path) else {
            throw DoxieDocsError("there is no \(configuration.path); 'dxd init' creates one")
        }
        self.configuration = configuration
        self.report = report
        self.path = path
        root = configuration.deletingLastPathComponent()
        server = try PreviewServer(port: port)
        work = try TemporaryDirectory()
    }

    deinit { work.remove() }

    /// Runs until the user ends the program.
    package func run() -> Never {
        removeFilesAtTheEnd()
        server.start()
        report("building the site…")
        build()
        report("http://127.0.0.1:\(server.port)/ shows the site. Press Control-C to stop.")
        while true {
            report("\(waitForChange()) has changed, building the site…")
            build()
        }
    }

    // MARK: - Building

    /// Shows a new site, or what is wrong.
    func build() {
        let start = ContinuousClock.now
        watched = [:]
        names = nil
        var problem = ""
        var log: BuildLog?
        do {
            watch([configuration])
            let configuration = try Configuration(contentsOf: configuration)
            let newLog = try BuildLog(file: work.url.appendingPathComponent("log"))
            log = newLog
            let outcome = try build(configuration, log: newLog.handle)
            (outcome.errors + outcome.warnings.map { "warning: \($0)" }).forEach(report)
            if outcome.pages > 0 {
                let duration = (ContinuousClock.now - start).formatted(.units(allowed: [.seconds], width: .narrow, fractionalPart: .show(length: 1)))
                report("\(outcome.pages) page\(outcome.pages == 1 ? "" : "s") in \(duration)")
            }
            problem = outcome.errors.joined(separator: "\n")
        } catch {
            problem = "\(error)"
            report(problem)
        }
        let messages = log?.finish() ?? ""
        server.content.problem = problem.isEmpty ? nil : messages + problem
    }

    private func build(_ configuration: Configuration, log: FileHandle) throws -> SiteBuilder.Outcome {
        let builder = SiteBuilder(root: root, configuration: configuration, configurationFile: self.configuration, log: log)
        // Each snapshot is older than what the build reads, so that a change in the meantime leads to another build.
        let manifest = root.appendingPathComponent("Package.swift")
        watch(builder.inputs + [manifest])
        let package = try package(of: builder)
        let sources = package == nil && configuration.modules == nil ? [root.appendingPathComponent("Sources")] : builder.sources(of: package)
        watch(sources)
        watch([root.appendingPathComponent("Snippets")])
        watch(builder.filesShown(with: package), .place)

        let intermediates = work.url.appendingPathComponent("build")
        let code = watched.filter { ([manifest] + sources).contains($0.key) }.mapValues(\.withoutCatalogs)
        if code != compiled {
            try? FileManager.default.removeItem(at: intermediates)
            compiled = code
        }
        try FileManager.default.createDirectory(at: intermediates, withIntermediateDirectories: true)

        let site = work.url.appendingPathComponent("site-\(UUID().uuidString)")
        defer { if !sites.contains(site) { try? FileManager.default.removeItem(at: site) } }
        let previous = server.content
        var theme: [(path: String, state: FileState)] = []
        do {
            // The browser can load the pages while Pagefind indexes them, which takes longer than a small change does.
            let outcome = try builder.write(to: site, package: package, strict: false, work: intermediates, path: path) { pages in
                if pages > 0 { theme = show(site, basePath: configuration.basePath) }
            }
            // A browser may have loaded a file of the theme that Pagefind replaced since.
            server.indexed(site, replacedThemeFiles: theme.contains { $0.state != FileState(site.path + "/" + $0.path) })
            return outcome
        } catch {
            // As after any build that fails, the last site that worked stays, with its search. A browser may have loaded some
            // of the new site's files, so it loads the page again.
            if sites.last == site {
                if previous.site != nil {
                    sites.removeLast()
                    sites.insert(site, at: 0)
                }
                var restored = previous
                restored.build = "again-\(UUID().uuidString)"
                server.content = restored
            }
            throw error
        }
    }

    /// - Returns: The files that the theme put in `pagefind`, with their paths in the site, which Pagefind may replace. Not as
    ///   keys, as names that are the same to `String` can be two files.
    private func show(_ site: URL, basePath: String) -> [(path: String, state: FileState)] {
        let paths = (FileManager.default.subpaths(atPath: site.appendingPathComponent("pagefind").path) ?? []).map { "pagefind/" + $0 }
        server.content = .init(site: site, basePath: basePath, build: site.lastPathComponent, indexing: true)
        sites.append(site)
        if sites.count > 2 { try? FileManager.default.removeItem(at: sites.removeFirst()) }
        return paths.map { ($0, FileState(site.path + "/" + $0)) }.filter { !$0.state.isDirectory }
    }

    private func package(of builder: SiteBuilder) throws -> SwiftPackage? {
        guard builder.needsPackage else { return nil }
        // SwiftPM does not say where a target is if it finds no files for it, or some that do not fit. In this case, a new or
        // deleted file anywhere can be what helps.
        names = Snapshot(root, .names)
        let package = try builder.loadPackage()
        if package.emptyTargets.isEmpty { names = nil }
        return package
    }

    // MARK: - Changes

    private func watch(_ places: [URL], _ detail: Snapshot.Detail = .files) {
        for place in places where watched[place] == nil { watched[place] = Snapshot(place, detail) }
    }

    private var snapshots: [Snapshot] { Array(watched.values) + (names.map { [$0] } ?? []) }

    /// - Returns: The name of a file that is new, different, or gone.
    func waitForChange() -> String {
        while true {
            let start = ContinuousClock.now
            for old in snapshots {
                guard let file = old.now.firstDifference(from: old) else { continue }
                waitForQuiet()
                return URL(fileURLWithPath: file).lastPathComponent
            }
            // Looking at thousands of files takes a moment. This uses a tenth of the time at most.
            Thread.sleep(forTimeInterval: max(0.3, 10 * ((ContinuousClock.now - start) / .seconds(1))))
        }
    }

    /// Git, Xcode, and many editors change several files in a row.
    private func waitForQuiet() {
        var last: [Snapshot] = []
        for _ in 0..<50 {
            let current = snapshots.map(\.now)
            if current == last { return }
            last = current
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    // MARK: - The end

    private func removeFilesAtTheEnd() {
        onInterrupt { [work] in
            // A build that still runs does not find this directory, and cannot put new files in it.
            let old = work.url.appendingPathExtension("old")
            try? FileManager.default.moveItem(at: work.url, to: old)
            RunningTool.shared.process?.interrupt()
            try? FileManager.default.removeItem(at: old)
        }
    }
}

/// When a file changed last, and its size.
private struct FileState: Equatable {
    var date: Date?
    var size: Int?
    var isDirectory = false

    init(_ path: String) {
        // A new URL, because each URL keeps what it has read before.
        let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isDirectoryKey])
        date = values?.contentModificationDate
        size = values?.fileSize
        isDirectory = values?.isDirectory ?? false
    }
}

/// The files in a directory, with what changes when somebody writes to them.
struct Snapshot: Equatable {
    enum Detail {
        /// What is in the files below a directory.
        case files
        /// Which files are below a directory.
        case names
        /// Only the file or directory itself.
        case place
    }

    /// A directory has no date here, because that changes with each file that a build writes there.
    private struct State: Equatable { var date: Date?, size: Int?, isDirectory = false }

    private let place: URL
    private let detail: Detail
    private var files: [String: State] = [:]

    /// - Parameter place: A file or a directory. It does not have to exist.
    init(_ place: URL, _ detail: Detail = .files) {
        self.place = place
        self.detail = detail
        let onlyNames = detail == .names
        let keys: Set<URLResourceKey> = onlyNames ? [.isDirectoryKey] : [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey]
        func add(_ file: URL) {
            guard var values = try? file.resourceValues(forKeys: keys) else { return }
            if values.isDirectory == true {
                files[file.path] = State(isDirectory: true)
                return
            }
            if !onlyNames, values.isSymbolicLink == true, let target = try? file.resolvingSymlinksInPath().resourceValues(forKeys: keys) { values = target }
            files[file.path] = onlyNames ? State() : State(date: values.contentModificationDate, size: values.fileSize)
        }
        // Each URL keeps what it has read before.
        let place = URL(fileURLWithPath: place.path)
        guard detail != .place, isDirectory(place) else {
            add(place)
            return
        }
        files[place.path] = State(isDirectory: true)
        let enumerator = FileManager.default.enumerator(at: place.resolvingSymlinksInPath(), includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        while let file = enumerator?.nextObject() as? URL {
            // Each build writes this file itself.
            if file.lastPathComponent != Generator.outputName { add(file) }
        }
    }

    /// The same place at this moment.
    var now: Snapshot { Snapshot(place, detail) }

    /// Without the articles, which are not part of the code.
    var withoutCatalogs: Snapshot {
        var copy = self
        copy.files = files.filter { !($0.key + "/").contains(".docc/") }
        return copy
    }

    /// - Returns: The path of a file, or of a directory if no file is different.
    func firstDifference(from old: Snapshot) -> String? {
        if self == old { return nil }
        let paths = Set(files.keys).union(old.files.keys).sorted().filter { files[$0] != old.files[$0] }
        return paths.first { (files[$0] ?? old.files[$0])?.isDirectory == false } ?? paths.first
    }
}

/// Passes on to the terminal what the tools print during a build, and keeps it for the browser.
///
/// The tools write to a file. A pipe would stay open if one of them leaves another program behind.
private final class BuildLog: @unchecked Sendable {
    let handle: FileHandle
    private let reader: FileHandle
    private let queue = DispatchQueue(label: "dxd.log")
    private let timer: any DispatchSourceTimer
    private var messages = Data()

    init(file: URL) throws {
        try Data().write(to: file)
        handle = try FileHandle(forWritingTo: file)
        reader = try FileHandle(forReadingFrom: file)
        timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.2, repeating: 0.2)
        timer.setEventHandler { [weak self] in self?.passOn() }
        timer.resume()
    }

    private func passOn() {
        guard let new = try? reader.readToEnd(), !new.isEmpty else { return }
        FileHandle.standardError.write(new)
        messages += new
    }

    func finish() -> String {
        queue.sync {
            timer.cancel()
            passOn()
            return String(decoding: messages, as: UTF8.self)
        }
    }
}

/// Where a signal handler can write, which must not do much more than that.
nonisolated(unsafe) private var signals: Int32 = -1

/// Runs `body` before the user, or the system, ends the program.
private func onInterrupt(_ body: @escaping @Sendable () -> Void) {
    var ends: [Int32] = [0, 0]
    guard pipe(&ends) == 0 else { return }
    for end in ends { _ = fcntl(end, F_SETFD, FD_CLOEXEC) }
    signals = ends[1]
    let input = ends[0]
    Thread.detachNewThread {
        var number: UInt8 = 0
        while read(input, &number, 1) != 1 {}
        body()
        // What would have happened without a handler.
        signal(Int32(number), SIG_DFL)
        raise(Int32(number))
    }
    for number in [SIGINT, SIGTERM, SIGHUP] {
        signal(number) { number in
            var number = UInt8(number)
            _ = write(signals, &number, 1)
        }
    }
}
