import Foundation

extension SessionManager {
    /// Returns a token that is valid for at least the configured leeway.
    public func validToken(at date: Date = .now) async throws -> AuthenticatedSession.Token {
        guard let session = currentSession else {
            throw AuthenticationError.notSignedIn
        }
        guard session.isExpired(at: date, leeway: configuration.refreshLeeway) else {
            return session.accessToken
        }
        return try await activate(service.refresh(session)).accessToken
    }

    /// Runs `operation` with a valid token.
    public func withValidToken<Result: Sendable>(
        _ operation: @Sendable (AuthenticatedSession.Token) async throws -> Result
    ) async throws -> Result {
        try await operation(validToken())
    }
}
