import DoxieDocsCore
import Foundation

/// Builds the documentation that `doxie.yml` lists, and a site from it.
package struct SiteBuilder {
    /// A file that marks a directory as one that may be replaced.
    private static let marker = (name: ".doxiedocs", content: "dxd created this directory, and replaces it with each build.\n")
    /// After this in the marker are the files that dxd wrote, as JSON, so that it can tell what somebody added since. Names can
    /// contain line breaks.
    private static let writtenFiles = "\nThe files that it wrote:\n"

    private let root: URL
    private let configuration: Configuration
    private let configurationFile: URL?
    /// Where the messages of DocC and the other tools go.
    private let log: FileHandle
    /// Where Swift compiles the package. This can be deleted at any time.
    private var scratch: URL { root.appending(".build/doxiedocs") }

    /// - Parameter root: The directory that the paths in the configuration are relative to.
    /// - Parameter configurationFile: Where the configuration is from, which a build must not delete either.
    package init(root: URL, configuration: Configuration, configurationFile: URL? = nil, log: FileHandle = .standardError) {
        self.root = root
        self.configuration = configuration
        self.configurationFile = configurationFile
        self.log = log
    }

    package struct Outcome {
        /// `0` if there is no new site.
        package var pages = 0
        /// Problems in articles that make the result wrong. There is no new site in this case.
        package var errors: [String] = []
        package var warnings: [String] = []
        /// Whether a file of the search index replaced one that the site had before, such as one of the theme.
        package var searchReplacedFiles = false
    }

    /// Replaces the site in `output`. If anything fails, the previous site stays as it is.
    ///
    /// - Parameter strict: Whether to treat warnings like errors.
    package func build(to output: URL, strict: Bool) throws -> Outcome {
        try replace(output) { new, package, work in try write(to: new, package: package, strict: strict, work: work) }
    }

    package struct BookOptions {
        /// Whether the pages of symbols are chapters too, and not only articles.
        package var symbols = false
        package var epub = false
        package var pdf = false

        package init(symbols: Bool = false, epub: Bool = false, pdf: Bool = false) {
            self.symbols = symbols
            self.epub = epub
            self.pdf = pdf
        }
    }

    /// Replaces the book in `output`: `book.md` with its pictures, and `book.epub` and `book.pdf` if the options say so. If
    /// anything fails, the previous book stays as it is.
    ///
    /// - Parameters:
    ///   - strict: Whether to treat warnings like errors.
    ///   - path: The directories to look for Pandoc and Mermaid's tool in, as in the environment variable `PATH`.
    /// - Returns: The number of chapters as `pages`.
    /// - Parameter isRoot: Whether this program runs as root, in which case the diagrams stay code.
    package func buildBook(
        to output: URL, strict: Bool, options: BookOptions, path: String? = ProcessInfo.processInfo.environment["PATH"],
        isRoot: Bool = getuid() == 0
    ) throws -> Outcome {
        // Building takes a while, so a missing program should stop it before.
        let pandoc = options.epub || options.pdf ? try Pandoc(pdf: options.pdf, strict: strict, path: path) : nil
        // Books are newer than markers that list what dxd wrote, so an output without a list could only be a website, to which
        // somebody may have added files.
        return try replace(output, needsList: true) { new, package, work in
            var outcome = Outcome()
            let archives = try build(in: work, package: package, strict: strict, outcome: &outcome)
            if !outcome.errors.isEmpty { return outcome }

            try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
            let tool = DiagramTool.find(path: path, isRoot: isRoot)
            let diagrams = try? tool.get()
            let book = try Book(configuration, root: root, archives: archives, symbols: options.symbols)
            let result = try book.write(to: new, drawsDiagrams: diagrams != nil)
            outcome.warnings += result.warnings
            if case .failure(let problem) = tool, !result.diagrams.isEmpty {
                outcome.warnings.append("the diagrams stay Mermaid code, because \(problem.reason)")
            }
            if strict, !outcome.warnings.isEmpty { return outcome }
            try diagrams?.draw(result.diagrams, in: new.appendingPathComponent("diagrams"), log: log)
            if options.epub { try pandoc?.epub(new, log: log) }
            if options.pdf { try pandoc?.pdf(new, log: log) }
            outcome.pages = result.chapters
            return outcome
        }
    }

    /// Writes something new with `write`, and puts it in place of `output` if it has pages.
    ///
    /// - Parameter needsList: Whether `output` can be replaced only if its marker lists what dxd wrote, which one from an older
    ///   dxd does not.
    private func replace(
        _ output: URL, needsList: Bool = false, with write: (_ new: URL, SwiftPackage?, _ work: URL) throws -> Outcome
    ) throws -> Outcome {
        let package = try needsPackage ? loadPackage() : nil
        // SwiftPM builds them into the package, also where the documentation does not need it.
        var resources = package?.resources ?? []
        if package == nil, SwiftPackage.exists(in: root) {
            do {
                resources = try SwiftPackage.declaredResources(in: root, log: log)
            } catch {
                // The targets are in the package.
                if root.contains(partOf: output) {
                    throw DoxieDocsError("dxd cannot tell whether \(output.path) is in the resources of a target, as SwiftPM cannot read Package.swift: \(error); fix it, or choose a directory outside \(root.path)")
                }
            }
        }
        let checkCanReplace = { try self.checkCanReplace(output, package: package, resources: resources, needsList: needsList) }
        try checkCanReplace()
        let work = try TemporaryDirectory()
        defer { work.remove() }
        let new = Self.temporarySibling(of: output)
        defer { try? FileManager.default.removeItem(at: new) }

        var outcome = try write(new, package, work.url)
        if outcome.pages == 0 { return outcome }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        guard let entries = Self.entries(of: new) else { throw DoxieDocsError("dxd cannot list what it wrote in \(new.path)") }
        let written = try encoder.encode(entries)
        try Data((Self.marker.content + Self.writtenFiles).utf8 + written + Data("\n".utf8)).write(to: new.appendingPathComponent(Self.marker.name))
        // Building takes a while.
        try checkCanReplace()
        if let warning = try Self.replace(output, with: new) { outcome.warnings.append(warning) }
        return outcome
    }

    /// Writes a new site. If the outcome has no pages, the site is not complete.
    ///
    /// - Parameters:
    ///   - work: A directory for intermediate files. A later build that uses it again does not compile the targets again.
    ///   - environment: The variables of `dxd`, with the directories to look for Pagefind in, and settings of Pagefind.
    ///   - written: Gets the number of pages once they are there. That is before the search index, which takes a moment
    ///     longer, if Pagefind can write it to another directory first. Pagefind does so only for this.
    func write(
        to site: URL, package: SwiftPackage?, strict: Bool, work: URL, environment: [String: String] = ProcessInfo.processInfo.environment,
        written: ((_ pages: Int) -> Void)? = nil
    ) throws -> Outcome {
        var outcome = Outcome()
        let archives = try build(in: work, package: package, strict: strict, outcome: &outcome)
        if !outcome.errors.isEmpty { return outcome }

        try FileManager.default.createDirectory(at: site, withIntermediateDirectories: true)
        let search = configuration.search ? Search(path: environment["PATH"], environment: environment) : nil
        if configuration.search, search == nil {
            outcome.warnings.append("the site has no search, which needs 'npx' from Node.js, or 'pagefind'; install one of them, or write 'search: false'")
        }
        let website = try Site(configuration, root: root, archives: archives)
        let (pages, warnings, searchLinks, resources) = try website.write(to: site, search: search != nil)
        outcome.warnings += warnings
        if strict, !outcome.warnings.isEmpty { return outcome }
        if let written, search?.canIndexAside(site, resources: resources) ?? true {
            written(pages)
            outcome.searchReplacedFiles = try search?.indexAside(site, log: log) ?? false
        } else {
            try search?.index(site, log: log)
            written?(pages)
        }
        outcome.warnings += website.brokenSearchLinks(searchLinks, in: site)
        if strict, !outcome.warnings.isEmpty { return outcome }
        outcome.pages = pages
        return outcome
    }

    /// A new name next to `url`, because only a move on the same disk is immediate.
    private static func temporarySibling(of url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent)-\(UUID().uuidString)")
    }

    /// Moves `new` to `output`. If that fails, what was there before stays.
    ///
    /// - Returns: A warning if something is left over.
    static func replace(_ output: URL, with new: URL) throws -> String? {
        guard FileManager.default.fileExists(atPath: output.path) else {
            try FileManager.default.moveItem(at: new, to: output)
            return nil
        }
        // Deleting takes time and can fail halfway, so it comes last.
        let old = temporarySibling(of: output)
        try FileManager.default.moveItem(at: output, to: old)
        do {
            try FileManager.default.moveItem(at: new, to: output)
        } catch {
            do {
                try FileManager.default.moveItem(at: old, to: output)
            } catch {
                throw DoxieDocsError("cannot write \(output.path); the previous site is now at \(old.path)")
            }
            throw error
        }
        do {
            try FileManager.default.removeItem(at: old)
        } catch {
            return "could not delete the previous site, which is now at \(old.path): \(error.localizedDescription)"
        }
        return nil
    }

    /// The files and directories that the configuration names.
    var inputs: [URL] {
        let documentation = configuration.sources.compactMap { source in
            switch source {
            case .catalog(let path), .archive(let path): path
            case .target: nil
            }
        }
        let others = configuration.extraCSS + [configuration.theme.customDirectory, configuration.book.cover].compactMap { $0 }
        return (documentation + others).map(root.appending)
    }

    /// Where the code is that the documentation describes or shows.
    func sources(of package: SwiftPackage?) -> [URL] {
        ((package?.targets.map(\.path) ?? []) + (configuration.modules ?? [:]).values.sorted()).map(root.appending)
    }

    /// The files that articles show by their path, which can be anywhere. They may not exist.
    func filesShown(with package: SwiftPackage?) -> [URL] { filesShown(in: catalogs(with: package)) }

    private func filesShown(in catalogs: [URL]) -> [URL] {
        catalogs.flatMap { Generator.filesShown(in: $0, root: root) }
    }

    /// The documentation catalogs that the configuration names, and those of its targets.
    private func catalogs(with package: SwiftPackage?) -> [URL] {
        configuration.sources.flatMap { source -> [URL] in
            switch source {
            case .archive: return []
            case .catalog(let path): return [root.appending(path)]
            case .target(let name):
                guard let package, let target = package.targets.first(where: { $0.name == name }) else { return [] }
                return package.catalogs(of: target)
            }
        }
    }

    /// A wrong path must not delete somebody's files.
    private func checkCanReplace(_ output: URL, package: SwiftPackage?, resources: [SwiftPackage.DeclaredResources], needsList: Bool) throws {
        // Such as the file of a snippet that a build reads and then would delete, or code of a target or module in an earlier book.
        // Finding them takes a while in a large package.
        let catalogs = catalogs(with: package)
        let shown = filesShown(in: catalogs).filter { FileManager.default.fileExists(atPath: $0.path) }
        let (modules, files) = modules(in: package)
        let code = (package?.targets ?? []).flatMap { target in
            target.sources.map { root.appending(target.path).appendingPathComponent($0) } + (target.resources ?? []).map { root.appending($0.path) }
        } + modules.flatMap { module, directory in
                files[module]?.map(root.appending) ?? contents(of: root.appending(directory)).files.filter { $0.pathExtension == "swift" }
            }
        // Also a symbolic link on the way to the input, which would lead nowhere then.
        let deleted = Place(output)
        // DocC, the templates and dxd follow symbolic links in a catalog, the theme or an archive, which can lead into an earlier book.
        let archives = configuration.sources.compactMap { source in if case .archive(let path) = source { root.appending(path) } else { nil } }
        let theme = [configuration.theme.customDirectory.map(root.appending)].compactMap { $0 }
        let authored = (catalogs + theme + archives).flatMap(Self.links)
        // SwiftPM can also read a manifest for a version of Swift, such as Package@swift-6.0.swift. Without a build that needs it,
        // the package must stay whole too.
        let manifests = ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [])
            .filter { $0.hasPrefix("Package") && $0.hasSuffix(".swift") }.map(root.appendingPathComponent)
        let named: [URL] = [root] + inputs + [configurationFile].compactMap { $0 } + manifests
        // Also where the documentation does not need the package, whose description has the resources.
        let declared = resources.flatMap { target in target.resources.map(root.appending(target.directory).appending) }
        // A module of the package is also a target, with the same files. Linux tells apart names that differ only in how their
        // letters are encoded, which are the same to `String`.
        var checked: Set<[UInt8]> = []
        let all = (named + sources(of: package) + catalogs + shown + code + declared + authored)
            .filter { checked.insert(Array($0.standardizedFileURL.path.utf8)).inserted }
        for input in all where deleted.contains(partOf: input) {
            throw DoxieDocsError("writing to \(output.path) would delete \(input.path); choose another directory")
        }
        // The next build would read what is written there, such as the Markdown of a book. The code of a target can be anywhere.
        // Also where a symbolic link on the way is, which dxd would replace with a directory.
        for input in catalogs + archives + [directoryOfTarget(reading: output, in: package)].compactMap({ $0 })
        where input.contains(partOf: output) {
            throw DoxieDocsError("dxd reads the files in \(input.path), so it cannot write to \(output.path); choose another directory")
        }
        if let resource = resource(containing: output, in: resources) {
            throw DoxieDocsError("SwiftPM builds the files in \(resource.path) into the package, so dxd cannot write to \(output.path); choose another directory")
        }
        if let theme = configuration.theme.customDirectory.map(root.appending), theme.contains(partOf: output) {
            throw DoxieDocsError("the files in \(theme.path) are copied to the site, so the site cannot be in there; choose another directory than \(output.path)")
        }
        if output.contains(partOf: scratch) || scratch.contains(partOf: output) {
            throw DoxieDocsError("dxd keeps intermediate files in \(scratch.path); choose another directory than \(output.path)")
        }
        guard Self.canReplace(output) else {
            throw DoxieDocsError("\(output.path) already exists, and dxd did not create it; choose another directory, or delete it")
        }
        if needsList, let marker = Self.readMarker(in: output), marker.written == nil {
            throw DoxieDocsError("\(output.path) is from an older dxd, which did not list the files that it wrote, so it could delete some that somebody added; choose another directory, or delete it")
        }
        if let added = try Self.addedEntry(in: output) {
            throw DoxieDocsError("dxd did not write \(output.appendingPathComponent(added).path), which it would delete; move it, or delete \(output.path)")
        }
    }

    /// A file or directory that somebody put in an output since dxd wrote it, which a build would delete.
    ///
    /// - Throws: If dxd cannot list all that is in the output.
    private static func addedEntry(in output: URL) throws -> String? {
        guard let written = readMarker(in: output)?.written else { return nil }
        guard let entries = entries(of: output) else {
            throw DoxieDocsError("dxd cannot list all that is in \(output.path), so it cannot tell whether a build would delete files that somebody added; make it readable, or delete it")
        }
        // Finder adds a file of its own to a folder that somebody opens in it. What is in a folder of that name counts.
        let isFinders = { (entry: String) in (entry as NSString).lastPathComponent == ".DS_Store" }
        return entries.first { $0 != marker.name && !written.contains(Array($0.utf8)) && !isFinders($0) }
    }

    /// Whether `directory` is missing, empty, or has only what dxd wrote there, so that a repository can leave it out.
    static func hasOnlyWhatItWrote(_ directory: URL) -> Bool {
        guard canReplace(directory) else { return false }
        // A marker from an older dxd does not say what dxd wrote, so somebody could have added anything.
        guard let marker = readMarker(in: directory) else { return true }
        guard marker.written != nil else { return false }
        do {
            return try addedEntry(in: directory) == nil
        } catch {
            return false
        }
    }

    /// The files and directories in `directory`, relative to it, in order, or `nil` if dxd cannot list them all.
    private static func entries(of directory: URL) -> [String]? {
        let manager = FileManager.default
        // The enumerator leaves out what is in a directory that it cannot list, without an error.
        let canList = { (path: String) in manager.isReadableFile(atPath: path) && manager.isExecutableFile(atPath: path) }
        guard canList(directory.path), let enumerator = manager.enumerator(atPath: directory.path) else { return nil }
        var entries: [String] = []
        while let entry = enumerator.nextObject() as? String {
            entries.append(entry)
            if enumerator.fileAttributes?[.type] as? FileAttributeType == .typeDirectory, !canList(directory.appendingPathComponent(entry).path) {
                return nil
            }
        }
        return entries.sorted()
    }

    /// The directory and the symbolic links in it, which can lead anywhere. Its other files are only where it is, and if that is
    /// where the output is, the check that follows refuses it.
    private static func links(in directory: URL) -> [URL] {
        let entries = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey])?.compactMap { $0 as? URL } ?? []
        return [directory] + entries.filter { (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true }
    }

    /// The directory of a target that dxd reads, which `output` would be in, unless it is the whole package. Also a part that the
    /// target excludes counts, as symbolic links can lead in and out of it.
    private func directoryOfTarget(reading output: URL, in package: SwiftPackage?) -> URL? {
        package?.targets.map { root.appending($0.path) }.first { !$0.contains(root) && $0.contains(partOf: output) }
    }

    /// A resource that `output` would be in, also a directory, as SwiftPM takes all its files. Also a part that the target
    /// excludes counts, as symbolic links can lead in and out of it.
    private func resource(containing output: URL, in resources: [SwiftPackage.DeclaredResources]) -> URL? {
        resources.lazy.flatMap { target in target.resources.map(self.root.appending(target.directory).appending) }.first { $0.contains(partOf: output) }
    }

    /// Whether `directory` is missing, empty, or one that dxd made.
    static func canReplace(_ directory: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: directory.path) else { return true }
        if (try? FileManager.default.contentsOfDirectory(atPath: directory.path))?.isEmpty == true { return true }
        return readMarker(in: directory) != nil
    }

    /// What the marker in an output says.
    private struct Marker {
        /// The files that dxd wrote, which a marker from an older dxd does not list. In UTF-8, as Linux tells apart names
        /// that differ only in how their letters are encoded, which are the same to `String`.
        var written: Set<[UInt8]>?
    }

    /// - Returns: `nil` if there is no marker, or a broken one.
    private static func readMarker(in directory: URL) -> Marker? {
        guard let text = try? String(contentsOf: directory.appendingPathComponent(marker.name), encoding: .utf8) else { return nil }
        if text == marker.content { return Marker() }
        let start = marker.content + writtenFiles
        guard text.hasPrefix(start), let written = try? JSONDecoder().decode([String].self, from: Data(text.dropFirst(start.count).utf8)) else {
            return nil
        }
        return Marker(written: Set(written.map { Array($0.utf8) }))
    }
}

// MARK: - Building documentation

extension SiteBuilder {
    private func build(in directory: URL, package: SwiftPackage?, strict: Bool, outcome: inout Outcome) throws -> [Archive] {
        struct Job { var archive: URL, catalog: URL?, target: SwiftPackage.Target? }
        let jobs = try configuration.sources.enumerated().map { index, source in
            let archive = directory.appendingPathComponent("\(index).doccarchive")
            switch source {
            case .archive(let path):
                return Job(archive: root.appending(path), catalog: nil, target: nil)
            case .catalog(let path):
                let catalog = root.appending(path)
                guard isDirectory(catalog) else { throw DoxieDocsError("there is no documentation catalog at \(catalog.path)") }
                return Job(archive: archive, catalog: catalog, target: nil)
            case .target(let name):
                if package?.emptyTargets.contains(name) == true { throw DoxieDocsError("target '\(name)' has no source files") }
                guard let target = package?.targets.first(where: { $0.name == name }) else {
                    throw DoxieDocsError("the package has no target '\(name)'; it has \((package?.targets ?? []).map(\.name).sorted().joined(separator: ", "))")
                }
                let catalogs = package?.catalogs(of: target) ?? []
                if catalogs.count > 1 { throw DoxieDocsError("target '\(name)' has more than one documentation catalog") }
                return Job(archive: archive, catalog: catalogs.first, target: target)
            }
        }

        // Broken snippets are the most likely mistake, so they come before the slow steps.
        try generateSnippets(in: jobs.compactMap(\.catalog), package: package, outcome: &outcome)
        if !outcome.errors.isEmpty { return [] }

        return try jobs.map { job in
            var arguments = job.catalog.map { [$0.path] } ?? []
            if let target = job.target {
                let symbols = directory.appendingPathComponent("\(target.name)-symbols")
                if !isDirectory(symbols) { try locked { try exportSymbols(of: target, to: symbols) } }
                arguments += ["--additional-symbol-graph-dir", symbols.path]
                arguments += ["--fallback-display-name", target.name, "--fallback-bundle-identifier", target.name]
            }
            if !arguments.isEmpty {
                try? FileManager.default.removeItem(at: job.archive)
                try convert(arguments, to: job.archive, strict: strict)
                // DocC can give up without failing, for example if the main page is about a module that it does not know.
                guard isDirectory(job.archive.appendingPathComponent("data/documentation")) else {
                    let hint = job.target == nil ? ". If the catalog belongs to a target, use 'target' instead of 'catalog'" : ""
                    throw DoxieDocsError("DocC built no articles from \(job.catalog?.path ?? job.target!.name); see its messages above\(hint)")
                }
            }
            return try Archive(job.archive)
        }
    }

    private func generateSnippets(in catalogs: [URL], package: SwiftPackage?, outcome: inout Outcome) throws {
        if catalogs.isEmpty { return }
        var links: SourceLinks?
        do {
            links = try SourceLinks(root: root, format: configuration.linkFormat)
        } catch {
            if configuration.linkFormat != nil { throw error }
        }
        let (modules, sources) = modules(in: package)
        let generator = try Generator(root: root, modules: modules, sources: sources, links: links, style: configuration.snippets)
        for catalog in catalogs { outcome.errors += try generator.generate(for: catalog).errors }
    }

    /// The modules that `@Snippet` finds code in: their directories, and their files if those are known.
    private func modules(in package: SwiftPackage?) -> (directories: [String: String], sources: [String: [String]]) {
        if let modules = configuration.modules { return (modules, [:]) }
        if !SwiftPackage.exists(in: root) { return (Generator.packageModules(root: root), [:]) }
        let modules = package?.targets.filter(\.isSwiftModule) ?? []
        return (
            Dictionary(uniqueKeysWithValues: modules.map { ($0.c99name, $0.path) }),
            Dictionary(uniqueKeysWithValues: modules.map { module in (module.c99name, module.sources.map { "\(module.path)/\($0)" }) })
        )
    }

    private func convert(_ arguments: [String], to archive: URL, strict: Bool) throws {
        let docc = doccCommand()
        let options = ["--output-dir", archive.path] + (strict ? ["--warnings-as-errors"] : [])
        try run(docc + ["convert"] + arguments + options, in: root, log: log)
    }

    /// Whether the documentation is about a target, or shows code that the package knows.
    var needsPackage: Bool {
        if configuration.sources.contains(where: { if case .target = $0 { true } else { false } }) { return true }
        return configuration.modules == nil && SwiftPackage.exists(in: root) && usesSnippets
    }

    /// The package next to the configuration.
    func loadPackage() throws -> SwiftPackage {
        // SwiftPM would look for one further up, but the paths in it are relative to that directory.
        guard SwiftPackage.exists(in: root) else { throw DoxieDocsError("there is no Package.swift in \(root.path); 'target' only works next to it") }
        return try SwiftPackage(root: root, log: log)
    }

    /// Whether an article in a catalog that the configuration names shows code.
    private var usesSnippets: Bool {
        configuration.sources.contains { source in
            guard case .catalog(let path) = source else { return false }
            return contents(of: root.appending(path)).files.contains { file in
                ["md", "tutorial"].contains(file.pathExtension) && (try? String(contentsOf: file, encoding: .utf8))?.contains("@Snippet") == true
            }
        }
    }

    /// Runs `body` while no other process does the same for this package.
    private func locked(_ body: () throws -> Void) throws {
        // Not inside the directory that gets deleted.
        let file = URL(fileURLWithPath: scratch.path + ".lock")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let descriptor = open(file.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else { throw DoxieDocsError("cannot write \(file.path)") }
        // This also ends the lock.
        defer { close(descriptor) }
        if flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
            log.write(Data("waiting for another dxd to compile this package\n".utf8))
            while flock(descriptor, LOCK_EX) != 0 {
                if errno != EINTR { throw DoxieDocsError("cannot lock \(file.path)") }
            }
        }
        try body()
    }

    /// Compiles a target and copies the descriptions of its public symbols, and of those that it adds to other modules.
    ///
    /// 'swift package dump-symbol-graph' is not an option: it fails if the package has tests.
    private func exportSymbols(of target: SwiftPackage.Target, to directory: URL) throws {
        // Other compiler options mean compiling everything again, so this stays apart from the user's own builds.
        let build = scratch
        let symbols = build.appendingPathComponent("symbols")
        try FileManager.default.createDirectory(at: symbols, withIntermediateDirectories: true)
        let options = ["-emit-symbol-graph", "-emit-symbol-graph-dir", symbols.path, "-emit-extension-block-symbols"]
        func compile() throws {
            // Without its cached plan, SwiftPM puts back the files that it needs in the directory deleted below.
            let command = ["swift", "build", "--disable-build-manifest-caching", "--target", target.name, "--scratch-path", build.path]
            try run(command + options.flatMap { ["-Xswiftc", $0] }, in: root, log: log)
        }
        func exported() -> [URL] {
            contents(of: symbols).files.filter { $0.lastPathComponent == "\(target.c99name).symbols.json" || $0.lastPathComponent.hasPrefix("\(target.c99name)@") }
        }

        // The compiler never deletes the file about an extension that is gone. So this compiles the target from scratch, but
        // not its dependencies.
        for file in exported() { try FileManager.default.removeItem(at: file) }
        try? FileManager.default.removeItem(at: build.appendingPathComponent("debug/\(target.c99name).build"))
        try compile()
        if exported().isEmpty {
            // Another version of SwiftPM may keep its files elsewhere, and find nothing to do.
            try FileManager.default.removeItem(at: build)
            try FileManager.default.createDirectory(at: symbols, withIntermediateDirectories: true)
            try compile()
        }
        if exported().isEmpty { throw DoxieDocsError("target '\(target.name)' has no Swift code to document; use 'catalog' for its articles") }

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for file in exported() { try FileManager.default.copyItem(at: file, to: directory.appendingPathComponent(file.lastPathComponent)) }
    }
}

extension URL {
    /// - Parameter path: A relative or absolute path.
    func appending(_ path: String) -> URL { path.hasPrefix("/") ? URL(fileURLWithPath: path) : appendingPathComponent(path) }

    var isSymbolicLink: Bool { (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil }

    /// Whether `other` is this directory, or somewhere inside, where symbolic links lead.
    func contains(_ other: URL) -> Bool { Place(self).contains(other) }

    /// Whether `other` or a symbolic link on the way to it is this directory, or somewhere inside.
    fileprivate func contains(partOf other: URL) -> Bool { Place(self).contains(partOf: other) }

    /// The components without symbolic links, also of a path that does not exist.
    fileprivate var realComponents: [String] { Place.walk(to: self).real }
}

/// A directory, which knows what is in it, also through symbolic links, and by names in another case or form of Unicode where
/// the disk ignores those.
private struct Place {
    /// How the disk knows a file, whatever its name.
    struct Identity: Equatable {
        var device: UInt64
        var file: UInt64

        init?(_ path: String, followingLinks: Bool) {
            var info = stat()
            guard (followingLinks ? stat(path, &info) : lstat(path, &info)) == 0 else { return nil }
            device = UInt64(truncatingIfNeeded: info.st_dev)
            file = UInt64(truncatingIfNeeded: info.st_ino)
        }
    }

    private let real: [String]
    private let identity: Identity?

    init(_ directory: URL) {
        real = Self.walk(to: directory).real
        identity = Identity(directory.path, followingLinks: true)
    }

    /// Whether `url` is in the directory, where symbolic links lead.
    func contains(_ url: URL) -> Bool {
        let real = Self.walk(to: url).real
        return Self.walk(to: URL(fileURLWithPath: NSString.path(withComponents: real))).steps.contains(where: isInside)
    }

    /// Whether `url` or a symbolic link on the way to it is in the directory. Deleting it would make `url` unreachable.
    func contains(partOf url: URL) -> Bool { Self.walk(to: url).steps.contains(where: isInside) }

    private func isInside(_ step: (components: [String], identity: Identity?)) -> Bool {
        step.components.starts(with: real) || identity != nil && step.identity == identity
    }

    /// The files on the way to `url`, with the symbolic links before each resolved: the directories it is in, each link on the
    /// way, which can lead to another, and last, the file. Deleting any of them would make it unreachable.
    static func walk(to url: URL) -> (steps: [(components: [String], identity: Identity?)], real: [String]) {
        var steps: [(components: [String], identity: Identity?)] = []
        var real = ["/"]
        var rest = url.absoluteURL.path.split(separator: "/").map(String.init)
        var links = 0
        while !rest.isEmpty {
            let component = rest.removeFirst()
            if component == "." { continue }
            if component == ".." {
                if real.count > 1 { real.removeLast() }
                continue
            }
            real.append(component)
            let path = NSString.path(withComponents: real)
            steps.append((real, Identity(path, followingLinks: false)))
            // Like the system, which gives up after a number of links, as in a cycle.
            guard steps.last?.identity != nil, links < 40, let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: path) else {
                continue
            }
            links += 1
            real.removeLast()
            if destination.hasPrefix("/") { real = ["/"] }
            rest = destination.split(separator: "/").map(String.init) + rest
        }
        return (steps, real)
    }
}
