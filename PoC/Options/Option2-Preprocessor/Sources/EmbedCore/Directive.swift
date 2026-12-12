import Foundation

/// A failure to resolve one directive. The message is shown next to the article's file and line.
public struct EmbedError: Error, Equatable, CustomStringConvertible {
    public var description: String
    public init(_ description: String) { self.description = description }
}

/// One `@Source(...)` call found in an article.
public struct Directive: Equatable {
    public var arguments: [String: String]
    /// Zero-based lines of the article that the call occupies.
    public var lines: Range<Int>
    public var indentation: String
}

/// Finds calls to the directive `name`, ignoring fenced code blocks and HTML comments.
public func findDirectives(named name: String, in article: [String]) -> [(line: Int, result: Result<Directive, EmbedError>)] {
    var found: [(line: Int, result: Result<Directive, EmbedError>)] = []
    var fence: String?
    var inComment = false
    var index = 0
    while index < article.count {
        let line = article[index]
        let content = line.drop { $0 == " " || $0 == "\t" }
        defer { index += 1 }

        if let open = fence {
            let run = content.prefix { $0 == open.first }
            if run.count >= open.count, content.dropFirst(run.count).allSatisfy(\.isWhitespace) { fence = nil }
        } else if inComment {
            inComment = !line.contains("-->")
        } else if content.hasPrefix("```") || content.hasPrefix("~~~") {
            fence = String(content.prefix { $0 == content.first })
        } else if content.hasPrefix("<!--") {
            inComment = !line.contains("-->")
        } else if content.hasPrefix("@\(name)(") {
            let indentation = String(line.prefix(line.count - content.count))
            let rest = ([String(content)] + article[(index + 1)...]).joined(separator: "\n").dropFirst(name.count + 1)
            let result = Result { () throws(EmbedError) in try parseArguments(rest, directive: name) }
            let length = (try? result.get().lineCount) ?? 1
            found.append((index, result.map {
                Directive(arguments: $0.arguments, lines: index..<(index + length), indentation: indentation)
            }))
            index += length - 1
        }
    }
    return found
}

private func parseArguments(_ text: Substring, directive: String) throws(EmbedError) -> (arguments: [String: String], lineCount: Int) {
    let argumentList = /\((?:\s*\w+\s*:\s*"[^"\n]*"\s*,?)*\s*\)(?=[ \t]*(?:\n|$))/
    guard let match = text.prefixMatch(of: argumentList) else {
        throw EmbedError("malformed @\(directive); expected @\(directive)(name: \"value\", ...) with nothing after the closing parenthesis")
    }
    var arguments: [String: String] = [:]
    for argument in match.0.matches(of: /(\w+)\s*:\s*"([^"\n]*)"/) {
        guard arguments.updateValue(String(argument.2), forKey: String(argument.1)) == nil else {
            throw EmbedError("argument '\(argument.1)' appears twice")
        }
    }
    return (arguments, match.0.split(separator: "\n", omittingEmptySubsequences: false).count)
}
