/// Failures surfaced to callers of ``SessionManager``.
public enum AuthenticationError: Error, Equatable {
    case notSignedIn
    case invalidCredentials
    case missingIssuer
}
