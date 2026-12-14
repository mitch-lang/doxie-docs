import DoxieDocsCore
import Foundation

/// Makes a site searchable with [Pagefind](https://pagefind.app). The search runs in the browser and needs no server.
struct Search {
    /// The version to get through `npx`. Newer ones could change what the script of the site relies on.
    private static let version = "1.6.0"

    private let command: [String]
    private let environment: [String: String]

    /// - Parameters:
    ///   - path: The directories to look in, as in the environment variable `PATH`.
    ///   - environment: The variables of `dxd`, which Pagefind gets as well, and in which it can find settings.
    /// - Returns: `nil` if neither `pagefind` nor `npx` is installed.
    init?(path: String? = ProcessInfo.processInfo.environment["PATH"], environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.environment = environment
        // Absolute, because the program runs in the directory of the site.
        if let pagefind = executable("pagefind", path: path) {
            command = [pagefind.path]
        } else if let npx = executable("npx", path: path) {
            command = [npx.path, "--yes", "--loglevel=error", "pagefind@\(Self.version)"]
        } else {
            return nil
        }
    }

    /// Writes the index where Pagefind puts it, which is the directory `pagefind` of the site unless something tells it
    /// otherwise.
    func index(_ site: URL, log: FileHandle = .standardError) throws { try run(command + ["--quiet", "--site", "."], in: site, log: log) }

    /// Whether `indexAside` writes the index where `index` does, as nothing can tell Pagefind to write it elsewhere: no
    /// variable of Pagefind, whose names it reads in any case, no file of settings in the site, and no address in
    /// `/_pagefind/` in a page, for which Pagefind writes the index there as well.
    func canIndexAside(_ site: URL) -> Bool {
        guard !environment.keys.contains(where: { $0.uppercased().hasPrefix("PAGEFIND_") }) else { return false }
        let files = ["pagefind.json", "pagefind.toml", "pagefind.yaml", "pagefind.yml"]
        guard !files.contains(where: { FileManager.default.fileExists(atPath: site.appendingPathComponent($0).path) }) else { return false }
        let old = Data("/_pagefind".utf8)
        let pages = FileManager.default.enumerator(at: site, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return !pages.contains { $0.pathExtension.lowercased() == "html" && (try? Data(contentsOf: $0))?.range(of: old) != nil }
    }

    /// Writes the index to the directory `pagefind` of the site, as `index` does if `canIndexAside` says so.
    ///
    /// Pagefind writes it to another directory first, from which each file moves to its place at once, so that someone who
    /// reads the site while Pagefind works gets whole files.
    ///
    /// - Returns: Whether a file of the index replaced one that was there before, such as one of the theme.
    @discardableResult
    func indexAside(_ site: URL, log: FileHandle = .standardError) throws -> Bool {
        // In the site, so that it is on the same disk and goes away with it.
        let output = site.appendingPathComponent(".pagefind-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: output) }
        try run(command + ["--quiet", "--site", ".", "--output-path", output.path], in: site, log: log)
        guard FileManager.default.fileExists(atPath: output.path) else { return false }
        return try move(output, into: site.appendingPathComponent("pagefind"))
    }
}

/// Moves what is in `source` into `destination`, next to what is there already. A file of the same name gets replaced at once,
/// so that a reader finds either the old file or the new one.
///
/// - Returns: Whether it replaced a file.
private func move(_ source: URL, into destination: URL) throws -> Bool {
    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
    var replaced = false
    for name in try FileManager.default.contentsOfDirectory(atPath: source.path) {
        let from = source.appendingPathComponent(name)
        let to = destination.appendingPathComponent(name)
        let exists = FileManager.default.fileExists(atPath: to.path)
        if isDirectory(from), exists {
            replaced = try move(from, into: to) || replaced
            continue
        }
        guard rename(from.path, to.path) == 0 else {
            throw DoxieDocsError("cannot move \(from.path) to \(to.path): \(String(cString: strerror(errno)))")
        }
        replaced = replaced || exists
    }
    return replaced
}
