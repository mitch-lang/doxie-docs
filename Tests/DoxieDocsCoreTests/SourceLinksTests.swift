@testable import DoxieDocsCore
import Foundation
import Testing

/// A repository with `files` in its commit, and a Git that writes what it is asked to the file `calls` next to it.
///
/// - Parameter script: Runs in that Git before the real one.
private func repository(_ files: [String: String], binary: [String: Data] = [:], git script: String = "") throws -> (top: URL, git: URL) {
    let top = try temporaryDirectory(files)
    for (path, data) in binary { try data.write(to: top.appendingPathComponent(path)) }
    try commit(top)
    let git = try temporaryDirectory([:]).appendingPathComponent("logging git")
    try write("#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$(dirname \"$0\")/calls\"\n\(script)\nexec git \"$@\"\n", to: git)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: git.path)
    return (top, git)
}

private func commit(_ top: URL) throws {
    if !FileManager.default.fileExists(atPath: top.appendingPathComponent(".git").path) { try run("git", "init", "-q", in: top) }
    try run("git", "add", "-A", in: top)
    try run("git", "-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false", "commit", "-q", "-m", "Fixture", in: top)
}

/// What the Git of `repository` was asked to read.
private func reads(_ git: URL) throws -> [String] {
    try String(contentsOf: git.deletingLastPathComponent().appendingPathComponent("calls"), encoding: .utf8)
        .components(separatedBy: "\n").filter { $0.contains("cat-file") }
        .map { $0.replacing(#/^-C .* cat-file /#, with: "") }
}

/// The paths of those that `links` links to.
private func linked(_ paths: [String], in top: URL, _ links: SourceLinks) throws -> [String] {
    try paths.filter { try links.link(to: Excerpt(file: top.appendingPathComponent($0), rawLines: ["x"])) != nil }
}

/// One Git reads all the files that links lead to, whatever their names, sizes and contents.
@Test func oneGitForAllLinkedFiles() throws {
    let big = (1...20000).map { "line \($0)" }.joined(separator: "\n") + "\n"
    let (top, git) = try repository(
        ["a.txt": "a\n", " b (c) .txt ": "b\n", "big.txt": big, "empty.txt": "", "changed.txt": "old\n", "d/e.txt": "e\n"],
        binary: ["binary.bin": Data([0, 0xFF, 0x0A, 0xFE, 0x0A])]
    )
    try write("new\n", to: top.appendingPathComponent("changed.txt"))
    try write("new\n", to: top.appendingPathComponent("uncommitted.txt"))
    let links = try SourceLinks(root: top, format: "{path}#{first}", git: git.path)
    let paths = ["uncommitted.txt", "a.txt", "binary.bin", " b (c) .txt ", "big.txt", "changed.txt", "empty.txt", "d/e.txt", "a.txt"]
    #expect(try linked(paths, in: top, links) == ["a.txt", " b (c) .txt ", "big.txt", "empty.txt", "d/e.txt", "a.txt"])
    #expect(try reads(git) == ["--batch"])
}

/// Git reads one name per line, so a name with a line break in it gets a Git of its own.
@Test func namesWithLineBreaks() throws {
    let (top, git) = try repository(["a\nb.txt": "a\n", "c.txt": "c\n", "d\r.txt": "d\n"])
    let links = try SourceLinks(root: top, format: "{path}#{first}", git: git.path)
    #expect(try linked(["a\nb.txt", "c.txt", "d\r.txt"], in: top, links) == ["a\nb.txt", "c.txt", "d\r.txt"])
    #expect(try reads(git).filter { $0.hasPrefix("blob ") }.count == 2)
    #expect(try reads(git).filter { $0 == "--batch" }.count == 1)
}

/// Git on macOS may store 'é' as one character where the name of the file has 'e' and an accent. It only finds such a
/// file if the name is in its arguments.
@Test func namesWithAccents() throws {
    let (top, git) = try repository(["cafe\u{301}.txt": "a\n", "b.txt": "b\n"])
    let links = try SourceLinks(root: top, format: "{path}#{first}", git: git.path)
    #expect(try linked(["cafe\u{301}.txt", "b.txt"], in: top, links) == ["cafe\u{301}.txt", "b.txt"])
    #if os(macOS)
    // Git on macOS changes the name in its arguments, but not the one that it reads.
    #expect(try reads(git).filter { $0.hasPrefix("blob ") }.count == 1)
    #else
    #expect(try reads(git) == ["--batch"])
    #endif
}

/// Each file gets a Git of its own if one for all of them does not start, or if it stops.
@Test func gitForEachFileIfOneDoesNotWork() throws {
    for script in [#"case " $* " in *" --batch "*) exit 1;; esac"#, #"case " $* " in *" --batch "*) head -n 1 | git "$@"; exit;; esac"#] {
        let (top, git) = try repository(["a.txt": "a\n", "b.txt": "b\n", "c.txt": "c\n"], git: script)
        try write("new\n", to: top.appendingPathComponent("uncommitted.txt"))
        let links = try SourceLinks(root: top, format: "{path}#{first}", git: git.path)
        #expect(try linked(["a.txt"], in: top, links) == ["a.txt"])
        // Writing to a Git that has ended must not end this program.
        Thread.sleep(forTimeInterval: 0.2)
        #expect(try linked(["b.txt", "uncommitted.txt", "c.txt"], in: top, links) == ["b.txt", "c.txt"])
        let commit = try run("git", "rev-parse", "HEAD", in: top)
        let after = script.contains("head") ? ["b.txt", "uncommitted.txt", "c.txt"] : ["a.txt", "b.txt", "uncommitted.txt", "c.txt"]
        #expect(try reads(git) == ["--batch"] + after.map { "blob \(commit):\($0)" })
    }
}

/// Links lead to the commit that was checked out at the start, so files are compared with that one.
@Test func filesOfTheCommitThatLinksLeadTo() throws {
    let (top, git) = try repository(["a.txt": "a\n", "b.txt": "b\n"])
    let links = try SourceLinks(root: top, format: "{path}#{first}", git: git.path)
    try write("new\n", to: top.appendingPathComponent("b.txt"))
    try commit(top)
    #expect(try linked(["a.txt", "b.txt"], in: top, links) == ["a.txt"])
}

/// The Git for all files ends with the links.
@Test func gitEndsWithTheLinks() throws {
    let (top, git) = try repository(["a.txt": "a\n"], git: #"case " $* " in *" --batch "*) git "$@"; echo ended >> "$(dirname "$0")/calls"; exit;; esac"#)
    do {
        let links = try SourceLinks(root: top, format: "{path}#{first}", git: git.path)
        #expect(try linked(["a.txt"], in: top, links) == ["a.txt"])
    }
    let calls = try String(contentsOf: git.deletingLastPathComponent().appendingPathComponent("calls"), encoding: .utf8)
    #expect(calls.hasSuffix("ended\n"))
}
