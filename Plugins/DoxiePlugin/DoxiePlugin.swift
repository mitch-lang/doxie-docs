import Foundation
import PackagePlugin

/// `swift package doxie` runs the tool with the modules that the package manifest declares.
@main
struct DoxiePlugin: CommandPlugin {
    func performCommand(context: PluginContext, arguments: [String]) async throws {
        let modules = context.package.targets(ofType: SwiftSourceModuleTarget.self).filter { $0.kind != .test }
        let process = Process()
        process.executableURL = try context.tool(named: "doxie").url
        process.arguments = ["--root", context.package.directoryURL.path]
            + modules.flatMap { ["--module", "\($0.moduleName)=\($0.directoryURL.path)"] }
            + arguments
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw Failure() }
    }

    struct Failure: Error, CustomStringConvertible {
        let description = "doxie failed; see the messages above"
    }
}
