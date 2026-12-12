import Foundation

/// A typed endpoint.
public protocol APIRequest: Sendable {
    associatedtype Response: Decodable & Sendable
    var method: String { get }
    var path: String { get }
    var body: Data? { get }
}

public enum APIError: Error, Equatable {
    case insecureBaseURL(URL)
    case unexpectedStatus(Int)
}

public struct APIClient: Sendable {
    let configuration: Configuration
    let transport: any HTTPTransport

    public init(configuration: Configuration, transport: any HTTPTransport) throws {
        try configuration.validate()
        self.configuration = configuration
        self.transport = transport
    }

    /// Sends a typed request, retrying server errors according to the retry policy.
    @discardableResult
    public func send<Request: APIRequest>(
        _ request: Request,
        bearerToken: String? = nil
    ) async throws -> Request.Response where Request.Response: Sendable {
        var attempt = 1
        while true {
            let response = try await transport.send(makeRequest(request, bearerToken: bearerToken))
            switch response.statusCode {
            case 200..<300:
                return try decode(response.body)
            case 500..<600:
                attempt += 1
                guard let delay = configuration.retryPolicy.delay(beforeAttempt: attempt) else {
                    throw APIError.unexpectedStatus(response.statusCode)
                }
                try await Task.sleep(for: delay)
            default:
                throw APIError.unexpectedStatus(response.statusCode)
            }
        }
    }

    private func makeRequest(_ request: some APIRequest, bearerToken: String?) -> HTTPRequest {
        var headers = ["Accept": "application/json"]
        if let bearerToken {
            headers["Authorization"] = "Bearer \(bearerToken)"
        }
        return HTTPRequest(
            method: request.method,
            url: configuration.baseURL.appending(path: request.path),
            headers: headers,
            body: request.body
        )
    }

    private func decode<Value: Decodable>(_ data: Data) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Value.self, from: data)
    }
}
