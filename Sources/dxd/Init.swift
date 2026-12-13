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
        let starter = Starter(root: root)
        let files = try starter.create { printError("warning: \($0)") }
        for file in files { print("wrote \(file)") }
        print("Run 'dxd serve'\(directory == "." ? "" : " in \(directory)") to look at the site.")
        if files.contains(Starter.workflowFile) {
            print("To publish it, choose 'GitHub Actions' as the source under Pages in the settings of the repository.")
            print("The workflow publishes the site whenever you push to '\(starter.branch)'.")
        } else if let workflow = starter.pagesWorkflow() {
            print("\(workflow) already publishes on GitHub Pages, or cannot be read, so there is no workflow for this site.")
        }
    }
}
