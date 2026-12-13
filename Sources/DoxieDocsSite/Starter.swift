import DoxieDocsCore
import Foundation
import Yams

/// Writes a first `doxie.yml`, with the documentation that is already there.
package struct Starter {
    private let root: URL

    package init(root: URL) { self.root = root.standardizedFileURL }

    private static let guideCatalog = "Docs/Guide.docc"
    package static let workflowFile = ".github/workflows/documentation.yml"

    /// Never changes a file that exists, except that it adds lines to `.gitignore`.
    ///
    /// - Parameter warning: Says why there is no workflow for GitHub Pages, if there is a problem with it.
    /// - Returns: The files that are new or different, relative to the directory.
    package func create(warning: (String) -> Void = { _ in }) throws -> [String] {
        let configuration = root.appendingPathComponent(Configuration.fileName)
        // Even a symbolic link that leads nowhere, which the file could not be written through.
        if FileManager.default.fileExists(atPath: configuration.path) || configuration.isSymbolicLink {
            throw DoxieDocsError("\(configuration.path) already exists")
        }

        var files: [String: String] = [:]
        var sources = try existingSources()
        if sources.isEmpty {
            sources = [.catalog(Self.guideCatalog)]
            // It can exist without being listed above, if the directory around it is a package of its own.
            if !FileManager.default.fileExists(atPath: root.appendingPathComponent(Self.guideCatalog).path) { files = Self.guide(name: name) }
        }

        let workflow = workflow(buildsTargets: sources.contains { if case .target = $0 { true } else { false } }, warning: warning)
        let ignored = missingIgnoredFiles()
        // Before any change, so that nothing is left half done.
        for path in (ignored.isEmpty ? [] : [".gitignore"]) + [Configuration.fileName] + files.keys where !isInside(path) {
            throw DoxieDocsError("\(root.appendingPathComponent(path).path) leads out of the directory through a symbolic link")
        }

        var written: [String] = []
        if !ignored.isEmpty {
            try addIgnoredFiles(ignored)
            written.append(".gitignore")
        }
        for (path, text) in files.sorted(by: { $0.key < $1.key }) {
            try create(path, text)
            written.append(path)
        }
        if let workflow {
            // It is optional, and the documentation shows it, so the rest goes on without it.
            do {
                try create(Self.workflowFile, workflow)
                written.append(Self.workflowFile)
            } catch {
                warning("there is no workflow for GitHub Pages, because \(Self.workflowFile) could not be written: \(error.localizedDescription)")
            }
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

    /// Whether the file or a directory on the way is a symbolic link. Git keeps the link, and GitHub would not find the file.
    private func hasSymbolicLink(_ path: String) -> Bool {
        var file = root.appendingPathComponent(path)
        while file.pathComponents.count > root.pathComponents.count {
            if file.isSymbolicLink { return true }
            file.deleteLastPathComponent()
        }
        return false
    }

    private func isDirectoryOrMissing(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return !FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path, isDirectory: &isDirectory) || isDirectory.boolValue
    }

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
    private func workflow(buildsTargets: Bool, warning: (String) -> Void) -> String? {
        guard gitHubRepository(of: root) != nil, let top = repositoryTop(of: root),
              top.resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().path,
              !hasSymbolicLink(Self.workflowFile), [".github", ".github/workflows"].allSatisfy(isDirectoryOrMissing),
              pagesWorkflow() == nil else { return nil }
        if FileManager.default.fileExists(atPath: root.appendingPathComponent(Self.workflowFile).path) {
            warning("there is no workflow for GitHub Pages, because \(Self.workflowFile) is there for something else; see \(Self.publishingURL)")
            return nil
        }
        // GitHub would read it as an expression.
        if branch.contains("${{") {
            warning("there is no workflow for GitHub Pages, because the name of the branch '\(branch)' contains '${{'")
            return nil
        }
        return Self.workflow(branch: branch, buildsTargets: buildsTargets)
    }

    /// A workflow of the repository that already publishes on GitHub Pages, so that two of them do not take turns.
    ///
    /// That is one with a step that uses one of the common actions for it, or one that cannot be read, which could.
    package func pagesWorkflow() -> String? {
        let directory = root.appendingPathComponent(".github/workflows")
        // GitHub runs none behind a symbolic link.
        if hasSymbolicLink(".github/workflows") || !FileManager.default.fileExists(atPath: directory.path) { return nil }
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return ".github/workflows" }
        return files.sorted().filter { $0.hasSuffix(".yml") || $0.hasSuffix(".yaml") }.first { file in
            let path = directory.appendingPathComponent(file)
            if path.isSymbolicLink { return false }
            guard let text = try? String(contentsOf: path, encoding: .utf8) else { return true }
            guard let workflow = try? Yams.compose(yaml: text) else { return false }
            return (workflow["jobs"]?.mapping ?? [:]).contains { _, job in
                (job["steps"]?.sequence ?? []).contains { step in
                    // Such as actions/deploy-pages@v5
                    Self.pagesActions.contains(step["uses"]?.string?.split(separator: "@").first?.lowercased() ?? "")
                }
            }
        }.map { ".github/workflows/" + $0 }
    }

    private static let pagesActions: Set = ["actions/deploy-pages", "peaceiris/actions-gh-pages", "jamesives/github-pages-deploy-action"]

    /// - Parameter buildsTargets: Whether a target has to compile, which can need Apple's SDKs. Linux costs less.
    static func workflow(branch: String, buildsTargets: Bool = true) -> String {
        // In a branch filter, '+' makes a pattern, and '!' at the start leaves the branch out. Git allows no other such character.
        var filter = branch.replacing("+", with: "\\+")
        if filter.hasPrefix("!") { filter = "\\" + filter }
        return """
        name: Documentation
        on:
          push:
            branches: [\(quoted(filter))]
          workflow_dispatch:
        permissions:
          contents: read
          pages: write
          id-token: write
        concurrency:
          group: pages
        jobs:
          deploy:
            runs-on: \(buildsTargets ? "macos-latest" : "ubuntu-latest")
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

    /// Quotes only where YAML could read something else. `doxie.yml` takes each value as it is written, even `1.0` or `null`.
    private static func quote(_ text: String) -> String {
        text.wholeMatch(of: /\w([\w .\/\-]*\w)?/) != nil ? text : quoted(text)
    }

    /// For other programs, which could read `1.10` as a number, or `null` as nothing.
    private static func quoted(_ text: String) -> String {
        "\"" + text.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"") + "\""
    }

    /// The lines for the generated files that `.gitignore` does not have yet, if the directory is in a repository. A directory
    /// that is already there, and that dxd did not make, or in which somebody put something since, stays in the repository: it
    /// could contain documentation.
    private func missingIgnoredFiles() -> [String] {
        // The directory itself, so that a rule such as `*.html` does not count.
        let outputs = ["site", "book"].filter { SiteBuilder.hasOnlyWhatItWrote(root.appendingPathComponent($0)) }
        let lines = outputs.map { ("/\($0)/", "\($0)/") } + [(Generator.outputName, Generator.outputName)]
        return lines.filter { isIgnored($0.1, in: root) == false }.map(\.0)
    }

    /// Adds lines to `.gitignore`. What is in there stays, whatever it is.
    private func addIgnoredFiles(_ missing: [String]) throws {
        let lines = missing.joined(separator: "\n") + "\n"
        let file = root.appendingPathComponent(".gitignore")
        guard FileManager.default.fileExists(atPath: file.path) else {
            try create(".gitignore", lines)
            return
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
    }

    /// The article that shows the workflow.
    static let publishingURL = "https://doxiedocs.com/documentation/doxiedocs/publishingongithubpages/"

    /// The article that describes `doxie.yml`.
    static let settingsURL = "https://doxiedocs.com/documentation/doxiedocs/buildingawebsite/"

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
