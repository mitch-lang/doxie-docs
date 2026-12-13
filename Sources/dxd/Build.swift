import ArgumentParser
import DoxieDocsSite
import Foundation

struct Build: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Build a website from the documentation listed in \(Configuration.fileName).",
        discussion: """
            An example of \(Configuration.fileName). Paths are relative to it.

              site_name: Acme
              site_url: https://acme.github.io/kit
              docs:
                - catalog: Docs/Guide.docc          # articles only
                - target: AcmeAuth                  # articles and symbols of a target in Package.swift
                - archive: build/App.doccarchive    # already built, for example by Xcode
              theme:
                accent: "#7c3aed"                   # the color of links
                custom_dir: theme                   # your own templates and files
              extra_css: [theme/extra.css]

            The search needs 'pagefind' or 'npx'. 'search: false' turns it off.
            """
    )

    @Option(help: "The configuration file.", completion: .file(extensions: ["yml", "yaml"]))
    var config = Configuration.fileName

    @Option(name: .shortAndLong, help: "The directory to write the site to. Defaults to 'site' next to the configuration file.", completion: .directory)
    var output: String?

    @Option(help: "The address of the site, instead of 'site_url' in \(Configuration.fileName).")
    var siteURL: String?

    @Flag(help: "Fail if there is any warning, such as a broken link.")
    var strict = false

    func run() throws {
        let config = URL(fileURLWithPath: config)
        let root = config.deletingLastPathComponent()
        let output = output.map { URL(fileURLWithPath: $0) } ?? root.appendingPathComponent("site")
        var configuration = try Configuration(contentsOf: config)
        if let siteURL { try configuration.setSiteURL(siteURL) }
        let builder = SiteBuilder(root: root, configuration: configuration, configurationFile: config)

        let outcome = try builder.build(to: output, strict: strict)
        outcome.errors.forEach(printError)
        outcome.warnings.forEach { printError("warning: \($0)") }
        if outcome.pages == 0 { throw ExitCode.failure }
        print("\(output.lastPathComponent): \(outcome.pages) page\(outcome.pages == 1 ? "" : "s")")
    }
}
