# Embedding production Swift code in DocC: results

Tested on 12 December 2026 with Xcode 26.6 (17F113), Swift 6.3.3, swift-docc-plugin 1.5.0, swift-syntax 603.0.2, and
macOS 26.4 on an M3 Pro. How to run everything: [README.md](README.md). All recorded checks:
[results/validation.md](results/validation.md). Captured output: [results/transcript.md](results/transcript.md).

> **This is the record of the evaluation that led to [DoxieDocs](../README.md).** "The hybrid" below is the prototype in
> `Options/Hybrid-SnippetGraph`, not the package. [What DoxieDocs changed](#what-doxiedocs-changed) lists the differences.

## Recommendation

**Keep DocC's native `@Snippet` directive, but generate the snippet data with a small SwiftSyntax tool.** This is the
hybrid in `Options/Hybrid-SnippetGraph`. Do not use symbolic links in `Snippets/`.

1. **Symbolic links in `Snippets/` (option 1) are not viable.** The documentation renders correctly, but SwiftPM compiles
   each linked file as its own module. Any file that uses another file of its module breaks `swift build` and `swift test`.
2. **Xcode 26.6 does not support snippets at all.** Its documentation build drops every `@Snippet`, even for an ordinary
   snippet without links, and still exits with 0. Only swift-docc-plugin extracts snippets.
3. **Xcode does read snippet data that is already in the catalog.** If a `.symbols.json` file with the snippets lies in the
   `.docc` directory, the same `@Snippet` works in Xcode and in the plugin. Nothing in the article has to be rewritten.

The third finding is why the hybrid beats options 2 and 3. Their `@Source` directive is unknown to DocC, so each build
needs a rewritten copy of the catalog, and Xcode shows nothing for the authored one.

**When native is enough.** If you only need marked regions, and no source links, use variant 1b: the same symbolic links in
`Docs/Snippets/`, and the plugin's own extractor, called by a script of 9 lines. It needs no custom parser. It falls short of
this brief in three ways: two files with the same name cannot both be used, there are no source links, and production code
needs markers. Both use `@Snippet`, so moving from 1b to the hybrid later only changes the path strings.

## The ten requirements

Every cell was executed by `validation/validate.py`. The last run had 62 passes, 18 known failures, and no unexpected
result.

| Requirement | 1: links in `Snippets/` | 1b: links + official extractor | 2: simple preprocessor | 3: SwiftSyntax preprocessor | Hybrid |
|---|---|---|---|---|---|
| 1. `swift build` | **Fails**, 19 errors | Pass | Pass | Pass | Pass |
| 2. `swift test` | **Fails**, tests never run | Pass | Pass | Pass | Pass |
| 3. Documentation builds without warnings | Pass | Pass | Pass | Pass | Pass |
| 4. Production code is in the render JSON | Pass, 4 blocks | Pass, 4 | Pass, 8 | Pass, 16 | Pass, 8 |
| 5. Markers are not shown | Pass | Pass | Pass | Pass | Pass |
| 6. Production edits show up | Pass | Pass | Pass | Pass | Pass |
| 7. Broken reference fails the build | **No**: exit 0 with a warning. Exit 1 with `--warnings-as-errors` | **No**, same | Pass, exit 1 | Pass, exit 1 | Pass, exit 1 |
| 8. Targets and tracked files unchanged | **Fails**, 3 extra targets | Pass | Pass | Pass | Pass |
| 9. Xcode documentation build | **Fails**, 0 blocks | Pass after running the script | **Fails**; workaround below | **Fails**; workaround below | Pass, no extra step |
| 10. Link to commit and exact lines | **Not possible** | **Not possible** | Pass, 8 of 8 | Pass, 16 of 16 | Pass, 8 of 8 |

For requirement 4, the expected code was cut out of the source by separate code, not by the tool under test. For
requirement 10, each link was resolved with `git show <commit>:<path>` and the lines were compared with the rendered code.

## Option 1: symbolic links

The correct syntax for this toolchain is what the brief assumed: `// snippet.name`, `// snippet.end`, and
`@Snippet(path: "AcmeAuth/SessionManager", slice: "restore-session")`. The path is relative to `Snippets/`.

```text
Snippets/AcmeAuth/SessionManager.swift:12:45: error: cannot find type 'AuthenticatedSession' in scope
Snippets/AcmeAuth/SessionManager.swift:14:22: error: cannot find type 'AuthenticationService' in scope
Snippets/AcmeAuth/SessionManager.swift:28:20: error: cannot find 'FileTokenVault' in scope
```

| Question | Result |
|---|---|
| Are links to files followed? | Yes, by SwiftPM and by the extractor |
| Are links to directories followed? | **No.** They are ignored, and nothing mentions the link |
| Does a file without module dependencies work? | Yes: it builds and renders |
| Equal file names in two modules | **One is dropped.** SwiftPM warns about a duplicate product. The extractor uses only the file name as identifier |
| Slice names | `end…`, `show…`, and `hide…` are misread. `snippet.end-session` ends a slice, and `snippet.hide-token` hides the rest of the file |
| Files with a license header | The header becomes a paragraph above the code when the whole file is shown |
| Link to a deleted file | **The build exits with 0 even with `--warnings-as-errors`,** and shows the code from the previous run |
| Clone or move the repository | Relative links keep working |
| Clone with `core.symlinks=false`, the usual Windows setting | **Broken**: the file contains the link's target path as text |
| Without workarounds? | No. An uppercase `.SWIFT` extension on the link hides it from SwiftPM but not from the extractor. This works but is undocumented, and I advise against it |

**Variant 1b** avoids the compile errors, because SwiftPM only looks at `Snippets/` in the package root. The
file name, slice name, and license header problems remain, because they are in the extractor. A dangling link does fail
the build here. I checked that and the dropped file by hand; they are not part of the automated suite.

## Option 2: simple preprocessor

Everything in the brief works: whole files, regions, line ranges, multiline directives, indentation, and nesting in `@Row`
and `@Column`. Other directives, assets, and symbol links are unchanged. Nothing is written if any directive fails.

```text
SessionLifecycle.md:11: error: no region 'sign-inn' in 'Sources/AcmeAuth/SessionManager.swift'; found: restore-session, sign-in
SessionLifecycle.md:5: error: line range 80-900 is outside 'Sources/AcmeAuth/SessionManager.swift', which has 84 lines
SessionLifecycle.md:5: error: duplicate region 'a' at Sources/AcmeAuth/Duplicate.swift:4
```

- **Code can contain ```` ``` ````.** Doc comments often do, so the generated fence is always longer than any fence in the code.
- **Line ranges are fragile.** An edit above the range silently shows the wrong lines. Use them for files that do not change.
- **Swift Markdown is not needed.** I compared the hand-written directive scanner with swift-markdown 0.9.0. They agree on
  every article here and on 12 of 15 edge cases. In two of the other three, swift-markdown finds directives inside a longer
  code fence or an HTML comment, which is not what an author wants. The third is a limit of the scanner: it does not
  recognize code that is marked only by indentation.

## Option 3: SwiftSyntax preprocessor

All requested kinds of declarations work, including overloads, extensions, private members, and generic, attributed, async,
and throwing functions. Moving a declaration to another file needs no change. Production code needs no markers. A
symbol that is missing or ambiguous is always an error, and the suggestions can be pasted into the directive:

```text
SessionLifecycle.md:5: error: 'SessionManager.signIn(with:)' is ambiguous; use one of:
  AcmeAuth.SessionManager.signIn(with: Credentials) -> AuthenticatedSession  (Sources/AcmeAuth/SessionManager.swift:55)
  AcmeAuth.SessionManager.signIn(with: SSOAssertion) -> AuthenticatedSession  (Sources/AcmeAuth/SessionManager.swift:60)
```

| SwiftSyntax provides | Custom indexing (260 lines) | Needs the compiler |
|---|---|---|
| Exact start and end of each declaration, body, and signature | Enclosing types and module of each declaration | Extensions of a type alias: `extension Manager` is not found under `SessionManager` |
| Correct handling of braces in strings and comments | Members of extensions, listed under the extended type | Which `#if` branch is active: both are found, so the name is ambiguous |
| Labels and types as written | Overloads by label, parameter type, and return type | Overloads that differ only in generic constraints |
| | Ambiguity checks and suggestions | Equal types with different spelling, such as `[Int]` and `Array<Int>` |

In each tested case of the last column the tool reports an error; it does not show wrong code. Different spellings were not tested.
The compiler's symbol graph did resolve the type alias case, so it could be added later if this matters.

## Xcode

I used `xcodebuild docbuild`, the command-line form of Product > Build Documentation. I did not click the menu item itself.

- **Hybrid:** a scheme in the package runs the generator before each build. After an edit in production code, `docbuild`
  alone showed the new code. A misspelled symbol failed the build with exit 65 and the article's file and line.
- **Options 2 and 3:** the authored catalog renders nothing, because `@Source` is an unknown directive. It works if the
  authored catalog moves out of the target and the tool writes the generated one in its place (tested with option 3).
- Only builds through that scheme run the generator. Other schemes show the last generated code.

## Comparison

| | 1 | 1b | 2 | 3 | Hybrid |
|---|---|---|---|---|---|
| Technical feasibility | Only for self-contained files | Yes | Yes | Yes | Yes |
| Reliability | Poor | Fair; some problems are silent | Good | Good | Good |
| Native DocC compatibility | Native | Native directive and extractor | Custom directive | Custom directive | Native directive, generated data |
| Xcode integration | None | Script first | Generated catalog in the target | Generated catalog in the target | Scheme, automatic |
| SwiftPM integration | Breaks the build | Plugin works after the script | Own script with `docc convert` | Own script with `docc convert` | Plugin works after the tool |
| CI | Needs `--warnings-as-errors` | Needs `--warnings-as-errors` | Fails by itself | Fails by itself | Fails by itself |
| Production code | Markers | Markers | Markers, or none with line ranges | Clean | Clean; markers only for regions |
| Custom tooling | None | 9-line script | Tool | Tool | Tool |
| Dependencies beyond the plugin | None | None | None | swift-syntax | swift-syntax |
| Lines of code, without tests¹ | 0 | 9 | 237 | 497 (260 + option 2) | 589 (92 + option 3) |
| Clean build of the tool, debug / release | – | About 9 s, including download² | 4 s / 3 s | 13 s / 153 s | 15 s / 155 s |
| Time per run, AcmeKit | Not measured | Not measured | 33 ms | 28 ms | 25 ms |
| Time per run, 461 files, 68,000 lines | Not measured | Not measured | 9 ms³ | 154 ms | Not measured |
| Survives renaming a file | No | No | No | Yes | Yes, with symbols |
| Survives renaming a symbol | Yes | Yes | Yes | No, but fails with a suggestion | Same as 3 |
| Symbol resolution | None | None | None | By syntax, strict | By syntax, strict |
| Equal names in two modules | **Breaks** | **Breaks** for equal file names | By path | By module name | Both |
| Sources outside packages | Not tested | Not tested | Yes | Yes | Same code as 3, not tested |
| Diagnostics | Good text, but only warnings | Same | Errors with line and reason | Same, with suggestions | Same as 3 |
| Maintenance | – | Low; relies on an internal tool of the plugin | Low | swift-syntax update with each Swift release | Same as 3, plus the snippet format |

¹ Without blank lines and comments. ² One run, not a benchmark. ³ Reads only the one file it needs.
For scale: `docc convert` alone takes 79 ms for AcmeKit, so the tools' run time does not matter. The build time of swift-syntax
does. In CI, cache the release binary, or use a debug build, which took 4.9 s instead of 0.15 s for the 461 files.

## How to write references in the hybrid

```text
@Snippet(path: "SessionManager.restoreSession()")                              default: survives moved code
@Snippet(path: "SessionManager.restoreSession()#body")                         or #signature
@Snippet(path: "Sources/AcmeAuth/SessionManager.swift#sign-in")                several declarations, or part of a body
@Snippet(path: "Sources/AcmeAuth/AuthenticationService.swift#L3-L11")          last resort
```

Supporting all four costs little, because they share everything except the lookup.

## Limits and open points

**Hybrid prototype**

- **The snippet format is not a published specification.** DocC documents that symbol graph files may lie in a catalog. The JSON
  for snippets is what the official extractor writes today. Keep one test that checks the render JSON after each Xcode update.
- It handles every `@Snippet` in the catalog, so it cannot yet be combined with ordinary SwiftPM snippets.
- It was tested with one documented target. Combined documentation for several targets was not tested.
- The scheme expects a built tool at a fixed path.

**All tools**

- Links point at `HEAD`. They lead nowhere until that commit is pushed. With uncommitted changes in `Sources/`, the links are
  omitted, because the line numbers could be wrong.
- Not tested: Linux, Windows, iOS destinations, `swift package preview-documentation`, and the Xcode menu item.

## What DoxieDocs changed

The package in the root of this repository is a rewrite of the hybrid. These limits of the prototype no longer apply:

| Prototype | DoxieDocs |
|---|---|
| Handles every `@Snippet` in the catalog | Leaves files in the package's `Snippets` directory to swift-docc-plugin. Both work on one page |
| Expects a built tool at a fixed path | Runs as a SwiftPM plugin (`swift package dxd`), or as a tool in `PATH` |
| One documented target tested | Two targets tested, also with combined documentation |
| iOS destinations not tested | `docbuild` tested for the iOS Simulator |
| Sources outside packages not tested | Tested with an Xcode project without a package |
| Links are wrong if the package is not in the root of the repository | Links are relative to the repository |
| Any change in `Sources/` removes all links | Only files that differ from the commit have no link |
| A module named `Snippets` is not found, because DocC drops that name from paths | Works |
| Swift code inside a catalog, such as tutorial steps, counts as a declaration | Ignored |

## Generated documentation

The archives are not part of the repository. `./run.sh <approach>` builds one and prints its path, which is
`Workspaces/<approach>/.docs-build/AcmeAuth.doccarchive`.
