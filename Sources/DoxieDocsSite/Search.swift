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
        func find(_ name: String) -> String? {
            // Absolute, because the program runs in the directory of the site.
            (path ?? "").split(separator: ":").map { URL(fileURLWithPath: "\($0)/\(name)").path }.first(where: FileManager.default.isExecutableFile)
        }
        if let pagefind = find("pagefind") {
            command = [pagefind]
        } else if let npx = find("npx") {
            command = [npx, "--yes", "--loglevel=error", "pagefind@\(Self.version)"]
        } else {
            return nil
        }
    }

    /// Writes the index to the directory `pagefind` of the site.
    func index(_ site: URL, log: FileHandle = .standardError) throws { try run(command + ["--quiet", "--site", "."], in: site, log: log) }
}
