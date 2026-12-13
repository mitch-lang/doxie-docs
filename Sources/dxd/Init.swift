import ArgumentParser
import DoxieDocsSite
import Foundation

struct Init: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Create \(Configuration.fileName), the file that describes a website.",
        discussion: """
            Lists the documentation that is already there: the targets of a Swift package, and other documentation catalogs. \
            If there is none, this also creates a small catalog to start with.
            """
    )

    @Argument(help: "The directory of the project. Created if it does not exist.", completion: .directory)
    var directory = "."

    func run() throws {
        let root = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for file in try Starter(root: root).create() { print("wrote \(file)") }
        print("Run 'dxd serve'\(directory == "." ? "" : " in \(directory)") to look at the site.")
    }
}
