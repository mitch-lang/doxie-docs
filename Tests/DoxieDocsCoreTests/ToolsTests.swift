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
    // Absolute, because DocC runs in another directory.
    let relative = String(repeating: "../", count: FileManager.default.currentDirectoryPath.split(separator: "/").count) + root.path.dropFirst() + "/other"
    #expect(docc(path: relative) == root.appendingPathComponent("other/docc").path)
}
