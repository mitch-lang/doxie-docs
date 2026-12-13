# Evaluation: embedding production Swift code in DocC

This folder is the archived evaluation that led to [DoxieDocs](../README.md). The package does not use anything in here, and
nothing in here uses the package.

Three ways to show live production code in DocC articles, plus two variants that came out of the experiments, all
built against the same Swift package. **[REPORT.md](REPORT.md) has the results and the recommendation.**

Tested with Xcode 26.6 (17F113), Swift 6.3.3, swift-docc-plugin 1.5.0, swift-syntax 603.0.2, macOS 26.4.

## Run an experiment

```bash
./run.sh option1
```

Replace `option1` with any of these. Each command stages a package, builds its documentation, prints every code block
found in the render JSON, and prints the path of the archive.

| Command | Approach | Directive in the article |
|---|---|---|
| `option1` | Symbolic links in `Snippets/`, native snippets | `@Snippet(path: "AcmeAuth/SessionManager", slice: "restore-session")` |
| `option1b` | The same links outside `Snippets/`, plus the plugin's own extractor | same |
| `option2` | Preprocessor without dependencies | `@Source(path: "Sources/…/SessionManager.swift", slice: "restore-session")` |
| `option3` | Preprocessor with SwiftSyntax | `@Source(symbol: "SessionManager.restoreSession()", content: "body")` |
| `hybrid` | Generated snippet graph, native directive | `@Snippet(path: "SessionManager.restoreSession()#body")` |

`option1` ends with compiler errors from `swift build`. That is the result of the experiment, not a setup problem.
The first run of `option3` and `hybrid` compiles swift-syntax, which takes about three minutes.

Open an archive in Xcode's documentation window:

```bash
open Workspaces/hybrid/.docs-build/AcmeAuth.doccarchive
```

## Tests

Unit tests of the tools:

```bash
./run.sh test
```

End-to-end validation: builds, tests, render JSON, markers, edits, broken references, Xcode, and source links, for
every approach. It exits with status 1 only if a result differs from what the report describes.

```bash
./run.sh validate
```

Build times, run times, and code size. The argument is optional: any large directory of Swift files.

```bash
./run.sh benchmark path/to/large/Sources
```

## Layout

| Path | Contents |
|---|---|
| `AcmeKit/` | The shared production package. Nothing in it knows about the experiments except the `// snippet.` markers. |
| `Options/*/overlay/` | What each approach adds to the package: an article. |
| `Options/Option1*/links` | The symbolic links option 1 adds. `stage.sh` makes them, because GitHub Actions cannot set up an action whose repository contains links that point at nothing. |
| `Options/*/Sources`, `Tests` | The tools. Option 3 builds on option 2's `EmbedCore`; the hybrid builds on both. |
| `scripts/stage.sh` | Copies `AcmeKit` plus one overlay to `Workspaces/`, makes the option's links, and commits it to a throwaway Git repository. |
| `scripts/docs.sh` | Documentation build for options 2 and 3: generate the catalog, extract symbols, run `docc convert`. |
| `Workspaces/` | Generated packages and, in `.docs-build/`, the generated documentation. Safe to delete. |
| `validation/` | `validate.py`, `benchmark.py`, the render JSON reader, and the comparison with swift-markdown. |
| `results/` | Output of the last validation and benchmark runs. |

The source links point at `github.com/example/AcmeKit`, which does not exist. Validation checks them with `git show`
against the staged repository.
