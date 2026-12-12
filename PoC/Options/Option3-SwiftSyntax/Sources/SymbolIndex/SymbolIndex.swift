import EmbedCore
import Foundation

/// Every declaration of a set of modules, found by parsing rather than compiling.
public struct SymbolIndex {
    public private(set) var declarations: [Declaration] = []

    /// - Parameter modules: Module name to source directory, relative to `root` or absolute.
    public init(root: URL, modules: [String: String]) throws(EmbedError) {
        for (module, directory) in modules.sorted(by: { $0.key < $1.key }) {
            let base = directory.hasPrefix("/") ? URL(fileURLWithPath: directory) : root.appendingPathComponent(directory)
            guard let paths = FileManager.default.subpaths(atPath: base.path) else {
                throw EmbedError("cannot read the sources of module '\(module)' at \(base.path)")
            }
            for path in paths.sorted() where path.hasSuffix(".swift") {
                let shown = "\(directory)/\(path)"
                guard let text = try? String(contentsOf: base.appendingPathComponent(path), encoding: .utf8) else {
                    throw EmbedError("cannot read '\(shown)'")
                }
                let file = SourceFile(path: shown, text: text)
                declarations += DeclarationCollector(module: module, modules: Set(modules.keys), file: file).declarations
            }
        }
    }

    /// Treats every directory in `Sources/` as a module, which is SwiftPM's default layout.
    public static func packageModules(root: URL) -> [String: String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Sources").path)) ?? []
        return Dictionary(uniqueKeysWithValues: names.filter { !$0.hasPrefix(".") }.map { ($0, "Sources/\($0)") })
    }

    public func excerpt(for arguments: [String: String]) throws(EmbedError) -> Excerpt {
        guard let symbol = arguments["symbol"] else { throw EmbedError("missing argument 'symbol'") }
        if let unknown = arguments.keys.filter({ !["symbol", "content"].contains($0) }).sorted().first {
            throw EmbedError("unknown argument '\(unknown)'")
        }
        return try resolve(symbol).excerpt(content: arguments["content"] ?? "declaration")
    }

    /// Returns the only match. Zero or several matches are errors that list what to write instead.
    public func resolve(_ symbol: String) throws(EmbedError) -> Declaration {
        let query = try Query(symbol)
        let matches = declarations.filter(query.matches)
        if matches.count == 1 { return matches[0] }
        func list(_ candidates: [Declaration]) -> String {
            candidates.map { "\n  \($0.reference)  (\($0.location))" }.joined()
        }
        if matches.isEmpty {
            // Same name elsewhere, or a typo: at most one edit per three characters.
            let similar = declarations.filter { $0.name.difference(from: query.name).count <= query.name.count / 3 }
            throw EmbedError("no declaration matches '\(symbol)'" + (similar.isEmpty ? "" : "; did you mean:" + list(similar)))
        }
        throw EmbedError("'\(symbol)' is ambiguous; use one of:" + list(matches))
    }
}

/// `[Module.][Type.]name`, optionally with `(label:)` or `(label: Type)` and `-> Type`.
struct Query {
    var path: [String]
    var name: String
    var parameters: [(label: String, type: String?)]?
    var returnType: String?

    init(_ text: String) throws(EmbedError) {
        guard let match = text.wholeMatch(of: /\s*([^\s(]+)\s*(?:\((.*)\))?\s*(?:->\s*(.+?))?\s*/) else {
            throw EmbedError("cannot parse the symbol '\(text)'")
        }
        path = match.1.split(separator: ".").map(String.init)
        guard let name = path.popLast() else { throw EmbedError("cannot parse the symbol '\(text)'") }
        self.name = name
        returnType = match.3.map(Self.normalized)
        parameters = match.2.map { Self.parameters($0) }
    }

    func matches(_ declaration: Declaration) -> Bool {
        guard declaration.name == name, declaration.scope == path || [declaration.module] + declaration.scope == path else { return false }
        if let returnType, declaration.returnType.map(Self.normalized) != returnType { return false }
        guard let parameters else { return true }
        guard let declared = declaration.parameters, declared.count == parameters.count else { return false }
        return zip(parameters, declared).allSatisfy { wanted, actual in
            wanted.label == actual.label && (wanted.type == nil || wanted.type == Self.normalized(actual.type))
        }
    }

    private static func normalized(_ type: some StringProtocol) -> String { String(type.filter { !$0.isWhitespace }) }

    /// `with:at:` has labels only; `with: Credentials, at: Date` also has types.
    private static func parameters(_ text: Substring) -> [(label: String, type: String?)] {
        if text.allSatisfy(\.isWhitespace) { return [] }
        if text.wholeMatch(of: /(?:\w+:)+/) != nil { return text.split(separator: ":").map { (String($0), nil) } }
        var depth = 0
        var pieces: [String] = [""]
        var previous: Character = " "
        for character in text {
            if "([<".contains(character) { depth += 1 }
            if ")]>".contains(character), !(character == ">" && previous == "-") { depth -= 1 }
            if character == ",", depth == 0 { pieces.append("") } else { pieces[pieces.count - 1].append(character) }
            previous = character
        }
        return pieces.map { piece in
            let parts = piece.split(separator: ":", maxSplits: 1)
            return (parts[0].trimmingCharacters(in: .whitespaces), parts.count > 1 ? normalized(parts[1]) : nil)
        }
    }
}
