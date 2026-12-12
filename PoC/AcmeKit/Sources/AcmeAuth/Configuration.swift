import Foundation

/// Authentication configuration. `AcmeNetworking` declares an unrelated type with the same name.
public struct Configuration: Sendable, Equatable {
    public var issuer: String
    public var refreshLeeway: TimeInterval

    public init(issuer: String, refreshLeeway: TimeInterval = 60) {
        self.issuer = issuer
        self.refreshLeeway = refreshLeeway
    }

    public func validate() throws {
        guard !issuer.isEmpty else {
            throw AuthenticationError.missingIssuer
        }
    }
}
