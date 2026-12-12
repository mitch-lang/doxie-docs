import EmbedCore
import Foundation
import SymbolIndex

/// Resolves the native `@Snippet(path:)` references of a catalog against production sources and writes them as a
/// snippet symbol graph, the format that `snippet-extract` produces. The articles themselves are not touched.
///
/// A path is a file or a symbol, optionally followed by `#` and what to show:
///
///     Sources/Auth/SessionManager.swift            SessionManager.restoreSession()
///     Sources/Auth/SessionManager.swift#restore    SessionManager.restoreSession()#body
///     Sources/Auth/SessionManager.swift#L20-L35    SessionManager.restoreSession()#signature
public struct SnippetGraph {
    public var files: FileSource
    public var symbols: () throws -> SymbolIndex
    public var sourceURL: String?

    public init(files: FileSource, sourceURL: String?, symbols: @escaping () throws -> SymbolIndex) {
        self.files = files
        self.sourceURL = sourceURL
        self.symbols = symbols
    }

    /// Returns one `file:line: error: message` per failure. In that case there is no file at `output` afterwards, so
    /// that DocC reports unresolved snippets instead of silently showing old code.
    public func write(for catalog: URL, to output: URL) throws -> [String] {
        try? FileManager.default.removeItem(at: output)
        var excerpts: [String: Excerpt] = [:]
        var diagnostics: [String] = []
        var index: SymbolIndex?

        for article in try FileManager.default.subpathsOfDirectory(atPath: catalog.path).sorted()
        where article.hasSuffix(".md") || article.hasSuffix(".tutorial") {
            let url = catalog.appendingPathComponent(article)
            let lines = try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n")
            for (line, result) in findDirectives(named: "Snippet", in: lines) {
                do {
                    let arguments = try result.get().arguments
                    guard let path = arguments["path"] else { throw EmbedError("missing argument 'path'") }
                    guard arguments["slice"] == nil else { throw EmbedError("write '\(path)#\(arguments["slice"]!)' instead of using 'slice'") }
                    if excerpts[path] != nil { continue }
                    let parts = path.split(separator: "#", maxSplits: 1).map(String.init)
                    let selector = parts.count > 1 ? parts[1] : nil
                    if parts[0].contains("/") {
                        excerpts[path] = try files.excerpt(for: Self.fileArguments(path: parts[0], selector: selector))
                    } else {
                        if index == nil { index = try symbols() }
                        excerpts[path] = try index!.excerpt(for: ["symbol": parts[0], "content": selector ?? "declaration"])
                    }
                } catch {
                    diagnostics.append("\(url.path):\(line + 1): error: \(error)")
                }
            }
        }
        guard diagnostics.isEmpty else { return diagnostics }
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encode(excerpts).write(to: output, options: .atomic)
        return []
    }

    private static func fileArguments(path: String, selector: String?) -> [String: String] {
        guard let selector else { return ["path": path] }
        if let range = selector.wholeMatch(of: /L(\d+)-L(\d+)/) { return ["path": path, "lines": "\(range.1)-\(range.2)"] }
        return ["path": path, "slice": selector]
    }

    private func encode(_ excerpts: [String: Excerpt]) throws -> Data {
        let snippets = excerpts.sorted { $0.key < $1.key }.map { path, excerpt -> [String: Any] in
            let explanation = sourceURL.map { [["text": excerpt.link(base: $0)]] } ?? []
            return [
                "kind": ["identifier": "swift.snippet", "displayName": "Snippet"],
                "identifier": ["precise": "$snippet__\(path)", "interfaceLanguage": "swift"],
                "pathComponents": ["Snippets"] + path.split(separator: "/").map(String.init),
                "names": ["title": path],
                "docComment": ["lines": explanation],
                "accessLevel": "public",
                "snippet": ["language": (excerpt.path as NSString).pathExtension, "lines": excerpt.code, "slices": [String: Any]()] as [String: Any],
            ]
        }
        return try JSONSerialization.data(withJSONObject: [
            "metadata": ["formatVersion": ["major": 0, "minor": 1, "patch": 0], "generator": "generate-snippets"] as [String: Any],
            "module": ["name": "Snippets", "platform": [String: Any](), "isVirtual": true] as [String: Any],
            "symbols": snippets,
            "relationships": [Any](),
        ] as [String: Any], options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes])
    }
}
