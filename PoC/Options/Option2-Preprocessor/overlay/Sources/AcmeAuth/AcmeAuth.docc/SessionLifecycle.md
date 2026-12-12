# Session lifecycle

Production code embedded by path, region, and line range.

## Restoring a session

@Source(path: "Sources/AcmeAuth/SessionManager.swift", slice: "restore-session")

## Overloaded sign-in

@Source(
    path: "Sources/AcmeAuth/SessionManager.swift",
    slice: "sign-in"
)

## The observable store

@Source(path: "Sources/AcmeAuth/SessionStore.swift", slice: "session-store")

## Whole files

@Source(path: "Sources/AcmeNetworking/RetryPolicy.swift")

This one contains a fenced code block in a doc comment:

@Source(path: "Sources/AcmeAuth/SessionManager.swift")

## A line range

@Source(
    path: "Sources/AcmeAuth/AuthenticationService.swift",
    lines: "3-11"
)

## Side by side

@Row {
    @Column {
        @Source(path: "Sources/AcmeAuth/Configuration.swift")
    }
    @Column {
        @Source(path: "Sources/AcmeNetworking/Configuration.swift")
    }
}

## The syntax itself

```markdown
@Source(path: "Sources/AcmeAuth/SessionManager.swift")
```
