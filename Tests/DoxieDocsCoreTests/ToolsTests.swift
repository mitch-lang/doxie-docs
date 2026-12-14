@testable import DoxieDocsCore
import Foundation
import Testing

@Test func doccOnLinux() throws {
    // As on GitHub's runners: only 'swift' is linked to a directory in PATH.
    let root = try temporaryDirectory(["toolchain/usr/bin/swift": "", "toolchain/usr/bin/docc": "", "other/docc": ""])
    for tool in ["toolchain/usr/bin/swift", "toolchain/usr/bin/docc", "other/docc"] {
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appendingPathComponent(tool).path)
    }
    let bin = root.appendingPathComponent("bin")
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: bin.appendingPathComponent("swift"), withDestinationURL: root.appendingPathComponent("toolchain/usr/bin/swift"))

    #expect(docc(path: bin.path) == root.appendingPathComponent("toolchain/usr/bin/docc").resolvingSymlinksInPath().path)
    // One in PATH comes first.
    #expect(docc(path: "\(bin.path):\(root.path)/other") == root.appendingPathComponent("other/docc").path)
    #expect(docc(path: "/nowhere") == "docc")
    // Not a directory of that name.
    try FileManager.default.createDirectory(at: root.appendingPathComponent("folder/docc"), withIntermediateDirectories: true)
    #expect(docc(path: "\(root.path)/folder:\(root.path)/other") == root.appendingPathComponent("other/docc").path)
    try FileManager.default.createDirectory(at: root.appendingPathComponent("toolchain2/usr/bin/docc"), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("toolchain2/usr/bin/swift"), withDestinationURL: root.appendingPathComponent("toolchain/usr/bin/swift"))
    #expect(docc(path: "\(root.path)/toolchain2/usr/bin") == root.appendingPathComponent("toolchain/usr/bin/docc").resolvingSymlinksInPath().path)
    try FileManager.default.removeItem(at: root.appendingPathComponent("toolchain/usr/bin/docc"))
    try FileManager.default.createDirectory(at: root.appendingPathComponent("toolchain/usr/bin/docc"), withIntermediateDirectories: true)
    #expect(docc(path: bin.path) == "docc")
    // Absolute, because DocC runs in another directory.
    let relative = String(repeating: "../", count: FileManager.default.currentDirectoryPath.split(separator: "/").count) + root.path.dropFirst() + "/other"
    #expect(docc(path: relative) == root.appendingPathComponent("other/docc").path)
}

@Test func waitingForAProcess() throws {
    let root = try temporaryDirectory([:])
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    // The file is there only at the end, which comes after a moment.
    process.arguments = ["-c", "sleep 0.2; touch \"$0\"; exit 3", root.appendingPathComponent("done").path]
    let end = ProcessEnd(of: process)
    try process.run()
    end.wait()
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("done").path))
    #expect(process.terminationStatus == 3)
}
