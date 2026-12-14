import DoxieDocsCore
@testable import DoxieDocsSite
import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private func page(_ text: String) -> String { "# Guide\n\n@Metadata {\n   @TechnologyRoot\n}\n\n\(text)\n" }

private struct Answer { var status: Int, type: String?, text: String }

/// On Linux, this cannot follow a redirection to a directory, because Foundation removes the slash at the end.
private func get(_ path: String, from server: PreviewServer, method: String = "GET") async throws -> Answer {
    var request = URLRequest(url: try #require(URL(string: "http://127.0.0.1:\(server.port)\(path)")))
    request.httpMethod = method
    let (data, response) = try await URLSession.shared.data(for: request)
    let answer = try #require(response as? HTTPURLResponse)
    return Answer(status: answer.statusCode, type: answer.value(forHTTPHeaderField: "Content-Type"), text: String(decoding: data, as: UTF8.self))
}

/// What is wrong, as a page in the browser learns it.
private func problem(_ server: PreviewServer) async throws -> String? {
    struct Status: Decodable { var problem: String? }
    return try await JSONDecoder().decode(Status.self, from: Data(get("/.dxd/status", from: server).text.utf8)).problem
}

/// Waits for a change like the program does, but not forever.
private func nextChange(_ preview: Preview) throws -> String {
    final class Result: @unchecked Sendable { var file: String? }
    let result = Result()
    let done = DispatchSemaphore(value: 0)
    nonisolated(unsafe) let preview = preview
    Thread.detachNewThread {
        result.file = preview.waitForChange()
        done.signal()
    }
    guard done.wait(timeout: .now() + 20) == .success, let file = result.file else { throw DoxieDocsError("the preview does not notice the change") }
    return file
}

/// From the first mistake to the last one, like somebody who writes an article.
@Test func previewWhileWriting() async throws {
    let root = try directory([
        "doxie.yml": "site_nam: A\n", "Guide.docc/Guide.md": page("First."), "Sources/M/S.swift": "func f() {}\n",
    ])
    var messages: [String] = []
    let preview = try Preview(configuration: root.appendingPathComponent("doxie.yml"), port: 0) { messages.append($0) }
    let server = preview.server
    server.start()
    /// Changes a file, and builds the site like the program does.
    func change(_ file: String, _ text: String) throws {
        try write(text, to: root.appendingPathComponent(file))
        #expect(try nextChange(preview) == URL(fileURLWithPath: file).lastPathComponent)
        preview.build()
    }

    preview.build()
    #expect(try await problem(server)?.hasSuffix("/doxie.yml:1: error: unknown setting 'site_nam'") == true)
    let empty = try await get("/", from: server)
    #expect(empty.status == 503 && empty.text.contains("There is no site yet.") && empty.text.contains("<script data-build=\"\">"))

    let yaml = "site_name: A\nsite_url: https://example.org/kit\nsearch: false\ndocs:\n  - catalog: Guide.docc\n"
    try change("doxie.yml", yaml)
    #expect(try await problem(server) == nil)
    let first = try await get("/kit/documentation/guide/", from: server)
    #expect(first.status == 200 && first.type == "text/html; charset=utf-8" && first.text.contains("First.") && first.text.contains("<script data-build=\"site-"))
    #expect(messages.last?.hasPrefix("1 page in ") == true)

    try change("Guide.docc/Guide.md", page("Second."))
    let second = try await get("/kit/documentation/guide/", from: server)
    #expect(second.text.contains("Second.") && second.text.suffix(200) == first.text.suffix(200))
    #expect(second.text.firstMatch(of: /data-build="[^"]*"/)?.0 != first.text.firstMatch(of: /data-build="[^"]*"/)?.0)

    // The last site that worked stays.
    try change("Guide.docc/Guide.md", page("Third.\n\n@Snippet(path: \"g()\")"))
    #expect(try await problem(server)?.hasSuffix("Guide.md:9: error: no declaration matches 'g()'") == true)
    #expect(try await get("/kit/documentation/guide/", from: server).text.contains("Second."))
    // The code matters as well, and what is new in a directory.
    try change("Sources/M/G.swift", "func g() { print(\"shown\") }\n")
    #expect(try await problem(server) == nil)
    let third = try await get("/kit/documentation/guide/", from: server).text
    #expect(third.contains("Third."))
    #if compiler(>=6.2.1)  // Earlier versions of DocC look up snippets differently.
    #expect(third.contains("shown"))
    #endif

    try change("doxie.yml", yaml.replacing("/kit", with: "/other") + "theme:\n  custom_dir: theme\n")
    #expect(try await problem(server)?.contains("'custom_dir': there is no directory") == true)
    try change("theme/footer.mustache", "<footer>mine</footer>")
    #expect(try await get("/other/", from: server).text.contains("url=documentation/guide/"))
    #expect(try await get("/other/documentation/guide/", from: server).text.contains("<footer>mine</footer>"))
    #expect(try await get("/kit/documentation/guide/", from: server).status == 404)
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("site").path))
}

/// Pagefind takes longer than a small change, so the browser shows the pages before the search index is there.
@Test func previewBeforeTheSearchIndex() async throws {
    // This Pagefind waits for a file 'go' next to it, and fails if there is a file 'fail'.
    let pagefind = """
        while [ ! -e "$(dirname "$0")/go" ]; do sleep 0.05; done
        if [ -e "$(dirname "$0")/fail" ]; then exit 1; fi
        for output; do :; done
        mkdir -p "$output" && echo > "$output/pagefind.js"
        """
    let path = try tools(["pagefind": pagefind])
    func gate(_ name: String, open: Bool = true) throws {
        let file = URL(fileURLWithPath: path).appendingPathComponent(name)
        if open { try write("", to: file) } else { try FileManager.default.removeItem(at: file) }
    }
    defer { try? gate("go") }
    let root = try directory([
        "doxie.yml": "site_name: A\ntheme:\n  custom_dir: theme\ndocs:\n  - catalog: Guide.docc\n", "Guide.docc/Guide.md": page("First."),
        "theme/pagefind/help.html": "<h1>Help</h1>\n",
    ])
    let preview = try Preview(configuration: root.appendingPathComponent("doxie.yml"), port: 0, environment: ["PATH": path + ":/usr/bin:/bin"]) { _ in }
    let server = preview.server
    server.start()
    /// Builds the site on another thread, like the program does, while the test looks at the server.
    func build() -> DispatchSemaphore {
        let built = DispatchSemaphore(value: 0)
        nonisolated(unsafe) let preview = preview
        Thread.detachNewThread {
            preview.build()
            built.signal()
        }
        return built
    }
    func finished(_ built: DispatchSemaphore) -> Bool { built.wait(timeout: .now() + 20) == .success }
    /// Waits for the page to show `text`, but not forever.
    func shows(_ text: String) async throws -> Bool {
        for _ in 0..<400 {
            if let answer = try? await get("/documentation/guide/", from: server), answer.text.contains(text) { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    var built = build()
    #expect(try await shows("First."))
    // A request for the index waits for it, because a browser may not try again.
    let index = Task { try await get("/pagefind/pagefind.js", from: server) }
    for _ in 0..<400 where server.requestsWaitingForTheIndex == 0 { try await Task.sleep(for: .milliseconds(50)) }
    #expect(server.requestsWaitingForTheIndex == 1)
    try gate("go")
    #expect(try await index.value.status == 200)
    try #require(finished(built))
    #expect(server.content.problem == nil)

    // If Pagefind fails, the last site that worked stays, with its search.
    let first = server.content.build
    try gate("fail")
    try write(page("Second."), to: root.appendingPathComponent("Guide.docc/Guide.md"))
    built = build()
    try #require(finished(built))
    // The site is the one before, but a browser that loaded files of the new one loads the page again.
    #expect(server.content.site?.lastPathComponent == first && server.content.build != first)
    #expect(server.content.problem?.hasSuffix("'pagefind' failed; see its messages above") == true)
    #expect(try await get("/documentation/guide/", from: server).text.contains("First."))
    #expect(try await get("/%70agefind/pagefind.js", from: server).status == 200)
    // A browser may still load the site that failed, so it stays until the next one.
    let sites = try #require(server.content.site).deletingLastPathComponent()
    #expect(try FileManager.default.contentsOfDirectory(atPath: sites.path).filter { $0.hasPrefix("site-") }.count == 2)

    // A request that stops waiting for the index makes the page load again once the index is there.
    try gate("fail", open: false)
    try gate("go", open: false)
    server.indexWait = .milliseconds(200)
    try write(page("Third."), to: root.appendingPathComponent("Guide.docc/Guide.md"))
    built = build()
    #expect(try await shows("Third."))
    let third = server.content.build
    let notReady = try await get("/%70agefind/pagefind.js", from: server)
    #expect(notReady.status == 503 && notReady.text.contains("<script data-build=\"\(third)\">"))
    func response(_ path: String, method: String = "GET") throws -> PreviewServer.Response {
        server.response(to: try #require(PreviewServer.Request("\(method) \(path) HTTP/1.1\r\nHost: localhost\r\n\r\n")))
    }
    #expect(try response("/./pagefind/pagefind.js").status == "503 Service Unavailable")
    // Another directory, unless the disk ignores case, and files elsewhere do not wait.
    let site = try #require(server.content.site)
    let ignoresCase = FileManager.default.fileExists(atPath: site.deletingLastPathComponent().appendingPathComponent(site.lastPathComponent.uppercased()).path)
    #expect(try response("/Pagefind/pagefind.js").status == (ignoresCase ? "503 Service Unavailable" : "404 Not Found"))
    #expect(try response("/documentation/missing/").status == "404 Not Found")
    // At once, as for any address that cannot be a file of the site, and for the theme's files.
    #expect(try response("/pagefind/../index.html").status == "404 Not Found")
    #expect(try response("/pagefind/help.html").status == "200 OK")
    var head = Data()
    try response("/pagefind/pagefind.js", method: "HEAD").write { head.append(contentsOf: $0); return true }
    #expect(String(decoding: head, as: UTF8.self).hasPrefix("HTTP/1.1 503") && String(decoding: head, as: UTF8.self).hasSuffix("\r\n\r\n"))
    try gate("go")
    try #require(finished(built))
    #expect(server.content.build != third && !server.content.indexing)
    #expect(try await get("/pagefind/pagefind.js", from: server).status == 200)
    #expect(try FileManager.default.contentsOfDirectory(atPath: sites.path).filter { $0.hasPrefix("site-") }.count == 2)
}

/// Before a site has worked, one that Pagefind failed on is the newest, and stays until two newer ones replace it.
@Test func previewWhilePagefindFails() throws {
    // This Pagefind writes down where it runs, and works once there is a file 'works' next to it.
    let pagefind = """
        pwd >> "$(dirname "$0")/sites"
        if [ ! -e "$(dirname "$0")/works" ]; then exit 1; fi
        for output; do :; done
        mkdir -p "$output" && echo > "$output/pagefind.js"
        """
    let path = try tools(["pagefind": pagefind])
    let root = try directory(["doxie.yml": "site_name: A\ndocs:\n  - catalog: Guide.docc\n", "Guide.docc/Guide.md": page("First.")])
    let preview = try Preview(configuration: root.appendingPathComponent("doxie.yml"), port: 0, environment: ["PATH": path + ":/usr/bin:/bin"]) { _ in }
    preview.build()
    #expect(preview.server.content.site == nil && preview.server.content.problem != nil)
    preview.build()
    try write("", to: URL(fileURLWithPath: path).appendingPathComponent("works"))
    preview.build()
    #expect(preview.server.content.problem == nil)

    let sites = try text(URL(fileURLWithPath: path).appendingPathComponent("sites")).split(separator: "\n").map { URL(fileURLWithPath: String($0)).lastPathComponent }
    let directory = try #require(preview.server.content.site).deletingLastPathComponent()
    #expect(sites.count == 3)
    #expect(Set(try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix("site-") }) == Set(sites.suffix(2)))
}

/// A browser may load a file of the theme in 'pagefind' before Pagefind replaces it, so the page loads again after.
@Test func previewOfAThemeFileThatPagefindReplaces() throws {
    let path = try tools(["pagefind": "for output; do :; done\nmkdir -p \"$output\" && echo index > \"$output/pagefind.js\"\n"])
    let yaml = "site_name: A\ntheme:\n  custom_dir: theme\ndocs:\n  - catalog: Guide.docc\n"
    let root = try directory(["doxie.yml": yaml, "Guide.docc/Guide.md": page("First."), "theme/pagefind/help.html": "<h1>Help</h1>\n"])
    let preview = try Preview(configuration: root.appendingPathComponent("doxie.yml"), port: 0, environment: ["PATH": path + ":/usr/bin:/bin"]) { _ in }
    preview.build()
    let first = try #require(preview.server.content.site)
    #expect(preview.server.content.build == first.lastPathComponent)

    try write("the theme's copy\n", to: root.appendingPathComponent("theme/pagefind/pagefind.js"))
    preview.build()
    let second = try #require(preview.server.content.site)
    #expect(second != first && preview.server.content.build != second.lastPathComponent)
    #expect(try text(second.appendingPathComponent("pagefind/pagefind.js")) == "index\n")
}

/// Files that are neither in a catalog nor in a target, and a directory that is missing at first.
@Test func previewOfFilesElsewhere() throws {
    let yaml = "site_name: A\nsearch: false\ndocs:\n  - catalog: Guide.docc\n"
    let root = try directory(["doxie.yml": yaml, "Guide.docc/Guide.md": page("@Snippet(path: \"Examples/a.txt\")"), "Examples/a.txt": "1"])
    let preview = try Preview(configuration: root.appendingPathComponent("doxie.yml"), port: 0) { _ in }
    func problem(after change: String, _ body: () throws -> Void) throws -> String? {
        try body()
        #expect(try nextChange(preview) == change)
        preview.build()
        return preview.server.content.problem
    }
    func file(_ path: String) -> URL { root.appendingPathComponent(path) }

    preview.build()
    #expect(preview.server.content.problem == nil)
    let first = preview.server.content.build
    #expect(try problem(after: "a.txt") { try write("22", to: file("Examples/a.txt")) } == nil)
    #expect(preview.server.content.build != first)
    #expect(try problem(after: "Guide.md") { try write(page("@Snippet(path: \"Examples/b.txt\")"), to: file("Guide.docc/Guide.md")) }?.contains("cannot read 'Examples/b.txt'") == true)
    #expect(try problem(after: "b.txt") { try write("1", to: file("Examples/b.txt")) } == nil)

    // Somebody creates a directory with the name of the file.
    #expect(try problem(after: "Guide.md") { try write(page("@Snippet(path: \"Examples/c.txt\")"), to: file("Guide.docc/Guide.md")) } != nil)
    #expect(try problem(after: "c.txt") { try FileManager.default.createDirectory(at: file("Examples/c.txt"), withIntermediateDirectories: true) } != nil)
    #expect(
        try problem(after: "c.txt") {
            try FileManager.default.removeItem(at: file("Examples/c.txt"))
            try write("1", to: file("Examples/c.txt"))
        } == nil)

    #expect(try problem(after: "doxie.yml") { try write(yaml + "theme:\n  custom_dir: theme\n", to: file("doxie.yml")) }?.contains("there is no directory") == true)
    #expect(try problem(after: "theme") { try FileManager.default.createDirectory(at: file("theme"), withIntermediateDirectories: true) } == nil)

    // Builds that fail at the end leave nothing behind. The last two sites stay.
    let sites = try #require(preview.server.content.site).deletingLastPathComponent()
    for number in 1...3 {
        #expect(try problem(after: "base.mustache") { try write("{{#\(number)}}", to: file("theme/base.mustache")) } != nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: sites.path).filter { $0.hasPrefix("site-") }.count == 2)
    }
}

/// SwiftPM does not say where a target is if it has no files.
@Test func previewOfTargetsWithoutFiles() throws {
    let targets = ".target(name: \"A\"), .target(name: \"B\", path: \"Code/B\")"
    let root = try directory([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"Kit\", targets: [\(targets)])\n",
        "Sources/A/A.swift": "public struct One {}\n", "doxie.yml": "site_name: A\nsearch: false\ndocs:\n  - target: A\n", "log": "",
    ])
    let preview = try Preview(configuration: root.appendingPathComponent("doxie.yml"), port: 0) { _ in }
    preview.build()
    // There is no directory for it.
    #expect(preview.server.content.problem?.hasSuffix("'swift package describe' failed; see its messages above") == true)
    // This is not a file that helps. Otherwise, the messages in a log would lead to another build, and so on.
    try write("more", to: root.appendingPathComponent("log"))
    try write("", to: root.appendingPathComponent("Code/B/B.swift"))
    #expect(try nextChange(preview) == "B.swift")
    preview.build()
    #expect(preview.server.content.problem == nil)

    let file = root.appendingPathComponent("Sources/A/A.swift")
    try FileManager.default.removeItem(at: file)
    #expect(try nextChange(preview) == "A.swift")
    preview.build()
    #expect(preview.server.content.problem?.hasSuffix("target 'A' has no source files") == true)
    try write("public struct One {}\n", to: file)
    #expect(try nextChange(preview) == "A.swift")
    preview.build()
    #expect(preview.server.content.problem == nil)
}

/// SwiftPM leaves out a target whose directory is empty. This must not hide that the whole project is a module here.
@Test func previewOfAModuleAroundThePackage() throws {
    let root = try directory([
        "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"Kit\", targets: [.target(name: \"A\"), .target(name: \"Empty\")])\n",
        "Sources/A/A.swift": "public struct One {}\n", "Sources/Empty/.keep": "", "Other/Extra.swift": "struct Extra {}\n",
    ])
    try write("site_name: A\nsearch: false\nmodules:\n  M: \(root.path)\ndocs:\n  - target: A\n", to: root.appendingPathComponent("doxie.yml"))
    let preview = try Preview(configuration: root.appendingPathComponent("doxie.yml"), port: 0) { _ in }
    preview.build()
    #expect(preview.server.content.problem == nil)
    try write("struct Extra { var more = 1 }\n", to: root.appendingPathComponent("Other/Extra.swift"))
    #expect(try nextChange(preview) == "Extra.swift")
}

/// An article about this file would change it, which would lead to another build, and so on.
@Test func previewOfTheGeneratedFile() throws {
    let root = try directory([
        "doxie.yml": "site_name: A\nsearch: false\ndocs:\n  - catalog: Guide.docc\n", "a.txt": "1",
        "Guide.docc/Guide.md": page("@Snippet(path: \"./a.txt\")\n\n@Snippet(path: \"Guide.docc/DoxieDocs.symbols.json\")"),
    ])
    let preview = try Preview(configuration: root.appendingPathComponent("doxie.yml"), port: 0) { _ in }
    preview.build()
    #expect(preview.server.content.problem?.hasSuffix("Guide.md:9: error: dxd generates 'Guide.docc/DoxieDocs.symbols.json', so an article cannot show it") == true)
    #expect(Generator.filesShown(in: root.appendingPathComponent("Guide.docc"), root: root).map(\.lastPathComponent) == ["a.txt"])
}

/// Only then, the preview looks at the names of all files in the project.
@Test func documentationThatNeedsThePackage() throws {
    func needsPackage(_ article: String, _ yaml: String, package: Bool = true) throws -> Bool {
        let root = try directory(["Guide.docc/Guide.md": article, "doxie.yml": "site_name: A\n" + yaml])
        if package { try write("", to: root.appendingPathComponent("Package.swift")) }
        return SiteBuilder(root: root, configuration: try Configuration(contentsOf: root.appendingPathComponent("doxie.yml"))).needsPackage
    }
    let catalog = "docs:\n  - catalog: Guide.docc\n"
    #expect(try !needsPackage("# Guide", catalog))
    #expect(try needsPackage("@Snippet(path: \"f()\")", catalog))
    #expect(try !needsPackage("@Snippet(path: \"f()\")", catalog, package: false))
    #expect(try !needsPackage("@Snippet(path: \"f()\")", "modules:\n  M: Sources/M\n" + catalog))
    #expect(try needsPackage("# Guide", "docs:\n  - target: A\n"))
}

/// What the tools print is part of the problem, and the code is only compiled if it is different.
@Test func previewOfATarget() async throws {
    let manifest = "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"Kit\", targets: [.target(name: \"A\")])\n"
    let root = try directory([
        "Package.swift": manifest, "Sources/A/A.swift": "public struct One {}\n", "Sources/A/A.docc/A.md": "# ``A``\n\nFirst.\n",
        "doxie.yml": "site_name: A\nsearch: false\ndocs:\n  - target: A\n",
    ])
    let preview = try Preview(configuration: root.appendingPathComponent("doxie.yml"), port: 0) { _ in }
    preview.server.start()
    preview.build()
    #expect(preview.server.content.problem == nil)
    let symbols = root.appendingPathComponent(".build/doxiedocs/symbols/A.symbols.json")
    let compiled = try FileManager.default.attributesOfItem(atPath: symbols.path)[.modificationDate] as? Date

    try write("# ``A``\n\nSecond.\n", to: root.appendingPathComponent("Sources/A/A.docc/A.md"))
    #expect(try nextChange(preview) == "A.md")
    preview.build()
    let page = try await get("/documentation/a/", from: preview.server).text
    #expect(page.contains("Second.") && page.contains("One"))
    #expect(try FileManager.default.attributesOfItem(atPath: symbols.path)[.modificationDate] as? Date == compiled)

    try write("public struct One {}\npublic let two: Int = \"\"\n", to: root.appendingPathComponent("Sources/A/A.swift"))
    #expect(try nextChange(preview) == "A.swift")
    preview.build()
    let problem = try #require(preview.server.content.problem)
    #expect(problem.contains("A.swift:2:") && problem.contains("error: cannot convert value") && problem.hasSuffix("'swift build' failed; see its messages above"))

    try write("public struct One {}\npublic struct Two {}\n", to: root.appendingPathComponent("Sources/A/A.swift"))
    #expect(try nextChange(preview) == "A.swift")
    preview.build()
    #expect(try await get("/documentation/a/two/", from: preview.server).status == 200)
}

@Test func addressesOfThePreview() throws {
    let site = try directory([
        "site/index.html": "home", "site/404.html": "nothing here", "site/a b/index.html": "directory", "site/page.html": "page", "site/a.css": "0123456789",
        "site/x.unknown": "", "secret": "secret",
    ]).appendingPathComponent("site")
    let server = try PreviewServer(port: 0)
    server.content = .init(site: site, basePath: "/my%20kit/", build: "b")
    func answer(_ path: String, _ headers: String = "Host: localhost:1", method: String = "GET") throws -> (status: String, headers: [String: String], body: String) {
        let response = server.response(to: try #require(PreviewServer.Request("\(method) \(path) HTTP/1.1\r\n\(headers)\r\n\r\n")))
        var bytes = Data()
        response.write { bytes += $0; return true }
        let parts = String(decoding: bytes, as: UTF8.self).split(separator: "\r\n\r\n", maxSplits: 1, omittingEmptySubsequences: false)
        #expect((parts[0] + "\r\n").contains("\r\nContent-Length: \(parts[1].utf8.count)\r\n") || method == "HEAD")
        return (response.status, response.headers, String(parts[1]))
    }
    for (path, start) in [("/my%20kit/", "home"), ("/my%20kit/?a#b", "home"), ("/my%20kit/a%20b/", "directory"), ("/my%20kit/page.html", "page")] {
        let answer = try answer(path)
        #expect(answer.status == "200 OK" && answer.body.hasPrefix(start + "<script data-build=\"b\">"), "\(path)")
    }
    for (path, location) in [("/", "/my%20kit/"), ("/my%20kit", "/my%20kit/"), ("/my%20kit/a%20b", "/my%20kit/a%20b/"), ("/my%20kit//a%20b?c=d", "/my%20kit/a%20b/?c=d")] {
        let answer = try answer(path)
        #expect(answer.status == "302 Found" && answer.headers["Location"] == location, "\(path)")
    }
    for path in ["/my%20kit/page", "/my%20kit/page.html/", "/page.html", "/my%20kit/../secret", "/my%20kit/%2e%2e/secret", "/my%20kit/..%2Fsecret", "/my%20kit/page.html%00"] {
        let answer = try answer(path)
        #expect(answer.status == "404 Not Found" && answer.body.hasPrefix("nothing here<script"), "\(path)")
    }
    #expect(try answer("/my%20kit/x.unknown").headers["Content-Type"] == "application/octet-stream")
    #expect(try answer("/my%20kit/", method: "POST").status == "405 Method Not Allowed")
    // Another website that says it is on this computer.
    for host in ["Host: example.org", "Host: localhost.example.org", "Host:", "X: localhost"] { #expect(try answer("/my%20kit/", host).status == "403 Forbidden", "\(host)") }

    for (range, status, part) in [
        ("bytes=2-4", "206 Partial Content", "234"), ("bytes=7-", "206 Partial Content", "789"), ("bytes=-2", "206 Partial Content", "89"),
        ("bytes=8-99", "206 Partial Content", "89"), ("bytes=-99", "206 Partial Content", "0123456789"), ("bytes=10-", "416 Range Not Satisfiable", ""),
        ("bytes=5-3", "416 Range Not Satisfiable", ""), ("bytes=99999999999999999999-", "416 Range Not Satisfiable", ""),
        ("bytes=-", "200 OK", "0123456789"), ("lines=1-2", "200 OK", "0123456789"),
    ] {
        let answer = try answer("/my%20kit/a.css", "Host: 127.0.0.1\r\nRange: \(range)")
        #expect(answer.status == status && answer.body == part, "\(range)")
    }
    #expect(try answer("/my%20kit/a.css", "host: 127.0.0.1\r\nrange: bytes=2-4").headers["Content-Range"] == "bytes 2-4/10")
    #expect(try answer("/my%20kit/a.css", method: "HEAD").body == "")

    // A video can be larger than the memory. Nobody reads more of it than the browser asks for.
    let video = try #require(PreviewServer.Request("GET /my%20kit/a.css HTTP/1.1\r\nHost: localhost\r\nRange: bytes=2-4\r\n\r\n"))
    guard case .file(let file, 2..<5) = server.response(to: video).body else { throw DoxieDocsError("this is not a part of a file") }
    #expect(try file.offset() == 10)

    for request in ["", "GET\r\n\r\n", "GET / HTTP/2\r\n\r\n", "GET http://example.org/ HTTP/1.1\r\n\r\n"] { #expect(PreviewServer.Request(request) == nil) }
}

@Test func connectionsToThePreview() async throws {
    let site = try directory(["index.html": "home", "large.css": String(repeating: "0123456789", count: 1_000_000)])
    let server = try PreviewServer(port: 0)
    server.content.site = site
    server.start()
    let large = try await get("/large.css", from: server)
    #expect(large.text.count == 10_000_000 && large.type == "text/css; charset=utf-8")
    let head = try await get("/large.css", from: server, method: "HEAD")
    #expect(head.status == 200 && head.text.isEmpty)
    // Several at once, as a browser does.
    let answers = try await withThrowingTaskGroup(of: Int.self) { group in
        for _ in 0..<40 { group.addTask { try await get("/", from: server).status } }
        return try await group.reduce(into: []) { $0.append($1) }
    }
    #expect(answers == Array(repeating: 200, count: 40))

    let error = #expect(throws: (any Error).self) { try PreviewServer(port: server.port) }
    #expect("\(try #require(error))" == "port \(server.port) is in use; choose another one with '--port'")
    let missing = #expect(throws: (any Error).self) { try Preview(configuration: site.appendingPathComponent("doxie.yml"), port: 0) { _ in } }
    #expect("\(try #require(missing))".hasSuffix("/doxie.yml; 'dxd init' creates one"))
}

@Test func changesInADirectory() throws {
    let root = try directory(["a/b.md": "1", "a/c.docc/d.md": "1", "a/DoxieDocs.symbols.json": "1", "a/.hidden/e": "1", "f": "1"])
    let place = root.appendingPathComponent("a")
    try FileManager.default.createSymbolicLink(at: place.appendingPathComponent("link"), withDestinationURL: root.appendingPathComponent("f"))
    func change(_ file: String, _ text: String?) throws -> String? {
        let old = Snapshot(place)
        let url = root.appendingPathComponent(file)
        if let text { try write(text, to: url) } else { try FileManager.default.removeItem(at: url) }
        return Snapshot(place).firstDifference(from: old).map { URL(fileURLWithPath: $0).lastPathComponent }
    }
    #expect(Snapshot(place) == Snapshot(place))
    #expect(try change("a/b.md", "2") == "b.md", "the size is the same, but not the date")
    #expect(try change("a/c.docc/d.md", "22") == "d.md")
    #expect(try change("a/new/g.md", "1") == "g.md")
    #expect(try change("a/new/g.md", nil) == "g.md")
    #expect(try change("a/new", nil) == "new", "an empty directory")
    #expect(try change("f", "22") == "link", "the link leads to this file")
    for ignored in ["a/DoxieDocs.symbols.json", "a/.hidden/e", "elsewhere"] { #expect(try change(ignored, "22") == nil, "\(ignored)") }

    let old = Snapshot(place)
    _ = try change("a/c.docc/d.md", "333")
    #expect(Snapshot(place) != old && Snapshot(place).withoutCatalogs == old.withoutCatalogs)

    let names = Snapshot(root, .names)
    _ = try change("a/b.md", "4444")
    #expect(names.now == names)
    _ = try change("a/b.md", nil)
    #expect(names.now.firstDifference(from: names)?.hasSuffix("/a/b.md") == true)

    let nothing = Snapshot(root.appendingPathComponent("nothing"))
    #expect(nothing.now == nothing)
    try FileManager.default.createDirectory(at: root.appendingPathComponent("nothing"), withIntermediateDirectories: true)
    #expect(nothing.now.firstDifference(from: nothing)?.hasSuffix("/nothing") == true)
}
