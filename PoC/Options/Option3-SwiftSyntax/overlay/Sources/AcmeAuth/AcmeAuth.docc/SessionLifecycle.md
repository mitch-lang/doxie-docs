# Session lifecycle

Production code embedded by symbol.

## Restoring a session

@Source(symbol: "SessionManager.restoreSession()")

Only its signature:

@Source(
    symbol: "SessionManager.restoreSession()",
    content: "signature"
)

Only its body:

@Source(symbol: "SessionManager.restoreSession()", content: "body")

## Overloads

@Source(symbol: "SessionManager.signIn(with: SSOAssertion)")

@Source(symbol: "SessionManager.signIn(username:password:)")

## Types

@Source(symbol: "AuthenticatedSession")

@Source(symbol: "AuthenticationService")

@Source(symbol: "SessionStore")

@Source(symbol: "AuthenticatedSession.init(userID:accessToken:refreshToken:)")

## Declared in extensions

@Source(symbol: "SessionManager.validToken(at:)")

@Source(symbol: "SessionStore.isSignedIn")

## Internal and private

@Source(symbol: "LiveAuthenticationService.exchange(grant:fields:)")

## Generic, attributed, async, throwing

@Source(symbol: "APIClient.send(_:bearerToken:)")

## The same name in two modules

@Row {
    @Column {
        @Source(symbol: "AcmeAuth.Configuration.validate()")
    }
    @Column {
        @Source(symbol: "AcmeNetworking.Configuration.validate()")
    }
}

## By path, with the same tool

@Source(path: "Sources/AcmeNetworking/RetryPolicy.swift", slice: "backoff")
