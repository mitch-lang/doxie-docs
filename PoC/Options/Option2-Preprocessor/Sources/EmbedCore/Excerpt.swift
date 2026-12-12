import Foundation

/// A piece of a source file, ready to be shown.
public struct Excerpt: Equatable {
    /// Path as written in documentation, relative to the source root.
    public var path: String
    public var code: [String]
    /// One-based, inclusive line range in the original file.
    public var lines: ClosedRange<Int>

    /// Trims blank edges, drops `// snippet.` markers, and removes common indentation.
    public init(path: String, rawLines: ArraySlice<String>) throws(EmbedError) {
        let isNoise = { (line: String) in line.allSatisfy(\.isWhitespace) || marker(in: line) != nil }
        guard let first = rawLines.firstIndex(where: { !isNoise($0) }), let last = rawLines.lastIndex(where: { !isNoise($0) }) else {
            throw EmbedError("nothing to show in '\(path)': the selected lines are empty")
        }
        self.path = path
        self.lines = (first + 1)...(last + 1)
        self.code = removingCommonIndentation(rawLines[first...last].filter { marker(in: $0) == nil })
    }
}

private func removingCommonIndentation(_ lines: [String]) -> [String] {
    let indents = lines.filter { !$0.allSatisfy(\.isWhitespace) }.map { $0.prefix { $0 == " " || $0 == "\t" } }
    guard var common = indents.first else { return lines }
    for indent in indents { common = Substring(common.commonPrefix(with: indent)) }
    return lines.map { $0.hasPrefix(common) ? String($0.dropFirst(common.count)) : "" }
}

/// Returns `name` for a line that only contains `// snippet.name`. The syntax is a strict subset of DocC's.
private func marker(in line: String) -> String? {
    line.wholeMatch(of: /\s*\/\/\s*snippet\.([\w-]+)\s*/).map { String($0.1) }
}

/// Reads whole files, named regions, and line ranges below `root`.
public struct FileSource {
    public let root: URL
    public init(root: URL) { self.root = root }

    public static func lines(of url: URL, shownAs path: String) throws(EmbedError) -> [String] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw EmbedError("cannot read source file '\(path)' (looked in \(url.standardizedFileURL.path))")
        }
        // "\r\n" is a single Character in Swift.
        return text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" }.map(String.init)
    }

    public func excerpt(for arguments: [String: String]) throws(EmbedError) -> Excerpt {
        guard let path = arguments["path"] else { throw EmbedError("missing argument 'path'") }
        if let unknown = arguments.keys.filter({ !["path", "slice", "lines"].contains($0) }).sorted().first {
            throw EmbedError("unknown argument '\(unknown)'")
        }
        let lines = try Self.lines(of: root.appendingPathComponent(path), shownAs: path)
        switch (arguments["slice"], arguments["lines"]) {
        case (nil, nil): return try Excerpt(path: path, rawLines: lines[...])
        case (let slice?, nil): return try Excerpt(path: path, rawLines: region(slice, in: lines, path: path))
        case (nil, let range?): return try Excerpt(path: path, rawLines: lineRange(range, in: lines, path: path))
        case (_?, _?): throw EmbedError("use either 'slice' or 'lines', not both")
        }
    }

    private func region(_ name: String, in lines: [String], path: String) throws(EmbedError) -> ArraySlice<String> {
        var regions: [String: ArraySlice<String>] = [:]
        var open: (name: String, line: Int)?
        for (index, line) in lines.enumerated() {
            guard let found = marker(in: line) else { continue }
            if found == "end" {
                guard let region = open else { throw EmbedError("\(path):\(index + 1) has 'snippet.end' without an open region") }
                regions[region.name] = lines[(region.line + 1)..<index]
                open = nil
            } else if let region = open {
                throw EmbedError("region '\(found)' starts at \(path):\(index + 1) before '\(region.name)' has ended")
            } else if regions[found] != nil {
                throw EmbedError("duplicate region '\(found)' at \(path):\(index + 1)")
            } else {
                open = (found, index)
            }
        }
        if let open { throw EmbedError("region '\(open.name)' at \(path):\(open.line + 1) has no 'snippet.end'") }
        guard let region = regions[name] else {
            let known = regions.isEmpty ? "the file has none" : "found: \(regions.keys.sorted().joined(separator: ", "))"
            throw EmbedError("no region '\(name)' in '\(path)'; \(known)")
        }
        return region
    }

    private func lineRange(_ text: String, in lines: [String], path: String) throws(EmbedError) -> ArraySlice<String> {
        guard let match = text.wholeMatch(of: /(\d+)-(\d+)/), let first = Int(match.1), let last = Int(match.2) else {
            throw EmbedError("invalid line range '\(text)'; expected for example \"20-35\"")
        }
        let count = lines.last == "" ? lines.count - 1 : lines.count
        guard first >= 1, first <= last, last <= count else {
            throw EmbedError("line range \(text) is outside '\(path)', which has \(count) lines")
        }
        return lines[(first - 1)..<last]
    }
}
