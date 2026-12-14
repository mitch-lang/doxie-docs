import Foundation

/// Links excerpts to the exact lines of the commit that is checked out.
package final class SourceLinks {
    package static let gitHubFormat = "https://github.com/{repository}/blob/{commit}/{path}#L{first}-L{last}"

    private let format: String
    private let repository: URL
    private var isCommitted: [String: Bool] = [:]

    /// - Parameter format: A URL with the placeholders `{commit}`, `{path}`, `{first}`, and `{last}`. By default, links
    ///   lead to GitHub if that is where `origin` points.
    package init(root: URL, format: String?) throws(DoxieDocsError) {
        guard let commit = git(["rev-parse", "HEAD"], in: root), let top = git(["rev-parse", "--show-toplevel"], in: root) else {
            throw DoxieDocsError("\(root.path) is not in a Git repository with a commit")
        }
        repository = URL(fileURLWithPath: top).resolvingSymlinksInPath()
        if let format {
            if let missing = ["{path}", "{first}"].first(where: { !format.contains($0) }) {
                throw DoxieDocsError("the link format has no \(missing)")
            }
            self.format = format.replacing("{commit}", with: commit)
        } else {
            guard let name = gitHubRepository(of: root) else {
                throw DoxieDocsError("'origin' is not on github.com; pass --link-format")
            }
            self.format = Self.gitHubFormat.replacing("{repository}", with: name).replacing("{commit}", with: commit)
        }
    }

    /// A Markdown link, or `nil` if the commit does not contain exactly the code being shown.
    func link(to excerpt: Excerpt) -> String? {
        let file = excerpt.file.resolvingSymlinksInPath()
        guard file.path.hasPrefix(repository.path + "/") else { return nil }
        let path = String(file.path.dropFirst(repository.path.count + 1))
        if isCommitted[path] == nil {
            let committed = git(["cat-file", "blob", "HEAD:\(path)"], in: repository)
            let current = try? String(contentsOf: file, encoding: .utf8)
            isCommitted[path] = committed != nil && committed.map(splitLines) == current.map(splitLines)
        }
        guard isCommitted[path] == true else { return nil }

        // Parentheses are valid in a URL but would end the Markdown link.
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "()"))
        let url = format
            .replacing("{first}", with: "\(excerpt.lines.lowerBound)")
            .replacing("{last}", with: "\(excerpt.lines.upperBound)")
            .replacing("{path}", with: path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path)
        let name = file.lastPathComponent.replacing(/[\\`*_\[\]]/) { "\\\($0.0)" }
        let lines = excerpt.lines.count == 1 ? "line \(excerpt.lines.lowerBound)" : "lines \(excerpt.lines.lowerBound)–\(excerpt.lines.upperBound)"
        return "[\(name), \(lines)](\(url))"
    }
}

/// `owner/name` of the repository that `origin` points to, if it is on GitHub.
package func gitHubRepository(of root: URL) -> String? { git(["remote", "get-url", "origin"], in: root).flatMap(gitHubRepository) }

/// The top directory of the repository that `directory` is in.
package func repositoryTop(of directory: URL) -> URL? {
    git(["rev-parse", "--show-toplevel"], in: directory).map { URL(fileURLWithPath: $0) }
}

/// The branch that `origin` shows first, or else `main` or `master` of `origin`, or else the one that is checked out.
package func mainBranch(of directory: URL) -> String? {
    // Whole names, because a short one can start with 'heads/' if a tag has the same name.
    func branch(_ reference: String, in prefix: String) -> String? {
        git(["symbolic-ref", reference], in: directory).flatMap { $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : nil }
    }
    func exists(_ name: String) -> Bool { git(["rev-parse", "--verify", "--quiet", "refs/remotes/origin/\(name)"], in: directory) != nil }
    // It can be one that is gone, after the first branch got another name.
    if let remote = branch("refs/remotes/origin/HEAD", in: "refs/remotes/origin/"), exists(remote) { return remote }
    // Older versions of Git only record the first branch of 'origin' when they clone it.
    if let name = ["main", "master"].first(where: exists) { return name }
    return branch("HEAD", in: "refs/heads/")
}

/// Whether Git leaves out the file at `path`, or `nil` if `root` is not in a repository.
package func isIgnored(_ path: String, in root: URL) -> Bool? {
    git(["rev-parse", "--show-toplevel"], in: root) == nil ? nil : git(["check-ignore", path], in: root) != nil
}

/// `owner/name` from any spelling of a github.com remote. Credentials in the URL are dropped.
func gitHubRepository(_ remote: String) -> String? {
    remote.wholeMatch(of: /(?:https?:\/\/(?:[^@\/]+@)?|ssh:\/\/(?:[^@\/]+@)?|[^@\/]+@)github\.com(?::\d+)?[:\/]([^\/]+\/[^\/]+?)(?:\.git)?\/?/)
        .map { String($0.1) }
}

/// Returns what Git prints, without the final line break, or `nil` if it fails.
private func git(_ arguments: [String], in directory: URL) -> String? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["git", "-C", directory.path] + arguments
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    let end = ProcessEnd(of: process)
    guard (try? process.run()) != nil else { return nil }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    end.wait()
    guard process.terminationStatus == 0 else { return nil }
    let text = String(decoding: data, as: UTF8.self)
    return arguments.first != "cat-file" && text.hasSuffix("\n") ? String(text.dropLast()) : text
}
