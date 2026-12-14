# Build a Website

Turn DocC documentation into a website with full-text search and diagrams.

## Start a site

<doc:Installing> describes how to get `dxd`. In the directory of your project, create `doxie.yml`, and look at the site:

```bash
dxd init
dxd serve
```

`dxd init` lists the targets and documentation catalogs that it finds, or creates a small catalog to start with. `dxd serve`
shows the site at http://127.0.0.1:8000, and loads the page again whenever an article, the code, or the theme changes. If
something is wrong, the page says what. Only your own computer can open this address.

## Describe the site

This is the `doxie.yml` of the site that you are reading:

@Snippet(path: "./doxie.yml")

There are three kinds of documentation, and a site can have several of each:

```yaml
docs:
  - catalog: Docs/Guide.docc          # articles only
  - target: AcmeAuth                  # articles and symbols of a target in Package.swift
  - archive: build/App.doccarchive    # already built, for example by Xcode
```

| Other settings | |
|---|---|
| `site_url` | Where the site will be. `sitemap.xml`, `404.html`, and the preview image on other sites need it |
| `directory_urls: false` | Addresses end in `page.html` instead of `page/` |
| `search: false` | No search |
| `theme`, `extra_css` | See <doc:ChangingTheLook> |
| `modules` | Where each module is, such as `Shop: Sources/Shop`. Only needed if there is no `Package.swift` |
| `link_format` | See <doc:LinkingToTheSource> |
| `snippets` | Documentation comments and access levels in code, see <doc:ShowingCode> |
| `book` | See <doc:MakingABook> |

A `target` has to compile with `swift build`, and `doxie.yml` has to be next to `Package.swift`. For code that needs iOS, build
the documentation in Xcode or with `xcodebuild docbuild`, and use `archive`.

## Build the files

```bash
dxd build
```

This generates the snippets, runs DocC, and writes the pages to `site`. They work on any web server, at any address. To publish
them on GitHub, see <doc:PublishingOnGitHubPages>.

Broken links are reported with the page that they are on, and `--strict` makes them fail the build. This includes the links in
your own templates and HTML files. A link to something else on the same domain has to be a complete URL. A failed build leaves
the previous site in place.

## Search

[Pagefind](https://pagefind.app) creates the index when `dxd` builds the site, and the search runs in the browser. If `pagefind`
is not installed, `dxd` gets version 1.6.0 through `npx`, which comes with [Node.js](https://nodejs.org). An installed `pagefind`
saves the second or so that `npx` takes to start.

`dxd serve` shows the new pages before it indexes them, so after a change the search works again a moment later than the page.
It shows them after the index if a page loads a file in `/pagefind/` or `/_pagefind/` as it opens, or if a setting can tell
Pagefind where to write the index, such as a variable like `PAGEFIND_OUTPUT_SUBDIR` or a `pagefind.yml` in the theme.

## Draw diagrams

A code block with the language `mermaid` becomes a [Mermaid](https://mermaid.js.org) diagram:

```mermaid
flowchart LR
  code[Swift code] --> dxd
  articles[Articles] --> dxd
  dxd --> docc[DocC] --> pages[Pages] --> search[Search index]
```

Only pages with a diagram load Mermaid, from cdn.jsdelivr.net. To host it yourself, copy `mermaid.esm.min.mjs` and
`chunks/mermaid.esm.min` from the `dist` directory of its [npm package](https://www.npmjs.com/package/mermaid) to
`assets/mermaid` in your theme directory.
