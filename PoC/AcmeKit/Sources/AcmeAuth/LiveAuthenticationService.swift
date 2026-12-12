import AcmeNetworking
import Foundation

/// The production ``AuthenticationService``. Internal on purpose: callers only see the protocol.
struct LiveAuthenticationService: AuthenticationService {
    let client: APIClient
    let configuration: Configuration

    func authenticate(with credentials: Credentials) async throws -> AuthenticatedSession {
        try await exchange(
            grant: "password",
            fields: ["username": credentials.username, "password": credentials.password]
        )
    }

    func authenticate(with assertion: SSOAssertion) async throws -> AuthenticatedSession {
        try await exchange(
            grant: "urn:ietf:params:oauth:grant-type:jwt-bearer",
            fields: ["provider": assertion.provider, "assertion": assertion.payload]
        )
    }

    func refresh(_ session: AuthenticatedSession) async throws -> AuthenticatedSession {
        try await exchange(grant: "refresh_token", fields: ["refresh_token": session.refreshToken])
    }

    func revoke(_ session: AuthenticatedSession) async throws {
        try await client.send(
            RevokeRequest(refreshToken: session.refreshToken),
            bearerToken: session.accessToken.value
        )
    }

    // snippet.token-exchange
    private func exchange(grant: String, fields: [String: String]) async throws -> AuthenticatedSession {
        do {
            let request = try TokenRequest(grant: grant, fields: fields, issuer: configuration.issuer)
            return try await client.send(request).session
        } catch APIError.unexpectedStatus(401) {
            throw AuthenticationError.invalidCredentials
        }
    }
    // snippet.end
}

extension AuthenticationService where Self == LiveAuthenticationService {
    static func live(client: APIClient, configuration: Configuration) -> Self {
        LiveAuthenticationService(client: client, configuration: configuration)
    }
}
