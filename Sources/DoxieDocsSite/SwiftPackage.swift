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

        var declared: DeclaredResources { DeclaredResources(directory: path, resources: declaredResources, excluded: excluded) }

        /// Whether `@Snippet` finds code in it.
        var isSwiftModule: Bool { moduleType == "SwiftTarget" && !["test", "snippet"].contains(type) }
    }

    /// The resources of a target as `Package.swift` declares them, which SwiftPM builds into it.
    struct DeclaredResources {
        /// The directory of the target, relative to the package.
        var directory: String
        var resources: [Target.DeclaredResource]
        /// Relative to `directory`.
        var excluded: [String]
    }

    /// The resources of the targets, which SwiftPM finds without the dependencies of the package, unlike the rest that `init`
    /// reads.
    static func declaredResources(in root: URL, log: FileHandle) throws -> [DeclaredResources] {
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(output(of: ["swift", "package", "dump-package"], in: root, log: log).utf8))
        return manifest.targets.compactMap { target in
            guard let resources = target.resources, !resources.isEmpty else { return nil }
            // Where SwiftPM looks for a target without a path: in the first of these directories that exists, in one with the name
            // of the target, or else, for the only target of its kind, in that directory itself. A package where neither is right
            // builds nothing.
            let parents = switch target.type {
            case "test": ["Tests", "Sources", "Source", "src", "srcs"]
            case "plugin": ["Plugins"]
            default: ["Sources", "Source", "src", "srcs"]
            }
            let isDirectory = { (path: String) in
                var isDirectory: ObjCBool = false
                return FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path, isDirectory: &isDirectory) && isDirectory.boolValue
            }
            let parent = parents.first(where: isDirectory) ?? parents[0]
            let directory = target.path ?? (isDirectory("\(parent)/\(target.name)") ? "\(parent)/\(target.name)" : parent)
            return DeclaredResources(directory: directory, resources: resources.map(\.declared), excluded: target.exclude ?? [])
        }
    }

    private struct Description: Decodable { var targets: [Target] }

    /// The part of `Package.swift` that the description leaves out.
    private struct Manifest: Decodable {
        var targets: [Target]

        struct Target: Decodable {
            var name: String
            /// Such as `regular` or `test`.
            var type: String
            var path: String?
            var exclude: [String]?
            var resources: [Resource]?

            struct Resource: Decodable {
                var path: String
                /// Such as `process`, with its options.
                var rule: [String: Options]?

                struct Options: Decodable { init(from decoder: any Decoder) {} }

                var declared: SwiftPackage.Target.DeclaredResource { .init(path: path, isProcessed: rule?["process"] != nil) }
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
            target.declaredResources = declared.resources?.map(\.declared) ?? []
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
