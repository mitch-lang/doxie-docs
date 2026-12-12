import DoxieDocsCore
import Foundation

/// Builds the documentation that `doxie.yml` lists, and a site from it.
package struct SiteBuilder {
    /// A file that marks a directory as one that may be replaced.
    private static let marker = (name: ".doxiedocs", content: "dxd created this directory, and replaces it with each build.\n")

    private let root: URL
    private let configuration: Configuration
    /// Where Swift compiles the package. This can be deleted at any time.
    private var scratch: URL { root.appending(".build/doxiedocs") }

    /// - Parameter root: The directory that the paths in the configuration are relative to.
    package init(root: URL, configuration: Configuration) {
        self.root = root
        self.configuration = configuration
    }

    package struct Outcome {
        /// `0` if there is no new site.
        package var pages = 0
        /// Problems in articles that make the result wrong. There is no new site in this case.
        package var errors: [String] = []
        package var warnings: [String] = []
    }

    /// Replaces the site in `output`. If anything fails, the previous site stays as it is.
    ///
    /// - Parameter strict: Whether to treat warnings like errors.
    package func build(to output: URL, strict: Bool) throws -> Outcome {
        let targets = try packageTargets()
        try checkCanReplace(output, targets: targets)
        let work = try TemporaryDirectory()
        defer { work.remove() }

        var outcome = Outcome()
        let archives = try build(in: work.url, targets: targets, strict: strict, outcome: &outcome)
        if !outcome.errors.isEmpty { return outcome }

        let new = Self.temporarySibling(of: output)
        defer { try? FileManager.default.removeItem(at: new) }
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        let search = configuration.search ? Search() : nil
        if configuration.search, search == nil {
            outcome.warnings.append("the site has no search, which needs 'npx' from Node.js, or 'pagefind'; install one of them, or write 'search: false'")
        }
        let (pages, warnings) = try Site(configuration, root: root, archives: archives).write(to: new, search: search != nil)
        outcome.warnings += warnings
        if strict, !outcome.warnings.isEmpty { return outcome }

        try search?.index(new)
        try Data(Self.marker.content.utf8).write(to: new.appendingPathComponent(Self.marker.name))
        // Building takes a while.
        try checkCanReplace(output, targets: targets)
        if let warning = try Self.replace(output, with: new) { outcome.warnings.append(warning) }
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

    /// A wrong path must not delete somebody's files.
    private func checkCanReplace(_ output: URL, targets: [PackageDescription.Target]) throws {
        let documentation = configuration.sources.compactMap { source in
            switch source {
            case .catalog(let path), .archive(let path): path
            case .target: nil
            }
        }
        let theme = configuration.extraCSS + (configuration.theme.customDirectory.map { [$0] } ?? [])
        let inputs = documentation + targets.map(\.path) + (configuration.modules ?? [:]).values.sorted() + theme
        for input in [root] + inputs.map(root.appending) where output.contains(input) {
            throw DoxieDocsError("building the site in \(output.path) would delete \(input.path); choose another directory")
        }
        if let theme = configuration.theme.customDirectory.map(root.appending), theme.contains(output) {
            throw DoxieDocsError("the files in \(theme.path) are copied to the site, so the site cannot be in there; choose another directory than \(output.path)")
        }
        if output.contains(scratch) || scratch.contains(output) {
            throw DoxieDocsError("dxd keeps intermediate files in \(scratch.path); choose another directory than \(output.path)")
        }
        guard FileManager.default.fileExists(atPath: output.path) else { return }
        if (try? FileManager.default.contentsOfDirectory(atPath: output.path))?.isEmpty == true { return }
        if (try? String(contentsOf: output.appendingPathComponent(Self.marker.name), encoding: .utf8)) == Self.marker.content { return }
        throw DoxieDocsError("\(output.path) already exists, and dxd did not create it; choose another directory, or delete it")
    }
}

// MARK: - Building documentation

extension SiteBuilder {
    private struct PackageDescription: Decodable {
        var targets: [Target]

        struct Target: Decodable {
            var name: String
            /// The name of the module.
            var c99name: String
            var path: String
            /// The files that belong to the target, relative to `path`.
            var sources: [String]
            /// For example, `library`, `test`, or `snippet`.
            var type: String
            /// `SwiftTarget` if it contains Swift code.
            var moduleType: String

            /// What does not belong to the target, relative to `path`.
            var excluded: [String] = []

            private enum CodingKeys: String, CodingKey { case name, c99name, path, sources, type, moduleType = "module_type" }
        }
    }

    /// The part of `Package.swift` that the description leaves out.
    private struct PackageManifest: Decodable {
        var targets: [Target]

        struct Target: Decodable {
            var name: String
            var exclude: [String]?
        }
    }

    private func build(in directory: URL, targets: [PackageDescription.Target], strict: Bool, outcome: inout Outcome) throws -> [Archive] {
        struct Job { var archive: URL, catalog: URL?, target: PackageDescription.Target? }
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
                guard let target = targets.first(where: { $0.name == name }) else {
                    throw DoxieDocsError("the package has no target '\(name)'; it has \(targets.map(\.name).sorted().joined(separator: ", "))")
                }
                let catalogs = catalogs(of: target, among: targets)
                if catalogs.count > 1 { throw DoxieDocsError("target '\(name)' has more than one documentation catalog") }
                return Job(archive: archive, catalog: catalogs.first, target: target)
            }
        }

        // Broken snippets are the most likely mistake, so they come before the slow steps.
        try generateSnippets(in: jobs.compactMap(\.catalog), targets: targets, outcome: &outcome)
        if !outcome.errors.isEmpty { return [] }

        return try jobs.map { job in
            var arguments = job.catalog.map { [$0.path] } ?? []
            if let target = job.target {
                let symbols = directory.appendingPathComponent("\(target.name)-symbols")
                try locked { try exportSymbols(of: target, to: symbols) }
                arguments += ["--additional-symbol-graph-dir", symbols.path]
                arguments += ["--fallback-display-name", target.name, "--fallback-bundle-identifier", target.name]
            }
            if !arguments.isEmpty {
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

    private func generateSnippets(in catalogs: [URL], targets: [PackageDescription.Target], outcome: inout Outcome) throws {
        if catalogs.isEmpty { return }
        var links: SourceLinks?
        do {
            links = try SourceLinks(root: root, format: configuration.linkFormat)
        } catch {
            if configuration.linkFormat != nil { throw error }
        }
        let (modules, sources) = modules(in: targets)
        let generator = try Generator(root: root, modules: modules, sources: sources, links: links)
        for catalog in catalogs { outcome.errors += try generator.generate(for: catalog).errors }
    }

    private var hasPackage: Bool { FileManager.default.fileExists(atPath: root.appendingPathComponent("Package.swift").path) }

    /// The modules that `@Snippet` finds code in: their directories, and their files if those are known.
    private func modules(in targets: [PackageDescription.Target]) -> (directories: [String: String], sources: [String: [String]]) {
        if let modules = configuration.modules { return (modules, [:]) }
        if !hasPackage { return (Generator.packageModules(root: root), [:]) }
        let modules = targets.filter { $0.moduleType == "SwiftTarget" && !["test", "snippet"].contains($0.type) }
        return (
            Dictionary(uniqueKeysWithValues: modules.map { ($0.c99name, $0.path) }),
            Dictionary(uniqueKeysWithValues: modules.map { module in (module.c99name, module.sources.map { "\(module.path)/\($0)" }) })
        )
    }

    /// The catalogs in the directory of `target`, except those that it excludes or that belong to a target further down.
    private func catalogs(of target: PackageDescription.Target, among targets: [PackageDescription.Target]) -> [URL] {
        let directory = root.appending(target.path)
        let inner = targets.map { root.appending($0.path) }.filter { directory.contains($0) && !$0.contains(directory) }
        let others = inner + target.excluded.map(directory.appending)
        return contents(of: directory).catalogs.filter { catalog in !others.contains { $0.contains(catalog) } }
    }

    private func convert(_ arguments: [String], to archive: URL, strict: Bool) throws {
        #if os(macOS)
        let docc = ["xcrun", "docc"]
        #else
        let docc = ["docc"]
        #endif
        let options = ["--output-dir", archive.path] + (strict ? ["--warnings-as-errors"] : [])
        try run(docc + ["convert"] + arguments + options, in: root)
    }

    /// The targets in `Package.swift`. Empty if the configuration does not need them, because SwiftPM may have to download the
    /// dependencies before it describes a package.
    private func packageTargets() throws -> [PackageDescription.Target] {
        let needsTarget = configuration.sources.contains { if case .target = $0 { true } else { false } }
        // SwiftPM would look for one further up, but the paths in it are relative to that directory.
        if needsTarget, !hasPackage { throw DoxieDocsError("there is no Package.swift in \(root.path); 'target' only works next to it") }
        guard needsTarget || hasPackage && configuration.modules == nil && usesSnippets else { return [] }

        func decode<Value: Decodable>(_ type: Value.Type, _ command: String...) throws -> Value {
            try JSONDecoder().decode(type, from: Data(output(of: ["swift", "package"] + command, in: root).utf8))
        }
        let manifest = try decode(PackageManifest.self, "dump-package")
        let excluded = Dictionary(uniqueKeysWithValues: manifest.targets.map { ($0.name, $0.exclude ?? []) })
        return try decode(PackageDescription.self, "describe", "--type", "json").targets.map { target in
            var target = target
            target.excluded = excluded[target.name] ?? []
            return target
        }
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
            FileHandle.standardError.write(Data("waiting for another dxd to compile this package\n".utf8))
            while flock(descriptor, LOCK_EX) != 0 {
                if errno != EINTR { throw DoxieDocsError("cannot lock \(file.path)") }
            }
        }
        try body()
    }

    /// Compiles a target and copies the descriptions of its public symbols, and of those that it adds to other modules.
    ///
    /// 'swift package dump-symbol-graph' is not an option: it fails if the package has tests.
    private func exportSymbols(of target: PackageDescription.Target, to directory: URL) throws {
        // Other compiler options mean compiling everything again, so this stays apart from the user's own builds.
        let build = scratch
        let symbols = build.appendingPathComponent("symbols")
        try FileManager.default.createDirectory(at: symbols, withIntermediateDirectories: true)
        let options = ["-emit-symbol-graph", "-emit-symbol-graph-dir", symbols.path, "-emit-extension-block-symbols"]
        func compile() throws {
            // Without its cached plan, SwiftPM puts back the files that it needs in the directory deleted below.
            let command = ["swift", "build", "--disable-build-manifest-caching", "--target", target.name, "--scratch-path", build.path]
            try run(command + options.flatMap { ["-Xswiftc", $0] }, in: root)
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

    /// Whether `other` is this directory, or somewhere inside.
    func contains(_ other: URL) -> Bool {
        other.standardizedFileURL.resolvedComponents.starts(with: standardizedFileURL.resolvedComponents)
    }

    /// The components without symbolic links. Foundation resolves them only if the whole path exists.
    private var resolvedComponents: [String] {
        FileManager.default.fileExists(atPath: path)
            ? resolvingSymlinksInPath().pathComponents
            : deletingLastPathComponent().resolvedComponents + [lastPathComponent]
    }
}
