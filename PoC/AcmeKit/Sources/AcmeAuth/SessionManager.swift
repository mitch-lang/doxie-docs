import AcmeNetworking
import Foundation

/// Owns the lifetime of the signed-in session.
///
/// ```swift
/// let manager = try SessionManager(
///     configuration: auth, networking: networking, transport: URLSession.shared, storageURL: url)
/// try await manager.restoreSession()
/// ```
public actor SessionManager {
    public private(set) var currentSession: AuthenticatedSession?

    let service: any AuthenticationService
    let vault: any TokenVault
    let configuration: Configuration

    public init(
        configuration: Configuration,
        networking: AcmeNetworking.Configuration,
        transport: any HTTPTransport,
        storageURL: URL
    ) throws {
        try configuration.validate()
        let client = try APIClient(configuration: networking, transport: transport)
        self.init(
            service: .live(client: client, configuration: configuration),
            vault: FileTokenVault(url: storageURL),
            configuration: configuration
        )
    }

    init(service: any AuthenticationService, vault: any TokenVault, configuration: Configuration) {
        self.service = service
        self.vault = vault
        self.configuration = configuration
    }

    // snippet.restore-session
    /// Restores the persisted session, refreshing it first when it is about to expire.
    public func restoreSession() async throws {
        guard let stored = try await vault.load() else {
            throw AuthenticationError.notSignedIn
        }

        if stored.isExpired(leeway: configuration.refreshLeeway) {
            try await activate(service.refresh(stored))
        } else {
            currentSession = stored
        }
    }
    // snippet.end

    // snippet.sign-in
    @discardableResult
    public func signIn(with credentials: Credentials) async throws -> AuthenticatedSession {
        try await activate(service.authenticate(with: credentials))
    }

    @discardableResult
    public func signIn(with assertion: SSOAssertion) async throws -> AuthenticatedSession {
        try await activate(service.authenticate(with: assertion))
    }

    @discardableResult
    public func signIn(username: String, password: String) async throws -> AuthenticatedSession {
        try await signIn(with: Credentials(username: username, password: password))
    }
    // snippet.end

    public func signOut() async throws {
        guard let session = currentSession else { return }
        currentSession = nil
        try await vault.clear()
        try await service.revoke(session)
    }

    @discardableResult
    func activate(_ session: AuthenticatedSession) async throws -> AuthenticatedSession {
        try await vault.save(session)
        currentSession = session
        return session
    }
}
