import Foundation
import SwiftParser

/// A piece of a source file, ready to be shown.
struct Excerpt: Equatable {
    var file: URL
    var code: [String]
    /// One-based, inclusive line range in the original file.
    var lines: ClosedRange<Int>

    /// Trims blank edges, drops `// snippet.` markers, and removes common indentation.
    /// - Parameters:
    ///   - rawLines: The lines as they are in the file, which decide where the markers are.
    ///   - shownLines: The same lines, with the same indices, as they are shown. By default `rawLines`.
    ///   - firstLine: One-based line in `file` at which index 0 of the collection behind `rawLines` lies.
    init(file: URL, rawLines: ArraySlice<String>, shownLines: ArraySlice<String>? = nil, firstLine: Int = 1) throws(DoxieDocsError) {
        let shown = shownLines ?? rawLines
        let isNoise = { (index: Int) in shown[index].allSatisfy(\.isWhitespace) || marker(in: rawLines[index]) != nil }
        guard let first = rawLines.indices.first(where: { !isNoise($0) }), let last = rawLines.indices.last(where: { !isNoise($0) }) else {
            throw DoxieDocsError("nothing to show: the selected lines are empty")
        }
        self.file = file
        self.lines = (first + firstLine)...(last + firstLine)
        self.code = removingCommonIndentation((first...last).filter { marker(in: rawLines[$0]) == nil }.map { shown[$0] })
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
        try self.init(of: selection, in: Self.lines(of: file, path: path, style: style), file: file, path: path)
    }

    /// Reads a file's lines once for several excerpts.
    static func lines(of file: URL, path: String, style: SnippetStyle) throws(DoxieDocsError) -> FileLines {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else {
            throw DoxieDocsError("cannot read '\(path)' (looked in \(file.standardizedFileURL.path))")
        }
        let utf8 = Array(text.utf8)
        let isSwift = file.pathExtension.lowercased() == "swift"
        let hidden = isSwift && !style.hiddenAccessLevels.isEmpty ? style.omissions(in: Parser.parse(source: text), utf8: utf8) : []
        return try style.lines(of: utf8, 0..<utf8.count, omitting: hidden)
    }

    /// A whole file, a named region, or a line range of the lines of `file`.
    init(of selection: Reference.Selection, in lines: FileLines, file: URL, path: String) throws(DoxieDocsError) {
        // Markers and line numbers come from the file as it is. Only the code that is shown leaves modifiers out.
        let selected = switch selection {
        case .all: lines.raw[...]
        case .region(let name): try region(name, in: lines.raw, path: path)
        case .lines(let first, let last): try range(first, last, in: lines.raw, path: path)
        }
        try self.init(file: file, rawLines: selected, shownLines: lines.shown[selected.indices])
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
