import Foundation
import Observation

// snippet.session-store
/// UI-facing state. Views observe this store and never talk to ``SessionManager`` directly.
@MainActor
@Observable
public final class SessionStore {
    public enum State: Equatable, Sendable {
        case idle
        case restoring
        case signedIn(AuthenticatedSession)
        case signedOut
        case failed(String)
    }

    public private(set) var state: State = .idle

    @ObservationIgnored
    private let manager: SessionManager

    public init(manager: SessionManager) {
        self.manager = manager
    }

    public func restore() async {
        state = .restoring
        do {
            try await manager.restoreSession()
            await synchronize()
        } catch AuthenticationError.notSignedIn {
            state = .signedOut
        } catch {
            state = .failed(String(describing: error))
        }
    }

    private func synchronize() async {
        state = await manager.currentSession.map(State.signedIn) ?? .signedOut
    }
}
// snippet.end

extension SessionStore {
    @available(macOS 14, iOS 17, *)
    public var isSignedIn: Bool {
        if case .signedIn = state { true } else { false }
    }

    public func signOut() async {
        do {
            try await manager.signOut()
        } catch {
            // The local session is already gone; a failed revocation is not a UI error.
        }
        await synchronize()
    }
}
