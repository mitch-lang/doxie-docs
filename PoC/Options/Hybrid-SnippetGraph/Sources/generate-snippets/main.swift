import EmbedCore
import SnippetGraph
import SymbolIndex

let options = Options(CommandLine.arguments, usage: """
    usage: generate-snippets <catalog.docc> --output <snippets.symbols.json> [--source-root <dir>] [--module <Name>=<dir>]... [--source-url <url>]
    """)
var modules = SymbolIndex.packageModules(root: options.sourceRoot)
for definition in options.all("--module") {
    let parts = definition.split(separator: "=", maxSplits: 1).map(String.init)
    guard parts.count == 2 else { Options.fail("--module expects <Name>=<dir>") }
    modules[parts[0]] = parts[1]
}
let graph = SnippetGraph(files: FileSource(root: options.sourceRoot), sourceURL: options["--source-url"]) {
    try SymbolIndex(root: options.sourceRoot, modules: modules)
}
do {
    let diagnostics = try graph.write(for: options.catalog, to: options.output)
    if !diagnostics.isEmpty { Options.fail(diagnostics.joined(separator: "\n")) }
} catch {
    Options.fail("error: \(error)")
}
