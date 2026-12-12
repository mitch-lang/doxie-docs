import Foundation

public struct Credentials: Sendable, Equatable {
    public var username: String
    public var password: String

    public init(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

public struct SSOAssertion: Sendable, Equatable {
    public var provider: String
    public var payload: String

    public init(provider: String, payload: String) {
        self.provider = provider
        self.payload = payload
    }
}

// snippet.authentication-service
/// Exchanges proof of identity for a session.
public protocol AuthenticationService: Sendable {
    func authenticate(with credentials: Credentials) async throws -> AuthenticatedSession
    func authenticate(with assertion: SSOAssertion) async throws -> AuthenticatedSession
    func refresh(_ session: AuthenticatedSession) async throws -> AuthenticatedSession
    func revoke(_ session: AuthenticatedSession) async throws
}
// snippet.end
