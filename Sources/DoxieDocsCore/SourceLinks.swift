import Foundation

/// Links excerpts to the exact lines of the commit that is checked out.
package final class SourceLinks {
    package static let gitHubFormat = "https://github.com/{repository}/blob/{commit}/{path}#L{first}-L{last}"

    private let format: String
    private let repository: URL
    private let commit: String
    private let git: String
    private var isCommitted: [String: Bool] = [:]
    /// Reads the files of the commit, started for the first of them.
    private var catFile: CatFile?
    private var catFileFailed = false

    /// - Parameters:
    ///   - format: A URL with the placeholders `{commit}`, `{path}`, `{first}`, and `{last}`. By default, links lead to
    ///     GitHub if that is where `origin` points.
    ///   - git: The Git program.
    package init(root: URL, format: String?, git: String = "git") throws(DoxieDocsError) {
        guard let commit = DoxieDocsCore.git(["rev-parse", "HEAD"], in: root, program: git),
            let top = DoxieDocsCore.git(["rev-parse", "--show-toplevel"], in: root, program: git)
        else {
            throw DoxieDocsError("\(root.path) is not in a Git repository with a commit")
        }
        repository = URL(fileURLWithPath: top).resolvingSymlinksInPath()
        self.commit = commit
        self.git = git
        if let format {
            if let missing = ["{path}", "{first}"].first(where: { !format.contains($0) }) {
                throw DoxieDocsError("the link format has no \(missing)")
            }
            self.format = format.replacing("{commit}", with: commit)
        } else {
            guard let name = gitHubRepository(of: root, git: git) else {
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
            let committed = committed(path)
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

    /// The file at `path` in the commit, or `nil` if it has none there.
    private func committed(_ path: String) -> String? {
        // The commit and not HEAD, which may have moved on since.
        let name = "\(commit):\(path)"
        // Git reads one name per line, and drops a carriage return at its end. On macOS, Git can also change how a name
        // in its arguments spells an accent, such as 'e' and an accent for 'é', but it reads names as they are.
        #if os(macOS)
        let decomposed = !path.unicodeScalars.elementsEqual(path.precomposedStringWithCanonicalMapping.unicodeScalars)
        #else
        let decomposed = false
        #endif
        if !catFileFailed, !path.contains(where: \.isNewline), !decomposed {
            if catFile == nil { catFile = CatFile(in: repository, git: git) }
            if let catFile {
                do {
                    return try catFile.blob(name).map { String(decoding: $0, as: UTF8.self) }
                } catch {}
            }
            // From now on, one Git for each file.
            catFile = nil
            catFileFailed = true
        }
        return DoxieDocsCore.git(["cat-file", "blob", name], in: repository, program: git)
    }
}

/// One `git cat-file --batch` for all files that a build links to, as each Git takes a moment to start.
private final class CatFile {
    private let process: Process
    private let end: ProcessEnd
    /// This end of a connection to the input of Git. It is a socket, not a pipe, so that writing to it after Git has ended
    /// does not end this program.
    private let input: Int32
    private let output: FileHandle
    /// What Git has written that has not been read yet.
    private var buffer = Data()

    /// Starts Git, or returns `nil` if it cannot.
    init?(in repository: URL, git: String) {
        var ends: [Int32] = [-1, -1]
        #if canImport(Darwin)
        let type = SOCK_STREAM
        #else
        let type = Int32(SOCK_STREAM.rawValue)
        #endif
        guard socketpair(AF_UNIX, type, 0, &ends) == 0 else { return nil }
        // Other programs that this one starts must not keep Git's input open.
        for end in ends { _ = fcntl(end, F_SETFD, FD_CLOEXEC) }
        #if canImport(Darwin)
        var yes: Int32 = 1
        setsockopt(ends[0], SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        #endif
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [git, "-C", repository.path, "cat-file", "--batch"]
        process.standardInput = FileHandle(fileDescriptor: ends[1], closeOnDealloc: false)
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let end = ProcessEnd(of: process)
        let started = (try? process.run()) != nil
        // Git has its own copy.
        close(ends[1])
        guard started else {
            close(ends[0])
            return nil
        }
        // Only now, so that 'deinit' only runs for a Git that started.
        self.process = process
        self.end = end
        input = ends[0]
        self.output = output.fileHandleForReading
    }

    deinit {
        // Git ends when its input does, or when it can no longer write.
        close(input)
        try? output.close()
        end.wait()
    }

    /// The file that `name` names, such as `HEAD:Sources/A.swift`, or `nil` if it names none.
    ///
    /// - Throws: If Git does not answer.
    func blob(_ name: String) throws -> Data? {
        try request(Data((name + "\n").utf8))
        // "<object> <type> <size>", or "<name> missing" without anything after it.
        let fields = try line().split(separator: UInt8(ascii: " "))
        guard fields.count == 3, let size = Int(String(decoding: fields[2], as: UTF8.self)) else { return nil }
        let content = try bytes(size + 1).dropLast()
        return fields[1].elementsEqual("blob".utf8) ? Data(content) : nil
    }

    private func request(_ data: Data) throws {
        #if canImport(Darwin)
        let flags: Int32 = 0
        #else
        let flags = Int32(MSG_NOSIGNAL)
        #endif
        try data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let count = send(input, bytes.baseAddress! + sent, bytes.count - sent, flags)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw DoxieDocsError("git cat-file stopped reading") }
                sent += count
            }
        }
    }

    private func line() throws -> Data {
        while true {
            if let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                let line = Data(buffer[..<newline])
                buffer = Data(buffer[buffer.index(after: newline)...])
                return line
            }
            try fill()
        }
    }

    private func bytes(_ count: Int) throws -> Data {
        while buffer.count < count { try fill() }
        let bytes = Data(buffer.prefix(count))
        // A copy of the rest, as 'removeFirst' would keep all that was read in memory.
        buffer = Data(buffer.dropFirst(count))
        return bytes
    }

    /// Reads what Git has written so far. `FileHandle` would wait for a whole block or for the end.
    private func fill() throws {
        var chunk = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = read(output.fileDescriptor, &chunk, chunk.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { throw DoxieDocsError("git cat-file ended") }
            buffer.append(contentsOf: chunk[..<count])
            return
        }
    }
}

/// `owner/name` of the repository that `origin` points to, if it is on GitHub.
package func gitHubRepository(of root: URL, git program: String = "git") -> String? {
    git(["remote", "get-url", "origin"], in: root, program: program).flatMap(gitHubRepository)
}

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
private func git(_ arguments: [String], in directory: URL, program: String = "git") -> String? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = [program, "-C", directory.path] + arguments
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
