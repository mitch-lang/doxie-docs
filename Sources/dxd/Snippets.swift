import ArgumentParser
import DoxieDocsCore
import Foundation

struct Snippets: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Generate the code that articles show with @Snippet. This is the default.",
        discussion: """
            Looks up every @Snippet in the catalogs and writes the code to <catalog>/\(Generator.outputName), where DocC \
            finds it. Run it before each documentation build.

            An article refers to a symbol or a file, optionally followed by what to show:
              SessionManager.restoreSession()
              SessionManager.restoreSession()#body
              SessionManager.restoreSession()#signature
              Sources/Auth/SessionManager.swift
              Sources/Auth/SessionManager.swift#sign-in
              Sources/Auth/SessionManager.swift#L20-L35
            """
    )

    @Argument(help: "Documentation catalogs. Defaults to every catalog inside the modules.", completion: .directory)
    var catalogs: [String] = []

    @Option(help: "The directory that file paths in articles are relative to.", completion: .directory)
    var root = "."

    @Option(name: .customLong("module"), help: ArgumentHelp(
        "A module and its source directory. Can be repeated. Defaults to every directory in <root>/Sources.", valueName: "name=directory"))
    var modules: [Module] = []

    @Option(help: ArgumentHelp(
        "The URL of a line range, with {commit}, {path}, {first}, and {last}. Needed if 'origin' is not on github.com.", valueName: "url"))
    var linkFormat: String?

    @Flag(name: .customLong("no-links"), help: "Do not link each snippet to its source.")
    var noLinks = false

    @Flag(help: "Show the documentation comment above a declaration or a signature.")
    var documentationComments = false

    @Option(name: .customLong("hide-access-level"), help: ArgumentHelp(
        "An access level to leave out of the code, such as 'package'. Can be repeated.", valueName: "level"))
    var hiddenAccessLevels: [String] = []

    @Option(help: ArgumentHelp("A JSON file with the Swift files of each module, from the package plugin.", visibility: .hidden))
    var sources: String?

    struct Module: ExpressibleByArgument {
        var name: String
        var directory: String

        init?(argument: String) {
            let parts = argument.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            (name, directory) = (parts[0], parts[1])
        }
    }

    func validate() throws {
        if noLinks, linkFormat != nil { throw ValidationError("Use either --link-format or --no-links, not both.") }
        let names = modules.map(\.name)
        if let repeated = names.first(where: { name in names.count { $0 == name } > 1 }) {
            throw ValidationError("Module '\(repeated)' is given more than once.")
        }
        for level in hiddenAccessLevels {
            do { _ = try SnippetStyle.accessLevel(level) } catch { throw ValidationError(error.description) }
        }
    }

    func run() throws {
        let root = URL(fileURLWithPath: root)
        let directories = modules.isEmpty
            ? Generator.packageModules(root: root)
            : Dictionary(uniqueKeysWithValues: modules.map { ($0.name, $0.directory) })
        let sources = try sources.map { try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: URL(fileURLWithPath: $0))) }
        let style = SnippetStyle(documentationComments: documentationComments, hiddenAccessLevels: Set(hiddenAccessLevels))
        let generator = try Generator(root: root, modules: directories, sources: sources ?? [:], links: try links(root: root), style: style)

        let catalogs = catalogs.isEmpty ? generator.catalogs() : catalogs.map { URL(fileURLWithPath: $0) }
        if catalogs.isEmpty { throw ValidationError("No documentation catalog found. Pass its path, or the modules with --module.") }

        var failed = false
        for catalog in catalogs {
            let outcome = try generator.generate(for: catalog)
            outcome.errors.forEach(printError)
            outcome.notes.forEach { printError("note: \($0)") }
            failed = failed || !outcome.errors.isEmpty
            if outcome.errors.isEmpty { print("\(catalog.lastPathComponent): \(outcome.snippets) snippet\(outcome.snippets == 1 ? "" : "s")") }
        }
        if failed { throw ExitCode.failure }
    }

    /// Links are a convenience unless the user asked for a specific format.
    private func links(root: URL) throws -> SourceLinks? {
        if noLinks { return nil }
        do {
            return try SourceLinks(root: root, format: linkFormat)
        } catch {
            if linkFormat != nil { throw error }
            printError("note: no links to the source: \(error)")
            return nil
        }
    }
}
