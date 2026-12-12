@testable import AcmeAuth
import AcmeNetworking
import Foundation
import Testing

private actor StubTransport: HTTPTransport {
    private(set) var paths: [String] = []
    var status = 200

    func fail(with status: Int) { self.status = status }

    func send(_ request: HTTPRequest) throws -> HTTPResponse {
        paths.append(request.url.path())
        let payload = SessionPayload(
            userID: "user-1",
            accessToken: "fresh",
            expiresAt: .now.addingTimeInterval(3600),
            refreshToken: "refresh"
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return HTTPResponse(statusCode: status, body: try encoder.encode(payload))
    }
}

private func session(expiresIn interval: TimeInterval) -> AuthenticatedSession {
    AuthenticatedSession(
        userID: "user-1",
        accessToken: .init(value: "stored", expiresAt: .now.addingTimeInterval(interval)),
        refreshToken: "refresh"
    )
}

private func makeManager(
    stored: AuthenticatedSession?,
    transport: StubTransport = StubTransport()
) throws -> SessionManager {
    let configuration = AcmeAuth.Configuration(issuer: "acme")
    let client = try APIClient(
        configuration: .init(baseURL: URL(string: "https://api.example.com")!, retryPolicy: .init(maximumAttempts: 1)),
        transport: transport
    )
    return SessionManager(
        service: .live(client: client, configuration: configuration),
        vault: InMemoryTokenVault(session: stored),
        configuration: configuration
    )
}

@Test func restoresAValidSessionWithoutRefreshing() async throws {
    let transport = StubTransport()
    let manager = try makeManager(stored: session(expiresIn: 3600), transport: transport)
    try await manager.restoreSession()
    #expect(await manager.currentSession?.accessToken.value == "stored")
    #expect(await transport.paths.isEmpty)
}

@Test func refreshesAnExpiredSessionOnRestore() async throws {
    let manager = try makeManager(stored: session(expiresIn: -10))
    try await manager.restoreSession()
    #expect(await manager.currentSession?.accessToken.value == "fresh")
}

@Test func overloadsReachTheService() async throws {
    let transport = StubTransport()
    let manager = try makeManager(stored: nil, transport: transport)
    try await manager.signIn(username: "a", password: "b")
    try await manager.signIn(with: SSOAssertion(provider: "okta", payload: "jwt"))
    #expect(await transport.paths == ["/oauth/token", "/oauth/token"])
}

@Test func unauthorizedBecomesInvalidCredentials() async throws {
    let transport = StubTransport()
    await transport.fail(with: 401)
    let manager = try makeManager(stored: nil, transport: transport)
    await #expect(throws: AuthenticationError.invalidCredentials) {
        try await manager.signIn(username: "a", password: "b")
    }
}

@MainActor
@Test func storeReflectsRestoreAndSignOut() async throws {
    let store = SessionStore(manager: try makeManager(stored: session(expiresIn: 3600)))
    await store.restore()
    #expect(store.isSignedIn)
    await store.signOut()
    #expect(store.state == .signedOut)
}

@Test func descriptionRedactsTokens() {
    #expect(!session(expiresIn: 1).description.contains("stored"))
}
