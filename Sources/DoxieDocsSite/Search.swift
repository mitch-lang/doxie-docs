import DoxieDocsCore
import Foundation

/// Makes a site searchable with [Pagefind](https://pagefind.app). The search runs in the browser and needs no server.
struct Search {
    /// The version to get through `npx`. Newer ones could change what the script of the site relies on.
    static let version = "1.6.0"

    private let command: [String]
    /// Whether Pagefind runs through `npx`, which takes a second or so to start each time.
    let throughNpx: Bool

    /// - Parameter path: The directories to look in, as in the environment variable `PATH`.
    /// - Returns: `nil` if neither `pagefind` nor `npx` is installed.
    init?(path: String? = ProcessInfo.processInfo.environment["PATH"]) {
        // Absolute, because the program runs in the directory of the site.
        if let pagefind = executable("pagefind", path: path) {
            command = [pagefind.path]
            throughNpx = false
        } else if let npx = executable("npx", path: path) {
            command = [npx.path, "--yes", "--loglevel=error", "pagefind@\(Self.version)"]
            throughNpx = true
        } else {
            return nil
        }
    }

    /// Writes the index to the directory `pagefind` of the site.
    func index(_ site: URL, log: FileHandle = .standardError) throws { try run(command + ["--quiet", "--site", "."], in: site, log: log) }
}
