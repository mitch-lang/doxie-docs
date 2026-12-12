import Foundation

/// Decides how long to wait between attempts.
///
/// This file deliberately references nothing else in the module.
public struct RetryPolicy: Sendable, Equatable {
    public var maximumAttempts: Int
    public var baseDelay: Duration

    public init(maximumAttempts: Int = 3, baseDelay: Duration = .milliseconds(200)) {
        self.maximumAttempts = maximumAttempts
        self.baseDelay = baseDelay
    }

    // snippet.backoff
    /// Exponential backoff: `base`, `2 * base`, `4 * base`, and so on.
    public func delay(beforeAttempt attempt: Int) -> Duration? {
        guard attempt > 1 else { return .zero }
        guard attempt <= maximumAttempts else { return nil }
        return baseDelay * (1 << (attempt - 2))
    }
    // snippet.end
}
