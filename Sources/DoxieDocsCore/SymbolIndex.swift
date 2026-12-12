import Foundation

/// The declarations of a set of modules, found by parsing rather than compiling.
struct SymbolIndex {
    private(set) var declarations: [Declaration] = []
    private let root: URL

    /// - Parameters:
    ///   - sources: The files of a module. By default, all files in its directory.
    ///   - root: Files in messages are relative to this directory.
    init(modules: [String: URL], sources: [String: [URL]] = [:], root: URL) throws(DoxieDocsError) {
        self.root = root
        for (module, directory) in modules.sorted(by: { $0.key < $1.key }) {
            for url in sources[module] ?? contents(of: directory).files where url.pathExtension == "swift" {
                guard let text = try? String(contentsOf: url, encoding: .utf8) else { throw DoxieDocsError("cannot read \(url.path)") }
                let file = SourceFile(url: url, text: text)
                declarations += DeclarationCollector(module: module, modules: Set(modules.keys), file: file).declarations
            }
        }
    }

    /// Returns the only match. Zero or several matches are errors that list what to write instead.
    func resolve(_ symbol: String) throws(DoxieDocsError) -> Declaration {
        let query = try Query(symbol)
        let matches = declarations.filter(query.matches)
        if matches.count == 1 { return matches[0] }
        func list(_ candidates: [Declaration]) -> String {
            candidates.map { "\n  \($0.reference)  (\(path(of: $0.file.url, in: root)):\($0.line))" }.joined()
        }
        if matches.isEmpty {
            // The same name elsewhere, or a typo: at most one edit per three characters.
            let similar = declarations.filter { $0.name.difference(from: query.name).count <= query.name.count / 3 }
            throw DoxieDocsError("no declaration matches '\(symbol)'" + (similar.isEmpty ? "" : "; did you mean:" + list(similar)))
        }
        // For example both branches of an #if. No spelling of the symbol can tell these apart.
        if Set(matches.map(\.reference)).count < matches.count {
            throw DoxieDocsError("'\(symbol)' is declared more than once; mark one with '// snippet.<name>' and use its file instead:" + list(matches))
        }
        throw DoxieDocsError("'\(symbol)' is ambiguous; use one of:" + list(matches))
    }
}

/// The files below `directory` in a stable order, and the documentation catalogs among them. Skips hidden files.
///
/// The content of a catalog is not listed: code in there belongs to a tutorial, not to the module.
package func contents(of directory: URL) -> (files: [URL], catalogs: [URL]) {
    let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
    var found: (files: [URL], catalogs: [URL]) = ([], [])
    while let url = enumerator?.nextObject() as? URL {
        if url.pathExtension == "docc" {
            enumerator?.skipDescendants()
            found.catalogs.append(url)
        } else if !isDirectory(url) {
            found.files.append(url)
        }
    }
    return (found.files.sorted { $0.path < $1.path }, found.catalogs.sorted { $0.path < $1.path })
}

/// The path of `url` relative to `root`, or its full path if it lies elsewhere.
package func path(of url: URL, in root: URL) -> String {
    func relative(_ url: URL, _ root: URL) -> String? {
        url.path.hasPrefix(root.path + "/") ? String(url.path.dropFirst(root.path.count + 1)) : nil
    }
    // Foundation lists the files of a directory without the symbolic links in its path. The file itself can still be one.
    let resolved = url.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(url.lastPathComponent)
    return relative(url.standardizedFileURL, root.standardizedFileURL) ?? relative(resolved, root.resolvingSymlinksInPath())
        ?? url.standardizedFileURL.path
}

package func isDirectory(_ url: URL) -> Bool {
    var result: ObjCBool = false
    return FileManager.default.fileExists(atPath: url.path, isDirectory: &result) && result.boolValue
}

/// `[Module.][Type.]name`, optionally with `(label:)` or `(label: Type)` and `-> Type`.
struct Query {
    var path: [String]
    var name: String
    var parameters: [(label: String, type: String?)]?
    var returnType: String?

    init(_ text: String) throws(DoxieDocsError) {
        guard let match = withoutBackticks(text).wholeMatch(of: /\s*([^\s(]+)\s*(?:\((.*)\))?\s*(?:->\s*(.+?))?\s*/) else {
            throw DoxieDocsError("cannot read the symbol '\(text)'")
        }
        path = match.1.split(separator: ".").map(String.init)
        guard let name = path.popLast() else { throw DoxieDocsError("cannot read the symbol '\(text)'") }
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

    private static func normalized(_ type: some StringProtocol) -> String { String(type.filter { !$0.isWhitespace && $0 != "`" }) }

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
