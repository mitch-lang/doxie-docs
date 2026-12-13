import DoxieDocsCore
import Foundation

/// Writes a first `doxie.yml`, with the documentation that is already there.
package struct Starter {
    private let root: URL

    package init(root: URL) { self.root = root.standardizedFileURL }

    /// Never changes a file that exists, except that it adds lines to `.gitignore`.
    ///
    /// - Returns: The files that are new or different, relative to the directory.
    package func create() throws -> [String] {
        let configuration = root.appendingPathComponent(Configuration.fileName)
        if FileManager.default.fileExists(atPath: configuration.path) { throw DoxieDocsError("\(configuration.path) already exists") }

        var files: [String: String] = [:]
        var sources = try existingSources()
        if sources.isEmpty {
            sources = [.catalog("Docs/Guide.docc")]
            files = Self.guide(name: name)
        }
        files[Configuration.fileName] = Self.yaml(name: name, siteURL: gitHubRepository(of: root).map(Self.pagesURL), sources: sources)
        if let ignored = ignoredFiles() { files[".gitignore"] = ignored }

        for (path, text) in files {
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        return files.keys.sorted()
    }

    private var name: String { root.lastPathComponent }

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

    /// The content of `.gitignore` with the generated files, or `nil` if it needs no change.
    private func ignoredFiles() -> String? {
        let missing = [("site/", "site/index.html"), (Generator.outputName, Generator.outputName)].filter { isIgnored($0.1, in: root) == false }.map(\.0)
        if missing.isEmpty { return nil }
        var text = (try? String(contentsOf: root.appendingPathComponent(".gitignore"), encoding: .utf8)) ?? ""
        if !text.isEmpty, text.last?.isNewline == false { text += "\n" }
        return text + missing.joined(separator: "\n") + "\n"
    }

    /// The address of a repository's site on GitHub Pages.
    static func pagesURL(_ repository: String) -> String {
        let parts = repository.split(separator: "/").map(String.init)
        let host = parts[0].lowercased() + ".github.io"
        return parts[1].lowercased() == host ? "https://\(host)" : "https://\(host)/\(parts[1])"
    }

    static func yaml(name: String, siteURL: String?, sources: [Configuration.Source]) -> String {
        // Quotes only where YAML could read something else.
        func quote(_ text: String) -> String {
            if text.wholeMatch(of: /\w([\w .\/\-]*\w)?/) != nil { return text }
            return "\"" + text.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"") + "\""
        }
        let docs = sources.map { source in
            switch source {
            case .catalog(let path): "  - catalog: \(quote(path))"
            case .target(let name): "  - target: \(quote(name))"
            case .archive(let path): "  - archive: \(quote(path))"
            }
        }
        return """
        # All settings: https://github.com/mitch-lang/doxie-docs#build-a-website
        site_name: \(quote(name))
        \(siteURL.map { "site_url: \($0)\n" } ?? "")docs:
        \(docs.joined(separator: "\n"))

        """
    }

    private static func guide(name: String) -> [String: String] {
        [
            "Docs/Guide.docc/Guide.md": """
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
            "Docs/Guide.docc/GettingStarted.md": """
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
