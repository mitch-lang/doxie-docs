import DoxieDocsCore
import Foundation

/// Makes a site searchable with [Pagefind](https://pagefind.app). The search runs in the browser and needs no server.
struct Search {
    /// The version to get through `npx`. Newer ones could change what the script of the site relies on.
    private static let version = "1.6.0"

    private let command: [String]

    /// - Parameter path: The directories to look in, as in the environment variable `PATH`.
    /// - Returns: `nil` if neither `pagefind` nor `npx` is installed.
    init?(path: String? = ProcessInfo.processInfo.environment["PATH"]) {
        // Absolute, because the program runs in the directory of the site.
        if let pagefind = executable("pagefind", path: path) {
            command = [pagefind.path]
        } else if let npx = executable("npx", path: path) {
            command = [npx.path, "--yes", "--loglevel=error", "pagefind@\(Self.version)"]
        } else {
            return nil
        }
    }

    /// Writes the index to the directory `pagefind` of the site.
    ///
    /// Pagefind writes it to another directory first, from which each file moves to its place at once, so that someone who
    /// reads the site while Pagefind works gets whole files: `dxd serve` shows the pages before the index is there.
    func index(_ site: URL, log: FileHandle = .standardError) throws {
        // In the site, so that it is on the same disk and goes away with it.
        let output = site.appendingPathComponent(".pagefind-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: output) }
        try run(command + ["--quiet", "--site", ".", "--output-path", output.path], in: site, log: log)
        if FileManager.default.fileExists(atPath: output.path) { try move(output, into: site.appendingPathComponent("pagefind")) }
    }
}

/// Moves what is in `source` into `destination`, next to what is there already. A file of the same name gets replaced at once,
/// so that a reader finds either the old file or the new one.
private func move(_ source: URL, into destination: URL) throws {
    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
    for name in try FileManager.default.contentsOfDirectory(atPath: source.path) {
        let from = source.appendingPathComponent(name)
        let to = destination.appendingPathComponent(name)
        if isDirectory(from), FileManager.default.fileExists(atPath: to.path) {
            try move(from, into: to)
        } else if rename(from.path, to.path) != 0 {
            throw DoxieDocsError("cannot move \(from.path) to \(to.path): \(String(cString: strerror(errno)))")
        }
    }
}
