# Session lifecycle

Production code through the native snippet directive, backed by a generated snippet graph.

## Restoring a session

@Snippet(path: "SessionManager.restoreSession()")

Only its body:

@Snippet(path: "SessionManager.restoreSession()#body")

## Overloads

@Snippet(path: "SessionManager.signIn(with: SSOAssertion)")

## The same name in two modules

@Row {
    @Column {
        @Snippet(path: "AcmeAuth.Configuration.validate()")
    }
    @Column {
        @Snippet(path: "AcmeNetworking.Configuration.validate()")
    }
}

## Files, regions, and line ranges

@Snippet(path: "Sources/AcmeAuth/SessionManager.swift")

@Snippet(path: "Sources/AcmeAuth/SessionManager.swift#sign-in")

@Snippet(path: "Sources/AcmeAuth/AuthenticationService.swift#L3-L11")
