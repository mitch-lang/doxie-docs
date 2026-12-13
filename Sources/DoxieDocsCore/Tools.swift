import Foundation

/// The version of DoxieDocs. A release has the same number as its tag.
package let doxieDocsVersion = "0.2.0"

/// The path of a program in `PATH`, or `nil` if there is none.
///
/// - Parameter path: The directories to look in, as in the environment variable `PATH`.
package func executable(_ name: String, path: String? = ProcessInfo.processInfo.environment["PATH"]) -> URL? {
    (path ?? "").split(separator: ":").map { URL(fileURLWithPath: "\($0)/\(name)") }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
}

/// The command that runs DocC.
package func doccCommand(path: String? = ProcessInfo.processInfo.environment["PATH"]) -> [String] {
    #if os(macOS)
    ["xcrun", "docc"]
    #else
    [doccNextToSwift(path: path) ?? "docc"]
    #endif
}

/// Some installations of Swift for Linux, such as the one of GitHub's runners, only put `swift` in `PATH`.
func doccNextToSwift(path: String?) -> String? {
    if executable("docc", path: path) != nil { return nil }
    guard let swift = executable("swift", path: path) else { return nil }
    let docc = swift.resolvingSymlinksInPath().deletingLastPathComponent().appendingPathComponent("docc")
    return FileManager.default.isExecutableFile(atPath: docc.path) ? docc.path : nil
}
