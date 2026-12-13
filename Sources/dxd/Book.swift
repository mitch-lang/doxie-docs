import ArgumentParser
import DoxieDocsSite
import Foundation

struct Book: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Make a book of the documentation listed in \(Configuration.fileName), for an EPUB or a PDF.",
        discussion: """
            Writes book.md in Pandoc's Markdown, with the pictures that it shows. The chapters are the articles, in the order \
            of the topic groups. A link to a page that the book leaves out leads to the website, if 'site_url' says where that \
            is.

            --epub and --pdf need Pandoc, and a PDF needs Typst as well. Diagrams become pictures with 'mmdc' from Mermaid's \
            command-line tool, or with 'npx'. In an EPUB, a reader in dark mode sees the dark variants of the pictures.

            Optional settings in \(Configuration.fileName):

              book:
                title: The Acme Book       # instead of 'site_name'
                author: Jane Doe
                cover: Docs/cover.png      # the cover of the EPUB
            """
    )

    @Option(help: "The configuration file.", completion: .file(extensions: ["yml", "yaml"]))
    var config = Configuration.fileName

    @Option(name: .shortAndLong, help: "The directory to write the book to. Defaults to 'book' next to the configuration file.", completion: .directory)
    var output: String?

    @Flag(help: "Also make chapters of the pages of symbols.")
    var symbols = false

    @Flag(help: "Make book.epub with Pandoc.")
    var epub = false

    @Flag(help: "Make book.pdf with Pandoc and Typst.")
    var pdf = false

    @Flag(help: "Fail if there is any warning, such as a broken link.")
    var strict = false

    func run() throws {
        let config = URL(fileURLWithPath: config)
        let root = config.deletingLastPathComponent()
        let output = output.map { URL(fileURLWithPath: $0) } ?? root.appendingPathComponent("book")
        let builder = SiteBuilder(root: root, configuration: try Configuration(contentsOf: config), configurationFile: config)

        let options = SiteBuilder.BookOptions(symbols: symbols, epub: epub, pdf: pdf)
        let outcome = try builder.buildBook(to: output, strict: strict, options: options)
        outcome.errors.forEach(printError)
        outcome.warnings.forEach { printError("warning: \($0)") }
        if outcome.pages == 0 { throw ExitCode.failure }
        let files = ["book.md"] + (epub ? ["book.epub"] : []) + (pdf ? ["book.pdf"] : [])
        print("\(output.lastPathComponent): \(outcome.pages) chapter\(outcome.pages == 1 ? "" : "s") in \(files.joined(separator: ", "))")
    }
}
