import EmbedCore

let options = Options(CommandLine.arguments, usage: """
    usage: embed-source <catalog.docc> --output <generated.docc> [--source-root <dir>] [--source-url <url>]
    """)
let files = FileSource(root: options.sourceRoot)
CatalogEmbedder(sourceURL: options["--source-url"], resolve: files.excerpt).run(options)
