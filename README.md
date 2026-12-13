# DoxieDocs

Shows live production Swift code in DocC articles, without copying it, and turns them into a website with full-text search,
diagrams, and your own look, or into an EPUB or a PDF.

```markdown
@Snippet(path: "SessionManager.restoreSession()")
```

This is DocC's own `@Snippet` directive. Out of the box it only shows files in a package's `Snippets` directory, and Xcode
does not show those at all. DoxieDocs looks the code up in your sources and writes it to a data file inside the documentation
catalog, where DocC finds it. Your articles and sources are never changed. The command is called `dxd`.

- Works with **Xcode** and with **swift-docc-plugin**.
- Refers to code **by symbol**, so moving a declaration to another file does not break an article.
- **Fails the build** if a reference is broken or ambiguous, with the file and line of the article.
- **Links each snippet** to the exact lines of the commit on GitHub.

Runs on macOS 13 or later, and on Linux. Showing code needs DocC from Swift 6.2.1 or later.

## What an article can show

| `path` | Shows |
|---|---|
| `SessionManager.restoreSession()` | A whole declaration. With its documentation comment only if [`doxie.yml` says so](Docs/DoxieDocs.docc/ShowingCode.md#show-documentation-comments-without-access-levels) |
| `SessionManager.restoreSession()#body` | Only the body |
| `SessionManager.restoreSession()#signature` | Only the signature |
| `Sources/Auth/SessionManager.swift#sign-in` | A region between `// snippet.sign-in` and `// snippet.end` |
| `Sources/Auth/SessionManager.swift#L20-L35` | Lines. Avoid these: an edit further up silently shows the wrong lines |
| `Sources/Auth/SessionManager.swift` | A whole file. For a file in the package root, write `./Package.swift` |

Symbols can be of any access level. If a name is not unique, DoxieDocs lists what to write instead:

```text
SessionLifecycle.md:5: error: 'SessionManager.signIn(with:)' is ambiguous; use one of:
  Auth.SessionManager.signIn(with: Credentials) -> Session  (Sources/Auth/SessionManager.swift:55)
  Auth.SessionManager.signIn(with: SSOAssertion) -> Session  (Sources/Auth/SessionManager.swift:60)
```

## Get started

In a Swift package, add DoxieDocs. Its code never becomes part of your products.

```swift
.package(url: "https://github.com/mitch-lang/doxie-docs", from: "0.3.2"),
```

Then run it before each documentation build:

```bash
swift package --allow-writing-to-package-directory dxd
```

For a website, or for an Xcode project, get the command line tool:

```bash
mkdir -p ~/.local/bin
curl -fL https://github.com/mitch-lang/doxie-docs/releases/latest/download/dxd-macos.tar.gz | tar -xz -C ~/.local/bin
```

In the directory of your project, these create `doxie.yml` and show the site. In a repository on GitHub, `dxd init` also writes
a workflow that publishes it on GitHub Pages.

```bash
dxd init
dxd serve
```

## Documentation

The [documentation](https://doxiedocs.com/) explains everything else, and is made with DoxieDocs. Its articles
are in [Docs/DoxieDocs.docc](Docs/DoxieDocs.docc):

- [Show code in articles](Docs/DoxieDocs.docc/ShowingCode.md), and [use DoxieDocs with Xcode](Docs/DoxieDocs.docc/UsingXcode.md)
- [Build a website](Docs/DoxieDocs.docc/BuildingAWebsite.md), and [publish it on GitHub Pages](Docs/DoxieDocs.docc/PublishingOnGitHubPages.md)
- [Change the look](Docs/DoxieDocs.docc/ChangingTheLook.md), and [write templates](Docs/DoxieDocs.docc/WritingTemplates.md)
- [Make a book](Docs/DoxieDocs.docc/MakingABook.md) as an EPUB or a PDF
- [Install dxd](Docs/DoxieDocs.docc/Installing.md), and its [limits](Docs/DoxieDocs.docc/Limits.md)

## Background

[PoC/](PoC/) contains the evaluation that led to this design: symbolic links in `Snippets`, two kinds of preprocessors, and
the prototype of DoxieDocs, with measurements and a [report](PoC/REPORT.md). The package does not use anything in that folder.

## License

[MIT](LICENSE)
