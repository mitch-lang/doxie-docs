import DoxieDocsCore
import Foundation

/// What the documentation needs to know about a `Package.swift`.
struct SwiftPackage {
    struct Target: Decodable {
        var name: String
        /// The name of the module.
        var c99name: String
        var path: String
        /// The files that belong to the target, relative to `path`.
        var sources: [String]
        /// For example, `library`, `test`, or `snippet`.
        var type: String
        /// `SwiftTarget` if it contains Swift code.
        var moduleType: String

        /// The files and directories that the target copies or processes, with their full paths. SwiftPM names each file of a
        /// directory that it processes.
        var resources: [Resource]?

        struct Resource: Decodable { var path: String }

        /// The resources as `Package.swift` declares them, also directories, relative to `path`.
        var declaredResources: [DeclaredResource] = []

        /// What does not belong to the target, relative to `path`.
        var excluded: [String] = []

        private enum CodingKeys: String, CodingKey { case name, c99name, path, sources, type, resources, moduleType = "module_type" }

        struct DeclaredResource {
            /// Relative to the directory of the target.
            var path: String
            /// SwiftPM leaves out what the target excludes from a directory that it processes, but copies all of one that it
            /// copies.
            var isProcessed: Bool
        }

        /// Whether `@Snippet` finds code in it.
        var isSwiftModule: Bool { moduleType == "SwiftTarget" && !["test", "snippet"].contains(type) }
    }

    private struct Description: Decodable { var targets: [Target] }

    /// The part of `Package.swift` that the description leaves out.
    private struct Manifest: Decodable {
        var targets: [Target]

        struct Target: Decodable {
            var name: String
            var exclude: [String]?
            var resources: [Resource]?

            struct Resource: Decodable {
                var path: String
                /// Such as `process`, with its options.
                var rule: [String: Options]?

                struct Options: Decodable { init(from decoder: any Decoder) {} }
            }
        }
    }

    static func exists(in root: URL) -> Bool { FileManager.default.fileExists(atPath: root.appendingPathComponent("Package.swift").path) }

    let root: URL
    /// In the order of `Package.swift`.
    let targets: [Target]
    /// The targets that SwiftPM leaves out, with a warning, because it finds no files for them.
    let emptyTargets: [String]

    /// Takes a moment, because SwiftPM compiles `Package.swift`. It may also have to download the dependencies.
    init(root: URL, log: FileHandle) throws {
        func decode<Value: Decodable>(_ type: Value.Type, _ command: String...) throws -> Value {
            try JSONDecoder().decode(type, from: Data(output(of: ["swift", "package"] + command, in: root, log: log).utf8))
        }
        let manifest = try decode(Manifest.self, "dump-package")
        let described = try decode(Description.self, "describe", "--type", "json").targets
        self.root = root
        // SwiftPM describes them in another order than the one of 'Package.swift'.
        targets = manifest.targets.compactMap { declared in
            guard var target = described.first(where: { $0.name == declared.name }) else { return nil }
            target.excluded = declared.exclude ?? []
            target.declaredResources = declared.resources?.map { .init(path: $0.path, isProcessed: $0.rule?["process"] != nil) } ?? []
            return target
        }
        emptyTargets = manifest.targets.map(\.name).filter { name in !described.contains { $0.name == name } }
    }

    /// The catalogs in the directory of `target`, except those that it excludes or that belong to a target further down.
    func catalogs(of target: Target) -> [URL] {
        let directory = root.appending(target.path)
        let inner = targets.map { root.appending($0.path) }.filter { directory.contains($0) && !$0.contains(directory) }
        let others = inner + target.excluded.map(directory.appending)
        return contents(of: directory).catalogs.filter { catalog in !others.contains { $0.contains(catalog) } }
    }
}
