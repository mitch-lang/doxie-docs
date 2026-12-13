import Foundation

/// A piece of a source file, ready to be shown.
struct Excerpt: Equatable {
    var file: URL
    var code: [String]
    /// One-based, inclusive line range in the original file.
    var lines: ClosedRange<Int>

    /// Trims blank edges, drops `// snippet.` markers, and removes common indentation.
    /// - Parameter firstLine: One-based line in `file` at which index 0 of the collection behind `rawLines` lies.
    init(file: URL, rawLines: ArraySlice<String>, firstLine: Int = 1) throws(DoxieDocsError) {
        let isNoise = { (line: String) in line.allSatisfy(\.isWhitespace) || marker(in: line) != nil }
        guard let first = rawLines.firstIndex(where: { !isNoise($0) }), let last = rawLines.lastIndex(where: { !isNoise($0) }) else {
            throw DoxieDocsError("nothing to show: the selected lines are empty")
        }
        self.file = file
        self.lines = (first + firstLine)...(last + firstLine)
        self.code = removingCommonIndentation(rawLines[first...last].filter { marker(in: $0) == nil })
    }
}

private func removingCommonIndentation(_ lines: [String]) -> [String] {
    let indents = lines.filter { !$0.allSatisfy(\.isWhitespace) }.map { $0.prefix { $0 == " " || $0 == "\t" } }
    guard var common = indents.first else { return lines }
    for indent in indents { common = Substring(common.commonPrefix(with: indent)) }
    return lines.map { $0.hasPrefix(common) ? String($0.dropFirst(common.count)) : "" }
}

/// Returns `name` for a line that only contains `// snippet.name`.
private func marker(in line: String) -> String? {
    line.wholeMatch(of: /\s*\/\/\s*snippet\.([\w-]+)\s*/).map { String($0.1) }
}

extension Excerpt {
    /// Reads a whole file, a named region, or a line range.
    /// - Parameter path: The file as the author wrote it, for messages.
    init(of selection: Reference.Selection, in file: URL, path: String, style: SnippetStyle = SnippetStyle()) throws(DoxieDocsError) {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else {
            throw DoxieDocsError("cannot read '\(path)' (looked in \(file.standardizedFileURL.path))")
        }
        let lines = splitLines(text.styled(style, swift: file.pathExtension == "swift"))
        let selected = switch selection {
        case .all: lines[...]
        case .region(let name): try region(name, in: lines, path: path)
        case .lines(let first, let last): try range(first, last, in: lines, path: path)
        }
        try self.init(file: file, rawLines: selected)
    }
}

private func region(_ name: String, in lines: [String], path: String) throws(DoxieDocsError) -> ArraySlice<String> {
    var regions: [String: ArraySlice<String>] = [:]
    var open: (name: String, line: Int)?
    for (index, line) in lines.enumerated() {
        guard let found = marker(in: line) else { continue }
        if found == "end" {
            guard let region = open else { throw DoxieDocsError("\(path):\(index + 1) has 'snippet.end' without an open region") }
            regions[region.name] = lines[(region.line + 1)..<index]
            open = nil
        } else if let region = open {
            throw DoxieDocsError("region '\(found)' starts at \(path):\(index + 1) before '\(region.name)' has ended")
        } else if regions[found] != nil {
            throw DoxieDocsError("duplicate region '\(found)' at \(path):\(index + 1)")
        } else {
            open = (found, index)
        }
    }
    if let open { throw DoxieDocsError("region '\(open.name)' at \(path):\(open.line + 1) has no 'snippet.end'") }
    guard let region = regions[name] else {
        let known = regions.isEmpty ? "the file has none" : "found: \(regions.keys.sorted().joined(separator: ", "))"
        throw DoxieDocsError("no region '\(name)' in '\(path)'; \(known)")
    }
    return region
}

private func range(_ first: Int, _ last: Int, in lines: [String], path: String) throws(DoxieDocsError) -> ArraySlice<String> {
    let count = lines.last == "" ? lines.count - 1 : lines.count
    guard first >= 1, first <= last, last <= count else {
        throw DoxieDocsError("lines \(first)-\(last) are outside '\(path)', which has \(count) lines")
    }
    return lines[(first - 1)..<last]
}
