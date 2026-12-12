import DoxieDocsCore
import Foundation

/// Runs a command found in `PATH`. Whatever it prints goes to standard error.
func run(_ command: [String], in directory: URL) throws {
    _ = try run(command, in: directory, output: FileHandle.standardError) {}
}

/// Runs a command found in `PATH` and returns what it prints to standard output.
func output(of command: [String], in directory: URL) throws -> String {
    let output = Pipe()
    return try run(command, in: directory, output: output) {
        String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }
}

/// - Parameter read: Runs before waiting for the command to end, which otherwise gets stuck if its output does not fit in the pipe.
private func run<Result>(_ command: [String], in directory: URL, output: Any, read: () -> Result) throws -> Result {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = command
    process.currentDirectoryURL = directory
    process.standardOutput = output
    try process.run()
    let result = read()
    process.waitUntilExit()
    if process.terminationStatus != 0 {
        let name = [URL(fileURLWithPath: command[0]).lastPathComponent] + command.dropFirst().prefix { !$0.hasPrefix("-") && !$0.hasPrefix("/") }
        throw DoxieDocsError("'\(name.joined(separator: " "))' failed; see its messages above")
    }
    return result
}

struct TemporaryDirectory {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("DoxieDocs-\(UUID().uuidString)")

    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }

    func remove() { try? FileManager.default.removeItem(at: url) }
}
