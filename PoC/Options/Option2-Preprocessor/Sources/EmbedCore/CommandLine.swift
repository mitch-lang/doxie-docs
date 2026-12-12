import Foundation

/// `tool <catalog> --output <path> [--name value]...`
public struct Options {
    public var catalog: URL
    public var output: URL
    private var values: [String: [String]] = [:]

    public init(_ arguments: [String], usage: String) {
        var positional: [String] = []
        var rest = arguments.dropFirst()[...]
        while let argument = rest.popFirst() {
            if argument.hasPrefix("--") {
                guard let value = rest.popFirst() else { Self.fail("\(argument) needs a value\n\(usage)") }
                values[argument, default: []].append(value)
            } else {
                positional.append(argument)
            }
        }
        guard positional.count == 1, let output = values["--output"]?.last else { Self.fail(usage) }
        self.catalog = URL(fileURLWithPath: positional[0])
        self.output = URL(fileURLWithPath: output)
    }

    public subscript(name: String) -> String? { values[name]?.last }
    public func all(_ name: String) -> [String] { values[name] ?? [] }
    public var sourceRoot: URL { URL(fileURLWithPath: self["--source-root"] ?? ".") }

    public static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}

extension CatalogEmbedder {
    /// Runs the embedder and exits with a nonzero status if any directive could not be resolved.
    public func run(_ options: Options) {
        do {
            let diagnostics = try embed(catalog: options.catalog, into: options.output)
            if !diagnostics.isEmpty { Options.fail(diagnostics.joined(separator: "\n")) }
        } catch {
            Options.fail("error: \(error)")
        }
    }
}
