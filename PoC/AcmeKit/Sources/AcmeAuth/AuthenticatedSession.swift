import Foundation

/// A signed-in user together with the credentials that prove it.
public struct AuthenticatedSession: Sendable, Equatable, Codable {
    public struct Token: Sendable, Equatable, Codable {
        public let value: String
        public let expiresAt: Date

        public init(value: String, expiresAt: Date) {
            self.value = value
            self.expiresAt = expiresAt
        }
    }

    public let userID: String
    public let accessToken: Token
    let refreshToken: String

    public init(userID: String, accessToken: Token, refreshToken: String) {
        precondition(!userID.isEmpty, "A session always belongs to a user")
        self.userID = userID
        self.accessToken = accessToken
        self.refreshToken = refreshToken
    }

    public func isExpired(at date: Date = .now, leeway: TimeInterval = 60) -> Bool {
        accessToken.expiresAt.addingTimeInterval(-leeway) <= date
    }
}

extension AuthenticatedSession: CustomStringConvertible {
    /// Never prints token material.
    public var description: String {
        "AuthenticatedSession(userID: \(userID), token: {redacted})"
    }
}
