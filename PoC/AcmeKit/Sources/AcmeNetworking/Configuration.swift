import Foundation

/// Networking configuration. `AcmeAuth` declares an unrelated type with the same name.
public struct Configuration: Sendable, Equatable {
    public var baseURL: URL
    public var retryPolicy: RetryPolicy

    public init(baseURL: URL, retryPolicy: RetryPolicy = RetryPolicy()) {
        self.baseURL = baseURL
        self.retryPolicy = retryPolicy
    }

    public func validate() throws {
        guard baseURL.scheme == "https" else {
            throw APIError.insecureBaseURL(baseURL)
        }
    }
}
