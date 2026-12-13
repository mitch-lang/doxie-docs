import Foundation
import Testing

/// Contains the temporary directories of this run, and is gone at its end.
private let temporary: URL = {
    atexit { try? FileManager.default.removeItem(at: temporary) }
    return FileManager.default.temporaryDirectory.appendingPathComponent("DoxieDocsTests-\(UUID().uuidString)")
}()

/// Writes `files` to a fresh temporary directory.
func temporaryDirectory(_ files: [String: String]) throws -> URL {
    let root = temporary.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for (path, text) in files { try write(text, to: root.appendingPathComponent(path)) }
    return root
}

func write(_ text: String, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try text.write(to: url, atomically: true, encoding: .utf8)
}

/// Runs a command found in `PATH` and returns its output.
@discardableResult
func run(_ command: String..., in directory: URL) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = command
    process.currentDirectoryURL = directory
    let output = Pipe()
    process.standardOutput = output
    process.standardError = output
    try process.run()
    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    try #require(process.terminationStatus == 0, "\(command.joined(separator: " ")): \(text)")
    return text.trimmingCharacters(in: .whitespacesAndNewlines)
}
