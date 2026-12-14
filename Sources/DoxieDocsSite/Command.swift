import DoxieDocsCore
import Foundation

/// Runs a command found in `PATH`. Whatever it prints goes to `log`.
/// - Parameter environment: Variables to set for the command, in addition to those of this program.
func run(_ command: [String], in directory: URL, environment: [String: String] = [:], log: FileHandle) throws {
    _ = try run(command, in: directory, environment: environment, output: log, log: log) {}
}

/// Runs a command found in `PATH` and returns what it prints to standard output.
func output(of command: [String], in directory: URL, log: FileHandle) throws -> String {
    let output = Pipe()
    return try run(command, in: directory, environment: [:], output: output, log: log) {
        String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }
}

/// - Parameter read: Runs before waiting for the command to end, which otherwise gets stuck if its output does not fit in the pipe.
private func run<Result>(
    _ command: [String], in directory: URL, environment: [String: String], output: Any, log: FileHandle, read: () -> Result
) throws -> Result {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = command
    if !environment.isEmpty {
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
    }
    process.currentDirectoryURL = directory
    process.standardOutput = output
    process.standardError = log
    let end = ProcessEnd(of: process)
    try process.run()
    RunningTool.shared.process = process
    defer { RunningTool.shared.process = nil }
    let result = read()
    end.wait()
    if process.terminationStatus != 0 {
        let name = [URL(fileURLWithPath: command[0]).lastPathComponent] + command.dropFirst().prefix { !$0.hasPrefix("-") && !$0.hasPrefix("/") }
        throw DoxieDocsError("'\(name.joined(separator: " "))' failed; see its messages above")
    }
    return result
}

/// The tool that this program is waiting for. Control-C does not reach it, because Foundation puts it in a group of its own.
final class RunningTool: @unchecked Sendable {
    static let shared = RunningTool()

    private let lock = NSLock()
    private var current: Process?

    var process: Process? {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }
}

struct TemporaryDirectory {
    let url: URL

    /// Only for this user, whatever the umask, as others could otherwise change what `dxd` runs or reads in it.
    init(in parent: URL = FileManager.default.temporaryDirectory) throws {
        url = parent.appendingPathComponent("DoxieDocs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        guard mkdir(url.path, 0o700) == 0 else {
            throw DoxieDocsError("cannot create \(url.path): \(String(cString: strerror(errno)))")
        }
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
}
