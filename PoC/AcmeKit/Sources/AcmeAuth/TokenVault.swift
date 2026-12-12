import Foundation

/// Persists the current session between launches.
protocol TokenVault: Sendable {
    func load() async throws -> AuthenticatedSession?
    func save(_ session: AuthenticatedSession) async throws
    func clear() async throws
}

actor InMemoryTokenVault: TokenVault {
    private var session: AuthenticatedSession?

    init(session: AuthenticatedSession? = nil) {
        self.session = session
    }

    func load() -> AuthenticatedSession? { session }
    func save(_ session: AuthenticatedSession) { self.session = session }
    func clear() { session = nil }
}

struct FileTokenVault: TokenVault {
    let url: URL

    func load() throws -> AuthenticatedSession? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(AuthenticatedSession.self, from: Data(contentsOf: url))
    }

    func save(_ session: AuthenticatedSession) throws {
        try JSONEncoder().encode(session).write(to: url, options: [.atomic, .completeFileProtection])
    }

    func clear() throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }
}
