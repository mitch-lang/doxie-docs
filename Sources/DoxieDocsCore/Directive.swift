import Foundation

/// The arguments of one `@Snippet(...)` in an article.
struct Directive: Equatable {
    /// One-based line in the article.
    var line: Int
    var arguments: [String: String]
}

/// Finds every `@Snippet`, ignoring fenced code blocks and HTML comments.
func findSnippetDirectives(in article: String) -> [(line: Int, result: Result<Directive, DoxieDocsError>)] {
    let lines = splitLines(article)
    var found: [(line: Int, result: Result<Directive, DoxieDocsError>)] = []
    var fence: Substring?
    var inComment = false
    for (index, line) in lines.enumerated() {
        let content = line.drop { $0 == " " || $0 == "\t" }
        if let open = fence {
            let run = content.prefix { $0 == open.first }
            if run.count >= open.count, content.dropFirst(run.count).allSatisfy(\.isWhitespace) { fence = nil }
        } else if inComment {
            inComment = !line.contains("-->")
        } else if content.hasPrefix("```") || content.hasPrefix("~~~") {
            fence = content.prefix { $0 == content.first }
        } else if content.hasPrefix("<!--") {
            inComment = !line.contains("-->")
        } else if let name = content.prefixMatch(of: /@Snippet[ \t]*(?=\()/) {
            let rest = ([String(content.dropFirst(name.0.count))] + lines[(index + 1)...]).joined(separator: "\n")
            found.append((index + 1, Result { () throws(DoxieDocsError) in
                Directive(line: index + 1, arguments: try parseArguments(rest))
            }))
        }
    }
    return found
}

private func parseArguments(_ text: String) throws(DoxieDocsError) -> [String: String] {
    let list = /\((?:\s*\w+\s*:\s*"[^"\n]*"\s*,?)*\s*\)(?=[ \t]*(?:\n|$))/
    guard let match = text.prefixMatch(of: list) else {
        throw DoxieDocsError("malformed @Snippet; expected @Snippet(path: \"...\") with nothing after the closing parenthesis")
    }
    var arguments: [String: String] = [:]
    for argument in match.0.matches(of: /(\w+)\s*:\s*"([^"\n]*)"/) {
        guard arguments.updateValue(String(argument.2), forKey: String(argument.1)) == nil else {
            throw DoxieDocsError("argument '\(argument.1)' appears twice")
        }
    }
    return arguments
}

/// Splits at `\n` and `\r\n`, which is a single `Character` in Swift.
func splitLines(_ text: String) -> [String] {
    text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" }.map(String.init)
}
