import DoxieDocsCore
import Foundation

/// Builds the documentation that `doxie.yml` lists, and a site from it.
package struct SiteBuilder {
    /// An empty file that marks a directory as one that may be replaced.
    private static let marker = ".doxiedocs"

    private let root: URL
    private let configuration: Configuration

    /// - Parameter root: The directory that the paths in the configuration are relative to.
    package init(root: URL, configuration: Configuration) {
        self.root = root
        self.configuration = configuration
    }

    package struct Outcome {
        package var pages = 0
        /// Problems in articles that make the result wrong. There is no new site in this case.
        package var errors: [String] = []
        package var warnings: [String] = []
    }

    /// Replaces the site in `output`. If anything fails, the previous site stays as it is.
    ///
    /// - Parameter strict: Whether to treat warnings like errors.
    package func build(to output: URL, strict: Bool) throws -> Outcome {
        try checkCanReplace(output)
        let work = try TemporaryDirectory()
        defer { work.remove() }

        var outcome = Outcome()
        let archives = try build(in: work.url, strict: strict, outcome: &outcome)
        if !outcome.errors.isEmpty { return outcome }

        // Next to the final place, because only a move on the same disk is immediate.
        let new = output.deletingLastPathComponent().appendingPathComponent(".\(output.lastPathComponent).new")
        try? FileManager.default.removeItem(at: new)
        defer { try? FileManager.default.removeItem(at: new) }
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        let (pages, warnings) = try Site(configuration, archives: archives).write(to: new)
        outcome.warnings += warnings
        if strict, !outcome.warnings.isEmpty { return outcome }

        try Data().write(to: new.appendingPathComponent(Self.marker))
        if FileManager.default.fileExists(atPath: output.path) { try FileManager.default.removeItem(at: output) }
        try FileManager.default.moveItem(at: new, to: output)
        outcome.pages = pages
        return outcome
    }

    /// A wrong path must not delete somebody's files.
    private func checkCanReplace(_ output: URL) throws {
        guard FileManager.default.fileExists(atPath: output.path) else { return }
        let content = try? FileManager.default.contentsOfDirectory(atPath: output.path)
        if content?.isEmpty == true || content?.contains(Self.marker) == true { return }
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
        }
    }

    private func build(in directory: URL, strict: Bool, outcome: inout Outcome) throws -> [Archive] {
        let targets = configuration.sources.contains { if case .target = $0 { true } else { false } } ? try packageTargets() : []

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
                let catalogs = contents(of: root.appending(target.path)).catalogs
                if catalogs.count > 1 { throw DoxieDocsError("target '\(name)' has more than one documentation catalog") }
                return Job(archive: archive, catalog: catalogs.first, target: target)
            }
        }

        // Broken snippets are the most likely mistake, so they come before the slow steps.
        try generateSnippets(in: jobs.compactMap(\.catalog), outcome: &outcome)
        if !outcome.errors.isEmpty { return [] }

        return try jobs.map { job in
            var arguments = job.catalog.map { [$0.path] } ?? []
            if let target = job.target {
                let symbols = directory.appendingPathComponent("\(target.name)-symbols")
                try exportSymbols(of: target, to: symbols)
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

    private func generateSnippets(in catalogs: [URL], outcome: inout Outcome) throws {
        if catalogs.isEmpty { return }
        var links: SourceLinks?
        do {
            links = try SourceLinks(root: root, format: configuration.linkFormat)
        } catch {
            if configuration.linkFormat != nil { throw error }
        }
        let generator = try Generator(root: root, modules: configuration.modules ?? Generator.packageModules(root: root), links: links)
        for catalog in catalogs { outcome.errors += try generator.generate(for: catalog).errors }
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

    private func packageTargets() throws -> [PackageDescription.Target] {
        let json = try output(of: ["swift", "package", "describe", "--type", "json"], in: root)
        return try JSONDecoder().decode(PackageDescription.self, from: Data(json.utf8)).targets
    }

    /// Compiles a target and copies the descriptions of its public symbols, and of those that it adds to other modules.
    ///
    /// 'swift package dump-symbol-graph' is not an option: it fails if the package has tests.
    private func exportSymbols(of target: PackageDescription.Target, to directory: URL) throws {
        // Other compiler options mean compiling everything again, so this stays apart from the user's own builds.
        let build = root.appending(".build/doxiedocs")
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
    fileprivate func appending(_ path: String) -> URL { path.hasPrefix("/") ? URL(fileURLWithPath: path) : appendingPathComponent(path) }
}
