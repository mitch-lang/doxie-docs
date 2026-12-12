import EmbedCore
import SymbolIndex

let options = Options(CommandLine.arguments, usage: """
    usage: embed-symbols <catalog.docc> --output <generated.docc> [--source-root <dir>] [--module <Name>=<dir>]... [--source-url <url>]
    """)

var modules = SymbolIndex.packageModules(root: options.sourceRoot)
for definition in options.all("--module") {
    let parts = definition.split(separator: "=", maxSplits: 1).map(String.init)
    guard parts.count == 2 else { Options.fail("--module expects <Name>=<dir>") }
    modules[parts[0]] = parts[1]
}

let files = FileSource(root: options.sourceRoot)
do {
    let index = try SymbolIndex(root: options.sourceRoot, modules: modules)
    CatalogEmbedder(sourceURL: options["--source-url"]) { arguments throws(EmbedError) in
        arguments["path"] == nil ? try index.excerpt(for: arguments) : try files.excerpt(for: arguments)
    }.run(options)
} catch {
    Options.fail("error: \(error)")
}
