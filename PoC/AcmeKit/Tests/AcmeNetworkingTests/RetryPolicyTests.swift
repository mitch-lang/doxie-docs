import AcmeNetworking
import Foundation
import Testing

@Test func backoffDoublesAndThenGivesUp() {
    let policy = RetryPolicy(maximumAttempts: 3, baseDelay: .milliseconds(100))
    #expect(policy.delay(beforeAttempt: 1) == .zero)
    #expect(policy.delay(beforeAttempt: 2) == .milliseconds(100))
    #expect(policy.delay(beforeAttempt: 3) == .milliseconds(200))
    #expect(policy.delay(beforeAttempt: 4) == nil)
}

@Test func insecureBaseURLIsRejected() {
    let url = URL(string: "http://api.example.com")!
    #expect(throws: APIError.insecureBaseURL(url)) {
        try Configuration(baseURL: url).validate()
    }
}
