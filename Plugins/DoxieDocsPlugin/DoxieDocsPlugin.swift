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
        // Targets can leave files out, and share a directory. The files of other targets are in the list too, as 'unknown'.
        let files = Dictionary(uniqueKeysWithValues: modules.map { module in
            (module.moduleName, module.sourceFiles.filter { $0.type == .source }.map(\.url.path))
        })
        let sources = context.pluginWorkDirectoryURL.appendingPathComponent("sources.json")
        try JSONEncoder().encode(files).write(to: sources)

        let process = Process()
        process.executableURL = try context.tool(named: "dxd").url
        process.arguments = ["snippets", "--root", context.package.directoryURL.path, "--sources", sources.path]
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
