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
| `SessionManager.restoreSession()` | A whole declaration. With its documentation comment only if [`doxie.yml` says so](<doc:ShowingCode#Show-documentation-comments-without-access-levels>) |
| `SessionManager.restoreSession()#body` | Only the body |
| `SessionManager.restoreSession()#signature` | Only the signature |
| `Sources/Auth/SessionManager.swift#sign-in` | A region between `// snippet.sign-in` and `// snippet.end` |
| `Sources/Auth/SessionManager.swift#L20-L35` | Lines. Avoid these: an edit further up silently shows the wrong lines |
| `Sources/Auth/SessionManager.swift` | A whole file. For a file in the package root, write `./Package.swift` |

Symbols can be of any access level. Moving a declaration to another file does not break an article.

## Show documentation comments, without access levels

A declaration starts at its first attribute or keyword, so its documentation comment is not part of it. A guide may read
better with the comment, and without `public` or `package`, which say more about the module than about the idea. Set this in
`doxie.yml`:

```yaml
snippets:
  documentation_comments: true
  hide_access_levels: [package, public]
```

`documentation_comments` adds the `///` lines or `/** */` block right above a declaration or a signature. A blank line or an
ordinary comment ends it. `hide_access_levels` leaves those modifiers out of every snippet of a Swift file, including regions and
lines. `private(set)` counts as `private`, so `package private(set) var count` becomes `private(set) var count`. Lines keep
their numbers, so links to the source still point at the right ones.

Without a website, pass the same to `dxd`:

```bash
swift package --allow-writing-to-package-directory dxd --documentation-comments --hide-access-level package --hide-access-level public
```

## Add it to a Swift package

Add the package. Its code never becomes part of your products, and a normal `swift build` does not compile it.

```swift
.package(url: "https://github.com/mitch-lang/doxie-docs", from: "0.4.0"),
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
