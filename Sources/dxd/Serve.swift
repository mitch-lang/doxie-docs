import ArgumentParser
import DoxieDocsSite
import Foundation

struct Serve: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Show the website in your browser while you work on it.",
        discussion: """
            Builds the site again whenever an article, the code, the theme, or \(Configuration.fileName) changes, and loads the \
            page in the browser again. If that fails, the page shows why. Only this computer can open the address, and the \
            directory that 'dxd build' writes to does not change.
            """
    )

    @Option(help: "The configuration file.", completion: .file(extensions: ["yml", "yaml"]))
    var config = Configuration.fileName

    @Option(name: .shortAndLong, help: "The port in the address.")
    var port: UInt16 = 8000

    func run() throws {
        try Preview(configuration: URL(fileURLWithPath: config), port: port) { message in
            // Not 'print', which keeps the text for later if this is not a terminal.
            FileHandle.standardOutput.write(Data((message + "\n").utf8))
        }.run()
    }
}
