# Show Code in Articles

Refer to production code by its name instead of copying it.

## Overview

DocC's own `@Snippet` directive shows files in a package's `Snippets` directory, and Xcode does not show those at all. DoxieDocs
looks the code up in your sources and writes it to a data file in the documentation catalog, where DocC finds it. Your articles
and sources are never changed.

```markdown
@Snippet(path: "SessionManager.restoreSession()")
```

| `path` | Shows |
|---|---|
| `SessionManager.restoreSession()` | A whole declaration, without its documentation comment |
| `SessionManager.restoreSession()#body` | Only the body |
| `SessionManager.restoreSession()#signature` | Only the signature |
| `Sources/Auth/SessionManager.swift#sign-in` | A region between `// snippet.sign-in` and `// snippet.end` |
| `Sources/Auth/SessionManager.swift#L20-L35` | Lines. Avoid these: an edit further up silently shows the wrong lines |
| `Sources/Auth/SessionManager.swift` | A whole file. For a file in the package root, write `./Package.swift` |

Symbols can be of any access level. Moving a declaration to another file does not break an article.

## Add it to a Swift package

Add the package. Its code never becomes part of your products, and a normal `swift build` does not compile it.

```swift
.package(url: "https://github.com/mitch-lang/doxie-docs", from: "0.2.0"),
```

Ignore the generated file. It contains the current commit, so a committed copy would always be out of date.

```bash
echo DoxieDocs.symbols.json >> .gitignore
```

Then run `dxd` before each documentation build. It finds the modules and their catalogs through the package manifest. The
second command comes from [swift-docc-plugin](https://github.com/swiftlang/swift-docc-plugin).

```bash
swift package --allow-writing-to-package-directory dxd
swift package generate-documentation --target Auth
```

The same two commands work in CI. The first one exits with status 1 if a reference is broken. It compiles swift-syntax once, so
cache `.build`.

## Choose between overloads

If a name is not unique, `dxd` lists what to write instead:

```text
SessionLifecycle.md:5: error: 'SessionManager.signIn(with:)' is ambiguous; use one of:
  Auth.SessionManager.signIn(with: Credentials) -> Session  (Sources/Auth/SessionManager.swift:55)
  Auth.SessionManager.signIn(with: SSOAssertion) -> Session  (Sources/Auth/SessionManager.swift:60)
```
