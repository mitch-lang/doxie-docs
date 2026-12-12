import Foundation

/// Copies a catalog and replaces every `@Source` in its articles with a fenced code block.
public struct CatalogEmbedder {
    /// For example `https://github.com/org/repo/blob/<commit>`. Adds a line-range link below each block.
    public var sourceURL: String?
    public var resolve: ([String: String]) throws(EmbedError) -> Excerpt

    public init(sourceURL: String?, resolve: @escaping ([String: String]) throws(EmbedError) -> Excerpt) {
        self.sourceURL = sourceURL
        self.resolve = resolve
    }

    /// Returns one `file:line: error: message` per failure, and writes nothing if there are any.
    public func embed(catalog: URL, into output: URL) throws -> [String] {
        let files = FileManager.default
        guard catalog.pathExtension == "docc", output.pathExtension == "docc",
              output.standardizedFileURL != catalog.standardizedFileURL
        else { throw EmbedError("input and output must be two different '.docc' directories") }

        var diagnostics: [String] = []
        var articles: [String: String] = [:]
        for path in try files.subpathsOfDirectory(atPath: catalog.path).sorted() where path.hasSuffix(".md") || path.hasSuffix(".tutorial") {
            let url = catalog.appendingPathComponent(path)
            let (text, problems) = process(try String(contentsOf: url, encoding: .utf8))
            articles[path] = text
            diagnostics += problems.map { "\(url.path):\($0.line): error: \($0.message)" }
        }
        guard diagnostics.isEmpty else { return diagnostics }

        try? files.removeItem(at: output)
        try files.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.copyItem(at: catalog, to: output)
        for (path, text) in articles {
            try text.write(to: output.appendingPathComponent(path), atomically: true, encoding: .utf8)
        }
        return []
    }

    public func process(_ article: String) -> (text: String, problems: [(line: Int, message: String)]) {
        var lines = article.components(separatedBy: "\n")
        var problems: [(line: Int, message: String)] = []
        for (line, result) in findDirectives(named: "Source", in: lines).reversed() {
            do {
                let directive = try result.get()
                let block = render(try resolve(directive.arguments))
                lines.replaceSubrange(directive.lines, with: block.map { $0.isEmpty ? "" : directive.indentation + $0 })
            } catch {
                problems.insert((line + 1, "\(error)"), at: 0)
            }
        }
        return (lines.joined(separator: "\n"), problems)
    }

    private func render(_ excerpt: Excerpt) -> [String] {
        // Code may itself contain ``` (doc comments do), so the fence must be longer than any run inside it.
        let longestRun = excerpt.code.joined(separator: "\n").matches(of: /`+/).map(\.0.count).max() ?? 0
        let fence = String(repeating: "`", count: max(3, longestRun + 1))
        let block = ["\(fence)\((excerpt.path as NSString).pathExtension)"] + excerpt.code + [fence]
        return sourceURL.map { block + ["", excerpt.link(base: $0)] } ?? block
    }
}

extension Excerpt {
    /// A Markdown link to the exact lines.
    public func link(base: String) -> String {
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        let name = (path as NSString).lastPathComponent
        return "[\(name), lines \(lines.lowerBound)–\(lines.upperBound)](\(base)/\(encoded)#L\(lines.lowerBound)-L\(lines.upperBound))"
    }
}
