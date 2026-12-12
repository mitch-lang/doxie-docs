# DoxieDocs

Shows live production Swift code in DocC articles, without copying it. It can also
[build a website](#build-a-website) from DocC documentation.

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

Needs macOS 13, and Swift 6.2.1 or later to build the documentation.

## What an article can show

| `path` | Shows |
|---|---|
| `SessionManager.restoreSession()` | A whole declaration, without its documentation comment |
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

## Use it in a Swift package

Add the package. Its code never becomes part of your products, and a normal `swift build` does not compile it.

```swift
.package(url: "https://github.com/mitch-lang/doxie-docs", from: "0.1.0"),
```

Ignore the generated file. It contains the current commit, so a committed copy would always be out of date.

```bash
echo DoxieDocs.symbols.json >> .gitignore
```

Then run `dxd` before each documentation build. It finds the modules and their catalogs through the package manifest. The
second command comes from [swift-docc-plugin](https://github.com/swiftlang/swift-docc-plugin).

```bash
swift package --allow-writing-to-package-directory dxd
```

```bash
swift package generate-documentation --target Auth
```

The same two commands work in CI. The first one exits with status 1 if a reference is broken. It compiles swift-syntax
once, so cache `.build`.

## Use it in an Xcode project

Install the command line tool, `dxd`. A release build takes a few minutes, because it compiles swift-syntax.

```bash
git clone https://github.com/mitch-lang/doxie-docs
```

```bash
cd doxie-docs && swift build -c release --product dxd
```

```bash
mkdir -p ~/.local/bin && cp .build/release/dxd ~/.local/bin/
```

Tell it where each module is, because there is no package manifest:

```bash
dxd --module Shop=Shop --module ShopKit=Frameworks/ShopKit
```

`dxd snippets --help` lists all options.

## Run it whenever Xcode builds documentation

Choose Product > Scheme > Edit Scheme, then Build > Pre-actions, and add a Run Script action. Under "Provide build settings
from", choose your target. A broken reference then fails the build.

For a package opened in Xcode:

```bash
set -e
cd "${WORKSPACE_PATH%%/.swiftpm/*}"
xcrun --sdk macosx swift package --allow-writing-to-package-directory dxd
```

For an Xcode project:

```bash
set -e
PATH="$HOME/.local/bin:$PATH"
dxd --root "$PROJECT_DIR" --module Shop=Shop
```

Only builds through that scheme run `dxd`. Other schemes show what it generated last.

## Links to the source

Each snippet gets a link to its lines in the checked-out commit if `origin` is on github.com. The link works once that commit
is pushed. A file that differs from the commit gets no link, because the line numbers could be wrong.

For another host, pass the URL of a line range. The plugin accepts the same options as the tool.

```bash
dxd --link-format 'https://gitlab.com/acme/kit/-/blob/{commit}/{path}#L{first}-{last}'
```

Pass `--no-links` to leave links out.

## Build a website

`dxd build` turns DocC documentation into plain HTML pages that work on any web server, at any address. It is new and not part
of a release yet. Install the `dxd` command as described [above](#use-it-in-an-xcode-project), and describe the site in
`doxie.yml`:

```yaml
site_name: Acme
site_url: https://acme.github.io/kit
docs:
  - catalog: Docs/Guide.docc          # articles only
  - target: AcmeAuth                  # articles and symbols of a target in Package.swift
  - archive: build/App.doccarchive    # already built, for example by Xcode
```

```bash
dxd build
```

This generates the snippets, runs DocC, and writes the pages to `site`. Add that directory to `.gitignore`. Broken links are
reported with the page that they are on, and `--strict` makes them fail the build. A failed build leaves the previous site in
place.

| Other settings | |
|---|---|
| `directory_urls: false` | Addresses end in `page.html` instead of `page/` |
| `modules` | Where each module is, such as `Shop: Sources/Shop`. Only needed if there is no `Package.swift` |
| `link_format` | The same as `--link-format` |

- A `target` has to compile with `swift build`, and `doxie.yml` has to be next to `Package.swift`. For code that needs iOS,
  build the documentation in Xcode or with `xcodebuild docbuild`, and use `archive`.
- Tutorials are left out, with a warning for each one. So are images and downloads that are symbolic links.
- The pages open over HTTP, not from the Finder, because their addresses are directories. To look at a site, run
  `python3 -m http.server --directory site`.
- `swift package dxd` only generates snippets. A plugin cannot compile the package it belongs to.
- DocC drops HTML in articles, so `Array<Int>` loses `<Int>` unless it is in backticks.

## Limits

- **The data format is not a published specification.** DocC documents that it reads symbol graph files from a catalog, but
  not how they describe snippets. After an Xcode update, run `swift test` here: one test builds documentation with the
  installed DocC and checks the result.
- DoxieDocs parses code but does not compile it. It does not resolve type aliases, so `extension Alias` is not found under the
  original type. It sees every branch of `#if`, and cannot tell apart overloads that differ only in generic constraints. In
  these cases it reports an error; use a region instead.
- The package plugin and `dxd build` know which files a target leaves out. With `--module`, `dxd` reads every Swift file in the
  directory.
- It only reads articles and tutorials in a catalog, not `@Snippet` in documentation comments.
- Ordinary files in `Snippets` still work next to it, but only with swift-docc-plugin, not in Xcode.
- On Linux, everything but snippets in built documentation has been tested, with Swift 6.1.

## Background

[PoC/](PoC/) contains the evaluation that led to this design: symbolic links in `Snippets`, two kinds of preprocessors, and
the prototype of DoxieDocs, with measurements and a [report](PoC/REPORT.md). The package does not use anything in that folder.

## License

[MIT](LICENSE)
