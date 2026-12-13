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

    #expect(doccNextToSwift(path: bin.path)?.hasSuffix("/toolchain/usr/bin/docc") == true)
    // One in PATH comes first.
    #expect(doccNextToSwift(path: "\(bin.path):\(root.path)/other") == nil)
    #expect(doccNextToSwift(path: "/nowhere") == nil)
    #expect(executable("docc", path: "/nowhere:\(root.path)/other")?.path.hasSuffix("/other/docc") == true)
}
