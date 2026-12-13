import DoxieDocsCore
import Foundation

/// Writes a first `doxie.yml`, with the documentation that is already there.
package struct Starter {
    private let root: URL

    package init(root: URL) { self.root = root.standardizedFileURL }

    private static let guideCatalog = "Docs/Guide.docc"
    package static let workflowFile = ".github/workflows/documentation.yml"

    /// Never changes a file that exists, except that it adds lines to `.gitignore`.
    ///
    /// - Returns: The files that are new or different, relative to the directory.
    package func create() throws -> [String] {
        let configuration = root.appendingPathComponent(Configuration.fileName)
        if FileManager.default.fileExists(atPath: configuration.path) { throw DoxieDocsError("\(configuration.path) already exists") }

        var files: [String: String] = [:]
        var sources = try existingSources()
        if sources.isEmpty {
            sources = [.catalog(Self.guideCatalog)]
            // It can exist without being listed above, if the directory around it is a package of its own.
            if !FileManager.default.fileExists(atPath: root.appendingPathComponent(Self.guideCatalog).path) { files = Self.guide(name: name) }
        }

        let workflow = workflow()
        // Before any change, so that nothing is left half done.
        for path in [".gitignore", Configuration.fileName] + files.keys where !isInside(path) {
            throw DoxieDocsError("\(root.appendingPathComponent(path).path) leads out of the directory through a symbolic link")
        }

        var written = try addIgnoredFiles() ? [".gitignore"] : []
        for (path, text) in files.sorted(by: { $0.key < $1.key }) {
            try create(path, text)
            written.append(path)
        }
        if let workflow {
            try create(Self.workflowFile, workflow)
            written.append(Self.workflowFile)
        }
        // The last one, because this does nothing if it exists.
        try create(Configuration.fileName, Self.yaml(name: name, siteURL: gitHubRepository(of: root).map(Self.pagesURL), sources: sources))
        return written + [Configuration.fileName]
    }

    private func create(_ path: String, _ text: String) throws {
        let file = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file, options: .withoutOverwriting)
    }

    private var name: String { root.lastPathComponent }

    /// Whether the file is in the directory, even after the symbolic links on the way. One could lead to another project.
    private func isInside(_ path: String) -> Bool { root.contains(root.appendingPathComponent(path)) }

    /// The branch whose changes the workflow publishes.
    package var branch: String { mainBranch(of: root) ?? "main" }

    /// The targets of a package with a catalog, or else all its libraries, and the catalogs that belong to no target.
    private func existingSources() throws -> [Configuration.Source] {
        let package = SwiftPackage.exists(in: root) ? try SwiftPackage(root: root, log: .standardError) : nil
        let targets = package?.targets ?? []
        let documented = targets.filter { $0.isSwiftModule && package?.catalogs(of: $0).isEmpty == false }
        let directories = targets.map { root.appending($0.path) }
        let others = contents(of: root).catalogs.filter { catalog in
            !directories.contains { $0.contains(catalog) } && !isInOtherPackage(catalog)
        }
        let sources = documented.map { .target($0.name) } + others.map { Configuration.Source.catalog(path(of: $0, in: root)) }
        return sources.isEmpty ? targets.filter { $0.isSwiftModule && $0.type == "library" }.map { .target($0.name) } : sources
    }

    /// For example, a dependency that Xcode has checked out below this directory.
    private func isInOtherPackage(_ catalog: URL) -> Bool {
        var directory = catalog.deletingLastPathComponent()
        while root.contains(directory), !directory.contains(root) {
            if SwiftPackage.exists(in: directory) { return true }
            directory.deleteLastPathComponent()
        }
        return false
    }

    /// The workflow that publishes the site on GitHub Pages, if the directory is the top of a repository on GitHub without one.
    private func workflow() -> String? {
        guard gitHubRepository(of: root) != nil, let top = repositoryTop(of: root),
              top.resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().path,
              !FileManager.default.fileExists(atPath: root.appendingPathComponent(Self.workflowFile).path),
              isInside(Self.workflowFile), pagesWorkflow() == nil else { return nil }
        return Self.workflow(branch: branch)
    }

    /// A workflow of the repository that already publishes something on GitHub Pages, so that two of them do not take turns.
    ///
    /// That is one with a step that uses an action for Pages, such as `actions/deploy-pages` or `peaceiris/actions-gh-pages`.
    package func pagesWorkflow() -> String? {
        let directory = root.appendingPathComponent(".github/workflows")
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        let step = /^\s*(-\s+)?uses:\s*["']?[^\s"'#]*pages/.anchorsMatchLineEndings().ignoresCase()
        return files.sorted().filter { $0.hasSuffix(".yml") || $0.hasSuffix(".yaml") }.first { file in
            let text = (try? String(contentsOf: directory.appendingPathComponent(file), encoding: .utf8)) ?? ""
            return text.firstMatch(of: step) != nil
        }.map { ".github/workflows/" + $0 }
    }

    static func workflow(branch: String) -> String {
        // In a branch filter, these characters make a pattern, and '!' at the start leaves the branch out.
        var filter = branch.replacing(/[*?+\[\]]/) { "\\" + $0.output }
        if filter.hasPrefix("!") { filter = "\\" + filter }
        return """
        name: Documentation
        on:
          push:
            branches: [\(quote(filter))]
          workflow_dispatch:
        permissions:
          contents: read
          pages: write
          id-token: write
        concurrency:
          group: pages
        jobs:
          deploy:
            runs-on: macos-latest
            environment:
              name: github-pages
              url: ${{ steps.deployment.outputs.page_url }}
            steps:
              - uses: actions/checkout@v7
              - uses: mitch-lang/doxie-docs@\(doxieDocsVersion)
              - id: deployment
                uses: actions/deploy-pages@v5

        """
    }

    /// Quotes only where YAML could read something else.
    private static func quote(_ text: String) -> String {
        if text.wholeMatch(of: /\w([\w .\/\-]*\w)?/) != nil { return text }
        return "\"" + text.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"") + "\""
    }

    /// Adds the generated files to `.gitignore`. What is in there stays, whatever it is.
    ///
    /// - Returns: Whether that was necessary.
    private func addIgnoredFiles() throws -> Bool {
        let missing = [("/site/", "site/index.html"), (Generator.outputName, Generator.outputName)].filter { isIgnored($0.1, in: root) == false }.map(\.0)
        if missing.isEmpty { return false }
        let lines = missing.joined(separator: "\n") + "\n"
        let file = root.appendingPathComponent(".gitignore")
        guard FileManager.default.fileExists(atPath: file.path) else {
            try create(".gitignore", lines)
            return true
        }
        let handle = try FileHandle(forUpdating: file)
        let size = try handle.seekToEnd()
        var endsLine = true
        if size > 0 {
            try handle.seek(toOffset: size - 1)
            endsLine = try handle.readToEnd() == Data("\n".utf8)
        }
        try handle.write(contentsOf: Data(((endsLine ? "" : "\n") + lines).utf8))
        try handle.close()
        return true
    }

    /// The article that describes `doxie.yml`.
    static let settingsURL = "https://mitch-lang.github.io/doxie-docs/documentation/doxiedocs/buildingawebsite/"

    /// The address of a repository's site on GitHub Pages.
    static func pagesURL(_ repository: String) -> String {
        let parts = repository.split(separator: "/").map(String.init)
        let host = parts[0].lowercased() + ".github.io"
        return parts[1].lowercased() == host ? "https://\(host)" : "https://\(host)/\(parts[1])"
    }

    static func yaml(name: String, siteURL: String?, sources: [Configuration.Source]) -> String {
        let docs = sources.map { source in
            switch source {
            case .catalog(let path): "  - catalog: \(quote(path))"
            case .target(let name): "  - target: \(quote(name))"
            case .archive(let path): "  - archive: \(quote(path))"
            }
        }
        return """
        # All settings: \(settingsURL)
        site_name: \(quote(name))
        \(siteURL.map { "site_url: \($0)\n" } ?? "")docs:
        \(docs.joined(separator: "\n"))

        """
    }

    private static func guide(name: String) -> [String: String] {
        [
            "\(guideCatalog)/Guide.md": """
                # \(name)

                @Metadata {
                   @TechnologyRoot
                }

                What \(name) does, in one sentence.

                ## Overview

                This is the first page of the site. `dxd serve` shows it, and loads it again whenever a file changes.

                ## Topics

                ### First steps

                - <doc:GettingStarted>

                """,
            "\(guideCatalog)/GettingStarted.md": """
                # Getting Started

                How to write an article.

                ## Links and diagrams

                A link to another article looks like this: <doc:Guide>. A link to a heading has its name at the end:
                <doc:GettingStarted#Links-and-diagrams>. The main page lists this article under Topics.

                ```mermaid
                flowchart LR
                  Article --> dxd --> Website
                ```

                """,
        ]
    }
}
