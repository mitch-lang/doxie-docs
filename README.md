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

`dxd build` turns DocC documentation into a website with full-text search, diagrams, and your own look. The result is plain
files that work on any web server, at any address. It is new and not part of a release yet.

Install the `dxd` command as described [above](#use-it-in-an-xcode-project). In the directory of your project, create
`doxie.yml`, and look at the site:

```bash
dxd init
```

```bash
dxd serve
```

`dxd init` lists the targets and documentation catalogs that it finds, or creates a small catalog to start with. `dxd serve`
shows the site at http://127.0.0.1:8000, and loads the page again whenever an article, the code, or the theme changes. If
something is wrong, the page says what. Only your own computer can open this address.

This is what `doxie.yml` can contain:

```yaml
site_name: Acme
site_url: https://acme.github.io/kit
docs:
  - catalog: Docs/Guide.docc          # articles only
  - target: AcmeAuth                  # articles and symbols of a target in Package.swift
  - archive: build/App.doccarchive    # already built, for example by Xcode
```

To get the files for a web server, run:

```bash
dxd build
```

This generates the snippets, runs DocC, and writes the pages to `site`. Add that directory to `.gitignore`. Broken links are
reported with the page that they are on, and `--strict` makes them fail the build. This includes the links in your own
templates and HTML files. A link to something else on the same domain has to be a complete URL. A failed build leaves the
previous site in place.

| Other settings | |
|---|---|
| `directory_urls: false` | Addresses end in `page.html` instead of `page/` |
| `search: false` | No search |
| `theme`, `extra_css` | See [Change the look](#change-the-look) |
| `modules` | Where each module is, such as `Shop: Sources/Shop`. Only needed if there is no `Package.swift` |
| `link_format` | The same as `--link-format` |

`site_url` is optional, but `sitemap.xml` and the preview image on other sites need it. So does the page for missing addresses,
`404.html`, if the site is not at the top of its domain.

### Search

[Pagefind](https://pagefind.app) creates the index when `dxd` builds the site, and the search runs in the browser. If `pagefind`
is not installed, `dxd` gets version 1.6.0 through `npx`, which comes with [Node.js](https://nodejs.org).

### Diagrams

A code block with the language `mermaid` becomes a [Mermaid](https://mermaid.js.org) diagram. Only pages with a diagram load
Mermaid, from cdn.jsdelivr.net. To host it yourself, copy `mermaid.esm.min.mjs` and `chunks/mermaid.esm.min` from the `dist`
directory of its [npm package](https://www.npmjs.com/package/mermaid) to `assets/mermaid` in your theme directory.

### Change the look

```yaml
theme:
  accent: "#7c3aed"          # the color of links
  custom_dir: theme          # your own templates and files
extra_css: [theme/extra.css] # loaded after the built-in style sheet
```

The built-in [style sheet](Sources/DoxieDocsSite/Resources/doxiedocs.css) begins with variables for colors and fonts, which
`extra_css` can change.

Files in `custom_dir` are copied to the site, such as a logo, fonts, or `CNAME`. They replace generated files of the same name.
Hidden files and symbolic links are not copied, and a template cannot be a symbolic link.
Files that end in `.mustache` are templates, and replace the [built-in ones](Sources/DoxieDocsSite/Resources) of the same name:

| Template | |
|---|---|
| `footer`, `head` | Empty. Yours add a footer, or tags such as `<link rel="icon" …>` |
| `header` | The bar at the top |
| `article`, `symbol`, `landing`, `not-found` | The kinds of pages |
| `base` | The frame around all of them |

Any other name is a new layout. An article chooses its layout, and can pass values to it:

```markdown
@Metadata {
   @CustomMetadata(key: "layout", value: "team")
   @CustomMetadata(key: "contact", value: "Anna")
}
```

```html
{{! theme/team.mustache }}
{{<base}}
{{$main}}
<article data-pagefind-body>
  {{{intro}}}
  <p>Contact: {{custom.contact}}</p>
  {{{content}}}
</article>
{{/main}}
{{/base}}
```

`landing` is a built-in layout without a sidebar, for a first page. The templates use
[Mustache](https://github.com/hummingbird-project/swift-mustache), where `{{…}}` is text and `{{{…}}}` is HTML. `dxd` reports
unknown names with the file and line.

| Values | |
|---|---|
| `title`, `description`, `image` | Of the page. `image` is the one from `@PageImage(purpose: card, …)` |
| `intro`, `content` | HTML: the title with the first paragraph, and the rest |
| `sidebar`, `breadcrumbs`, `toc` | HTML: the pages, the way to this one, and its headings |
| `custom` | The values of `@CustomMetadata`, such as `custom.contact` |
| `root` | The way to the top of the site. Write it in front of every path: `{{root}}logo.svg` |
| `site_name`, `site_url`, `path`, `layout` | The settings, the address below `site_url`, and the name of the layout |

### Good to know

- A `target` has to compile with `swift build`, and `doxie.yml` has to be next to `Package.swift`. For code that needs iOS,
  build the documentation in Xcode or with `xcodebuild docbuild`, and use `archive`.
- Tutorials are left out, with a warning for each one. So are images and downloads that are symbolic links.
- The pages open over HTTP, not from the Finder, because their addresses are directories. `dxd serve` shows them.
- `dxd serve` does not notice changes in other packages that a `target` depends on. Start it again after those.
- `swift package dxd` only generates snippets. A plugin cannot compile the package it belongs to.
- DocC drops HTML in articles, so `Array<Int>` loses `<Int>` unless it is in backticks.
- Only Swift code gets colors.
- The pages are marked as English. For another language, change `lang` in your own `base.mustache`.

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
