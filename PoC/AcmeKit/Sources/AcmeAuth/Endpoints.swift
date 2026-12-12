import AcmeNetworking
import Foundation

struct SessionPayload: Codable, Sendable {
    var userID: String
    var accessToken: String
    var expiresAt: Date
    var refreshToken: String

    var session: AuthenticatedSession {
        AuthenticatedSession(
            userID: userID,
            accessToken: .init(value: accessToken, expiresAt: expiresAt),
            refreshToken: refreshToken
        )
    }
}

struct EmptyPayload: Codable, Sendable {}

struct TokenRequest: APIRequest {
    typealias Response = SessionPayload

    let method = "POST"
    let path = "oauth/token"
    let body: Data?

    init(grant: String, fields: [String: String], issuer: String) throws {
        var form = fields
        form["grant_type"] = grant
        form["issuer"] = issuer
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        body = try encoder.encode(form)
    }
}

struct RevokeRequest: APIRequest {
    typealias Response = EmptyPayload

    let method = "POST"
    let path = "oauth/revoke"
    let body: Data?

    init(refreshToken: String) throws {
        body = try JSONEncoder().encode(["token": refreshToken])
    }
}
