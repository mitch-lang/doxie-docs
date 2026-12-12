# Command output captured by validate.py

## option1: swift build

```text
Workspaces/option1/Snippets/AcmeAuth/SessionManager.swift:12:45: error: cannot find type 'AuthenticatedSession' in scope
   |                                             `- error: cannot find type 'AuthenticatedSession' in scope
Workspaces/option1/Snippets/AcmeAuth/SessionManager.swift:14:22: error: cannot find type 'AuthenticationService' in scope
   |                      `- error: cannot find type 'AuthenticationService' in scope
Workspaces/option1/Snippets/AcmeAuth/SessionManager.swift:15:20: error: cannot find type 'TokenVault' in scope
   |                    `- error: cannot find type 'TokenVault' in scope
Workspaces/option1/Snippets/AcmeAuth/SessionManager.swift:33:23: error: cannot find type 'AuthenticationService' in scope
   |                       `- error: cannot find type 'AuthenticationService' in scope
Workspaces/option1/Snippets/AcmeAuth/SessionManager.swift:33:57: error: cannot find type 'TokenVault' in scope
   |                                                         `- error: cannot find type 'TokenVault' in scope
Workspaces/option1/Snippets/AcmeAuth/SessionManager.swift:56:71: error: cannot find type 'AuthenticatedSession' in scope
   |                                                                       `- error: cannot find type 'AuthenticatedSession' in scope
Workspaces/option1/Snippets/AcmeAuth/SessionManager.swift:56:42: error: cannot find type 'Credentials' in scope
   |                                          `- error: cannot find type 'Credentials' in scope
Workspaces/option1/Snippets/AcmeAuth/SessionManager.swift:61:70: error: cannot find type 'AuthenticatedSession' in scope
   |                                                                      `- error: cannot find type 'AuthenticatedSession' in scope
Workspaces/option1/Snippets/AcmeAuth/SessionManager.swift:61:40: error: cannot find type 'SSOAssertion' in scope
   |                                        `- error: cannot find type 'SSOAssertion' in scope
Workspaces/option1/Snippets/AcmeAuth/SessionManager.swift:66:76: error: cannot find type 'AuthenticatedSession' in scope
   |                                                                            `- error: cannot find type 'AuthenticatedSession' in scope
Workspaces/option1/Snippets/AcmeAuth/SessionManager.swift:79:68: error: cannot find type 'AuthenticatedSession' in scope
   |                                                                    `- error: cannot find type 'AuthenticatedSession' in scope
Workspaces/o
```

## option1: broken reference

```text
warning: Snippet named 'AcmeAuth/SessionStor' couldn't be found
  --> SessionLifecycle.md:15:17-15:37
   |                 ├─suggestion: Replace 'AcmeAuth/SessionStor' with 'AcmeAuth/SessionStore'
   |                 ╰─suggestion: Replace 'AcmeAuth/SessionStor' with 'AcmeAuth/SessionManager'
```

## option1: Xcode docbuild

```text
Workspaces/option1/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:7:17: warning: Snippet named 'AcmeAuth/SessionManager' couldn't be found (in target 'AcmeAuth' from project 'AcmeKit')
Workspaces/option1/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:7:17: warning: Snippet named 'AcmeAuth/SessionManager' couldn't be found
```

## option1: equal file names

```text
warning: 'same-file-name': ignoring duplicate product 'Limits' (snippet)
warning: Snippet named 'AcmeNetworking/Limits' couldn't be found
```

## option1: dangling link

```text
Swift/ErrorType.swift:254: Fatal error: Error raised at top level: Error Domain=NSCocoaErrorDomain Code=260 "The file “SessionManager.SWIFT” couldn’t be opened because there is no such file." UserInfo={NSFilePath=Workspaces/option1-variants/uppercase-extension/Snippets/AcmeAuth/SessionManager.SWIFT, NSURL=file://Workspaces/option1-variants/uppercase-extension/Snippets/AcmeAuth/SessionManager.SWIFT, NSUnderlyingError=0x101812930 {Error Domain=NSPOSIXErrorDomain Code=2 "No such file or directory"}}
```

## option1b: broken reference

```text
warning: Snippet named 'AcmeAuth/SessionStor' couldn't be found
  --> SessionLifecycle.md:15:17-15:37
   |                 ├─suggestion: Replace 'AcmeAuth/SessionStor' with 'AcmeAuth/SessionStore'
   |                 ╰─suggestion: Replace 'AcmeAuth/SessionStor' with 'AcmeAuth/SessionManager'
```

## option2: broken reference

```text
Workspaces/option2/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:11: error: no region 'sign-inn' in 'Sources/AcmeAuth/SessionManager.swift'; found: restore-session, sign-in
```

## option2: diagnostics

```text
Workspaces/option2/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:5: error: cannot read source file 'Sources/AcmeAuth/Nope.swift' (looked in Workspaces/option2/Sources/AcmeAuth/Nope.swift)
Workspaces/option2/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:5: error: no region 'nope' in 'Sources/AcmeAuth/SessionManager.swift'; found: restore-session, sign-in
Workspaces/option2/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:5: error: line range 80-900 is outside 'Sources/AcmeAuth/SessionManager.swift', which has 84 lines
Workspaces/option2/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:5: error: malformed @Source; expected @Source(name: "value", ...) with nothing after the closing parenthesis
```

## option2: diagnostics

```text
Workspaces/option2/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:5: error: duplicate region 'a' at Sources/AcmeAuth/Duplicate.swift:4
```

## option3: broken reference

```text
Workspaces/option3/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:38: error: no declaration matches 'SessionManager.validTokn(at:)'; did you mean:
  AcmeAuth.SessionManager.validToken(at: Date) -> AuthenticatedSession.Token  (Sources/AcmeAuth/SessionManager+Refresh.swift:5)
```

## option3: Xcode docbuild

```text
Workspaces/option3/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:7:1: warning: Unknown directive 'Source'; this element will be ignored (in target 'AcmeAuth' from project 'AcmeKit')
Workspaces/option3/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:7:1: warning: Unknown directive 'Source'; this element will be ignored
```

## option3: diagnostics

```text
Workspaces/option3/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:5: error: no declaration matches 'SessionManager.restoreSesion()'; did you mean:
  AcmeAuth.SessionManager.restoreSession()  (Sources/AcmeAuth/SessionManager.swift:41)
Workspaces/option3/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:5: error: 'SessionManager.signIn(with:)' is ambiguous; use one of:
  AcmeAuth.SessionManager.signIn(with: Credentials) -> AuthenticatedSession  (Sources/AcmeAuth/SessionManager.swift:55)
  AcmeAuth.SessionManager.signIn(with: SSOAssertion) -> AuthenticatedSession  (Sources/AcmeAuth/SessionManager.swift:60)
Workspaces/option3/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:5: error: 'Configuration' is ambiguous; use one of:
  AcmeAuth.Configuration  (Sources/AcmeAuth/Configuration.swift:4)
  AcmeNetworking.Configuration  (Sources/AcmeNetworking/Configuration.swift:4)
Workspaces/option3/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:5: error: 'AcmeAuth.AuthenticationService.revoke(_: AuthenticatedSession)' has no body
```

## hybrid: broken reference

```text
Workspaces/hybrid/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:15: error: no declaration matches 'SessionManager.signIn(with: SAMLAssertion)'; did you mean:
  AcmeAuth.SessionManager.signIn(with: Credentials) -> AuthenticatedSession  (Sources/AcmeAuth/SessionManager.swift:55)
  AcmeAuth.SessionManager.signIn(with: SSOAssertion) -> AuthenticatedSession  (Sources/AcmeAuth/SessionManager.swift:60)
  AcmeAuth.SessionManager.signIn(username: String, password: String) -> AuthenticatedSession  (Sources/AcmeAuth/SessionManager.swift:65)
  AcmeAuth.SessionStore.State.signedIn  (Sources/AcmeAuth/SessionStore.swift:12)
```

## hybrid: broken reference in Xcode

```text
Workspaces/hybrid/Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md:11: error: no declaration matches 'SessionManager.restoreSesion()'; did you mean:
  AcmeAuth.SessionManager.restoreSession()  (Sources/AcmeAuth/SessionManager.swift:41)
** BUILD DOCUMENTATION FAILED **
```
