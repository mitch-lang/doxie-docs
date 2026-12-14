import DoxieDocsCore
import Foundation

/// Makes a site searchable with [Pagefind](https://pagefind.app). The search runs in the browser and needs no server.
struct Search {
    /// The version to get through `npx`. Newer ones could change what the script of the site relies on.
    private static let version = "1.6.0"

    private let command: [String]
    /// `npx`, if Pagefind comes through it.
    private let npx: String?
    /// Pagefind where `npx` put it.
    private var found: String?

    /// - Parameter path: The directories to look in, as in the environment variable `PATH`.
    /// - Returns: `nil` if neither `pagefind` nor `npx` is installed.
    init?(path: String? = ProcessInfo.processInfo.environment["PATH"]) {
        // Absolute, because the program runs in the directory of the site.
        if let pagefind = executable("pagefind", path: path) {
            command = [pagefind.path]
            npx = nil
        } else if let npx = executable("npx", path: path) {
            command = [npx.path, "--yes", "--loglevel=error", "pagefind@\(Self.version)"]
            self.npx = npx.path
        } else {
            return nil
        }
    }

    /// The same, but without starting `npx` each time, which takes a second or so: `npx` tells once where it put Pagefind. For
    /// `dxd serve`, which writes the index again after each change.
    func withoutNpx(log: FileHandle = .standardError) -> Search {
        guard let npx else { return self }
        let question = [npx, "--yes", "--loglevel=error", "--package=pagefind@\(Self.version)", "-c", "command -v pagefind"]
        let answer = try? output(of: question, in: FileManager.default.temporaryDirectory, log: log)
        guard let path = answer?.split(whereSeparator: \.isNewline).last.map(String.init), path.hasPrefix("/"),
              FileManager.default.isExecutableFile(atPath: path) else { return self }
        var search = self
        search.found = path
        return search
    }

    /// Writes the index to the directory `pagefind` of the site.
    func index(_ site: URL, log: FileHandle = .standardError) throws {
        // 'npx' may have removed it since.
        let command = found.flatMap { FileManager.default.isExecutableFile(atPath: $0) ? [$0] : nil } ?? command
        try run(command + ["--quiet", "--site", "."], in: site, log: log)
    }
}
