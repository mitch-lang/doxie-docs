import ArgumentParser
import DoxieDocsCore
import Foundation

@main
struct DXD: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "dxd",
        abstract: "Shows production Swift code in DocC articles, and builds websites from DocC documentation.",
        version: doxieDocsVersion,
        subcommands: [Snippets.self, Init.self, Serve.self, Build.self, Book.self],
        defaultSubcommand: Snippets.self
    )
}

func printError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}
