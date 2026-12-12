import Foundation
import PackagePlugin

/// `swift package dxd` generates snippets for the modules that the package manifest declares.
@main
struct DoxieDocsPlugin: CommandPlugin {
    func performCommand(context: PluginContext, arguments: [String]) async throws {
        if arguments.first == "build" {
            throw Failure(description: "'dxd build' compiles the package, which a plugin cannot do; install the dxd command and run it directly")
        }
        let options = arguments.first == "snippets" ? arguments.dropFirst() : arguments[...]
        let modules = context.package.targets(ofType: SwiftSourceModuleTarget.self).filter { $0.kind != .test }
        let process = Process()
        process.executableURL = try context.tool(named: "dxd").url
        process.arguments = ["snippets", "--root", context.package.directoryURL.path]
            + modules.flatMap { ["--module", "\($0.moduleName)=\($0.directoryURL.path)"] }
            + options
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw Failure(description: "dxd failed; see the messages above") }
    }

    struct Failure: Error, CustomStringConvertible {
        var description: String
    }
}
