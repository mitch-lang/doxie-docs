import DoxieDocsCore
import Foundation

/// Shows a site in the browsers on this computer.
///
/// This is not for other computers: there is one thread for each request, and no encryption.
final class PreviewServer: @unchecked Sendable {
    /// What the server shows. The browser loads its page again when `build` changes.
    struct Content {
        /// `nil` if there is no site yet.
        var site: URL?
        /// The address of the top of the site, with a slash at the end.
        var basePath = "/"
        var build = ""
        /// Why there is no newer site.
        var problem: String?
        /// Whether Pagefind is still writing the search index of `site`.
        var indexing = false
        /// Whether a request for a file of the index stopped waiting before Pagefind was done.
        var gaveUpOnIndex = false
        /// The files and directories in `pagefind` from before Pagefind ran, which a theme can put there, such as
        /// `pagefind/help.html`.
        var themeFiles: Set<String> = []
    }

    /// How long a request for a file of the search index waits for Pagefind. Set it before `start()`.
    var indexWait: Duration = .seconds(60)
    /// How many requests wait for the index now.
    private var waiting = 0
    var requestsWaitingForTheIndex: Int { lock.withLock { waiting } }

    let port: UInt16
    private let listener: Int32
    private let lock = NSLock()
    private var current = Content()

    var content: Content {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }

    /// - Parameter port: `0` for any that is free.
    init(port: UInt16) throws {
        #if canImport(Darwin)
        listener = socket(AF_INET, SOCK_STREAM, 0)
        #else
        listener = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        guard listener >= 0 else { throw DoxieDocsError("cannot open a network connection: \(String(cString: strerror(errno)))") }
        Self.keepFromOtherPrograms(listener)
        // Otherwise, the port stays in use for a while after the server ends.
        var yes: Int32 = 1
        setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        // Only this computer, and not the network that it is in.
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let result = withUnsafeMutablePointer(to: &address) { [listener] in
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                bind(listener, address, size) == 0 && listen(listener, 16) == 0 ? getsockname(listener, address, &size) : -1
            }
        }
        guard result == 0 else {
            let reason = errno == EADDRINUSE ? "port \(port) is in use; choose another one with '--port'" : "cannot use port \(port): \(String(cString: strerror(errno)))"
            close(listener)
            throw DoxieDocsError(reason)
        }
        self.port = UInt16(bigEndian: address.sin_port)
    }

    deinit { close(listener) }

    /// Answers requests until the program ends.
    func start() {
        Thread.detachNewThread { [self] in
            while true {
                let connection = accept(listener, nil, nil)
                if connection < 0 {
                    // For example, too many open files.
                    Thread.sleep(forTimeInterval: 0.05)
                    continue
                }
                Thread.detachNewThread { [self] in
                    Self.keepFromOtherPrograms(connection)
                    answer(connection)
                    close(connection)
                }
            }
        }
    }

    /// Swift and DocC would keep the port open if they run longer than this program.
    private static func keepFromOtherPrograms(_ descriptor: Int32) { _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC) }

    private func answer(_ connection: Int32) {
        // Browsers open connections in advance, and may not use them.
        var limit = timeval(tv_sec: 10, tv_usec: 0)
        setsockopt(connection, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(connection, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        // A browser that goes away must not end this program.
        #if canImport(Darwin)
        var yes: Int32 = 1
        setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        let flags: Int32 = 0
        #else
        let flags = Int32(MSG_NOSIGNAL)
        #endif

        var head = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while head.range(of: Data("\r\n\r\n".utf8)) == nil {
            let count = recv(connection, &buffer, buffer.count, 0)
            guard count > 0, head.count < 65536 else { return }
            head.append(contentsOf: buffer[..<count])
        }
        let response = Request(String(decoding: head, as: UTF8.self)).map(response) ?? Response(status: "400 Bad Request")
        response.write { bytes in
            var sent = 0
            while sent < bytes.count {
                let count = send(connection, bytes.baseAddress! + sent, bytes.count - sent, flags)
                if count <= 0 { return false }
                sent += count
            }
            return true
        }
    }
}

// MARK: - Requests and responses

extension PreviewServer {
    struct Request {
        var method: String
        /// As in the address, with `%20` and the like.
        var path: String
        var query: String
        /// The names are in lower case.
        var headers: [String: String] = [:]

        /// - Parameter head: The lines before the first empty one.
        init?(_ head: String) {
            let lines = head.split(separator: "\r\n", omittingEmptySubsequences: false).prefix { !$0.isEmpty }
            let parts = (lines.first ?? "").split(separator: " ")
            guard parts.count == 3, parts[2].hasPrefix("HTTP/1."), parts[1].hasPrefix("/") else { return nil }
            method = String(parts[0])
            path = String(parts[1].prefix { $0 != "?" })
            query = String(parts[1].dropFirst(path.count))
            for line in lines.dropFirst() {
                let parts = line.split(separator: ":", maxSplits: 1)
                if parts.count == 2 { headers[parts[0].lowercased()] = parts[1].trimmingCharacters(in: .whitespaces) }
            }
        }
    }

    struct Response {
        var status = "200 OK"
        var headers: [String: String] = [:]
        var body = Body.data(Data())
        var isHead = false

        enum Body {
            case data(Data)
            /// A part of a file, which can be too large to keep in memory.
            case file(FileHandle, Range<Int>)
        }

        /// - Parameter send: Returns `false` if nobody receives the answer any more.
        func write(to send: (UnsafeRawBufferPointer) -> Bool) {
            let length = switch body {
            case .data(let data): data.count
            case .file(_, let range): range.count
            }
            // The next build can change every file.
            let headers = headers.merging(["Content-Length": "\(length)", "Connection": "close", "Cache-Control": "no-store"]) { $1 }
            let lines = ["HTTP/1.1 \(status)"] + headers.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
            guard Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8).withUnsafeBytes(send), !isHead else { return }

            switch body {
            case .data(let data):
                _ = data.withUnsafeBytes(send)
            case .file(let file, let range):
                guard lseek(file.fileDescriptor, off_t(range.lowerBound), SEEK_SET) >= 0 else { return }
                var buffer = [UInt8](repeating: 0, count: min(range.count, 1 << 18))
                var left = range.count
                while left > 0 {
                    let count = read(file.fileDescriptor, &buffer, min(left, buffer.count))
                    guard count > 0, buffer[..<count].withUnsafeBytes(send) else { return }
                    left -= count
                }
            }
        }
    }

    func response(to request: Request) -> Response {
        // A website can give its own name the address of this computer, and would then be able to read the pages.
        let host = (request.headers["host"] ?? "").prefix { $0 != ":" }
        guard ["127.0.0.1", "localhost"].contains(host) else { return Response(status: "403 Forbidden") }
        guard ["GET", "HEAD"].contains(request.method) else { return Response(status: "405 Method Not Allowed", headers: ["Allow": "GET, HEAD"]) }

        var response = request.path == "/.dxd/status" ? Self.status(content) : pageAfterTheIndex(request)
        response.isHead = request.method == "HEAD"
        return response
    }

    /// The page, after waiting for the index if it is a file of it.
    private func pageAfterTheIndex(_ request: Request) -> Response {
        var content = content
        guard content.indexing, Self.isInIndex(request, content) else { return Self.page(request, content) }
        content = waitForTheIndex()
        guard content.indexing else { return Self.page(request, content) }
        // Pagefind may be writing the file. A page loads again once the index is there.
        let page = "<!DOCTYPE html>\n<meta charset=\"utf-8\">\n<title>dxd</title>\n<body><p>The search index is not ready yet.</p>\n"
        var response = Self.html(Data(page.utf8), status: "503 Service Unavailable", content)
        response.headers["Retry-After"] = "1"
        return response
    }

    /// Whether the request is for a file that Pagefind writes, read as `page` reads it.
    private static func isInIndex(_ request: Request, _ content: Content) -> Bool {
        guard let site = content.site, let names = names(in: request, below: content.basePath)?.filter({ $0 != "." }),
              names.first?.lowercased() == "pagefind" else { return false }
        let ignoresCase = ignoresCase(site)
        guard names.first == "pagefind" || ignoresCase else { return false }
        func key(_ path: String) -> String { ignoresCase ? path.lowercased() : path }
        let theme = Set(content.themeFiles.map(key))
        let path = names.joined(separator: "/")
        return ![path, path + "/index.html"].contains { theme.contains(key($0)) }
    }

    /// The directories and the file that the address names below the top of the site, or `nil` if it cannot be a file there.
    private static func names(in request: Request, below basePath: String) -> [String]? {
        guard request.path.hasPrefix(basePath) else { return nil }
        let names = request.path.dropFirst(basePath.count).split(separator: "/").map { $0.removingPercentEncoding ?? String($0) }
        return names.contains(where: { $0 == ".." || $0.contains("/") || $0.contains("\0") }) ? nil : names
    }

    /// Whether the disk of the site finds a file by its name in another case, as the ones of macOS usually do.
    private static func ignoresCase(_ site: URL) -> Bool {
        let other = site.deletingLastPathComponent().appendingPathComponent(site.lastPathComponent.uppercased())
        return other != site && FileManager.default.fileExists(atPath: other.path)
    }

    /// A page with the script that loads it again after a change.
    private static func html(_ data: Data, status: String = "200 OK", _ content: Content) -> Response {
        let script = "<script data-build=\"\(content.build)\">\(String(decoding: PackageResources.preview_js, as: UTF8.self))</script>\n"
        return Response(status: status, headers: ["Content-Type": "text/html; charset=utf-8"], body: .data(data + Data(script.utf8)))
    }

    /// A browser may not try again to load a script that was not there, so a request for a file of the index waits until
    /// Pagefind has written it. If that takes too long, the page loads again once the index is there.
    private func waitForTheIndex() -> Content {
        lock.withLock { waiting += 1 }
        defer { lock.withLock { waiting -= 1 } }
        let deadline = ContinuousClock.now + indexWait
        var latest = content
        while latest.indexing, ContinuousClock.now < deadline {
            Thread.sleep(forTimeInterval: 0.05)
            latest = content
        }
        // Under one lock, so that the index is either done here, or 'indexed' learns that this request gave up.
        return lock.withLock {
            if current.indexing { current.gaveUpOnIndex = true }
            return current
        }
    }

    /// Pagefind has written the index of `site`. If a request stopped waiting for it, or Pagefind replaced a file of the theme
    /// that the browser may have loaded, the browser loads the page again.
    func indexed(_ site: URL, replacedThemeFiles: Bool = false) {
        lock.withLock {
            guard current.site == site else { return }
            current.indexing = false
            if current.gaveUpOnIndex || replacedThemeFiles { current.build += "-indexed" }
            current.gaveUpOnIndex = false
        }
    }

    private static func status(_ content: Content) -> Response {
        struct Status: Encodable { var build: String, problem: String? }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let body = try? encoder.encode(Status(build: content.build, problem: content.problem))
        return Response(headers: ["Content-Type": "application/json"], body: .data(body ?? Data()))
    }

    private static func page(_ request: Request, _ content: Content) -> Response {
        func html(_ data: Data, status: String = "200 OK") -> Response { Self.html(data, status: status, content) }
        func redirect(to address: String) -> Response { Response(status: "302 Found", headers: ["Location": address]) }

        guard let site = content.site else {
            let page = "<!DOCTYPE html>\n<meta charset=\"utf-8\">\n<title>dxd</title>\n<body><p>There is no site yet.</p>\n"
            return html(Data(page.utf8), status: "503 Service Unavailable")
        }
        guard request.path.hasPrefix(content.basePath) else {
            if request.path == "/" || request.path + "/" == content.basePath { return redirect(to: content.basePath) }
            return notFound()
        }
        func notFound() -> Response {
            html((try? Data(contentsOf: site.appendingPathComponent("404.html"))) ?? Data("Not found".utf8), status: "404 Not Found")
        }

        guard let names = names(in: request, below: content.basePath) else { return notFound() }
        var file = names.reduce(site) { $0.appendingPathComponent($1) }
        if isDirectory(file) {
            // Otherwise, the links on the page would lead elsewhere.
            if !request.path.hasSuffix("/") {
                let path = request.path.dropFirst(content.basePath.count).split(separator: "/").joined(separator: "/")
                return redirect(to: content.basePath + path + "/" + request.query)
            }
            file.appendPathComponent("index.html")
        } else if request.path.hasSuffix("/") {
            return notFound()
        }
        if ["html", "htm"].contains(file.pathExtension.lowercased()) { return (try? Data(contentsOf: file)).map { html($0) } ?? notFound() }
        guard let handle = try? FileHandle(forReadingFrom: file), let size = try? Int(handle.seekToEnd()) else { return notFound() }
        let type = types[file.pathExtension.lowercased()] ?? "application/octet-stream"
        return part(of: handle, size: size, range: request.headers["range"], type: type)
    }

    /// Safari only plays videos from a server that can send a part of a file.
    private static func part(of file: FileHandle, size: Int, range: String?, type: String) -> Response {
        let headers = ["Content-Type": type, "Accept-Ranges": "bytes"]
        guard let match = range?.wholeMatch(of: /bytes=(\d*)-(\d*)/), !(match.1.isEmpty && match.2.isEmpty) else {
            return Response(headers: headers, body: .file(file, 0..<size))
        }
        // Without a start, this is the number of bytes at the end.
        let first = match.1.isEmpty ? max(0, size - (Int(match.2) ?? size)) : Int(match.1) ?? size
        let last = match.1.isEmpty || match.2.isEmpty ? size - 1 : min(Int(match.2) ?? size, size - 1)
        guard first <= last else { return Response(status: "416 Range Not Satisfiable", headers: ["Content-Range": "bytes */\(size)"]) }
        return Response(
            status: "206 Partial Content", headers: headers.merging(["Content-Range": "bytes \(first)-\(last)/\(size)"]) { $1 },
            body: .file(file, first..<last + 1)
        )
    }

    private static let types = [
        "css": "text/css; charset=utf-8", "js": "text/javascript; charset=utf-8", "mjs": "text/javascript; charset=utf-8",
        "txt": "text/plain; charset=utf-8", "json": "application/json", "xml": "application/xml", "pdf": "application/pdf",
        "zip": "application/zip", "wasm": "application/wasm", "svg": "image/svg+xml", "png": "image/png", "jpg": "image/jpeg",
        "jpeg": "image/jpeg", "gif": "image/gif", "webp": "image/webp", "avif": "image/avif", "ico": "image/x-icon",
        "mp4": "video/mp4", "m4v": "video/mp4", "mov": "video/quicktime", "webm": "video/webm", "mp3": "audio/mpeg",
        "woff": "font/woff", "woff2": "font/woff2", "ttf": "font/ttf", "otf": "font/otf",
    ]
}
