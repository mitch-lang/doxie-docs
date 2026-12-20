import Foundation

/// The version of DoxieDocs. A release has the same number as its tag.
package let doxieDocsVersion = "0.4.2"

/// The path of a program in `PATH`, or `nil` if there is none.
///
/// - Parameter path: The directories to look in, as in the environment variable `PATH`.
package func executable(_ name: String, path: String? = ProcessInfo.processInfo.environment["PATH"]) -> URL? {
    // A relative directory is relative to the current one.
    (path ?? "").split(separator: ":").map { URL(fileURLWithPath: "\($0)/\(name)").standardizedFileURL }.first(where: isProgram)
}

/// `isExecutableFile` is also true for a directory that can be searched.
private func isProgram(_ file: URL) -> Bool {
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory) && !isDirectory.boolValue
        && FileManager.default.isExecutableFile(atPath: file.path)
}

/// The command that runs DocC.
package func doccCommand(path: String? = ProcessInfo.processInfo.environment["PATH"]) -> [String] {
    #if os(macOS)
    ["xcrun", "docc"]
    #else
    [docc(path: path)]
    #endif
}

/// Absolute, because DocC runs in another directory than `dxd`, and `PATH` can contain relative directories.
///
/// Some installations of Swift for Linux, such as the one of GitHub's runners, only put `swift` in `PATH`, so this also
/// looks next to it.
func docc(path: String?) -> String {
    if let docc = executable("docc", path: path) { return docc.path }
    guard let swift = executable("swift", path: path) else { return "docc" }
    let docc = swift.resolvingSymlinksInPath().deletingLastPathComponent().appendingPathComponent("docc")
    return isProgram(docc) ? docc.path : "docc"
}

/// Waits for a process to end.
///
/// `Process.waitUntilExit()` notices the end about 70 milliseconds late on macOS, which adds up when a build runs Git once
/// for each file that it links to.
package struct ProcessEnd: Sendable {
    private let ended = DispatchSemaphore(value: 0)

    /// Call this before the process runs.
    package init(of process: Process) {
        let ended = ended
        process.terminationHandler = { _ in ended.signal() }
    }

    package func wait() { ended.wait() }
}
