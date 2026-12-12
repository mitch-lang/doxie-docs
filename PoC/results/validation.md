# Results of validate.py

| Approach | Requirement | Check | Result | Evidence |
|---|---|---|---|---|
| option2 | unit | swift test in Options/Option2-Preprocessor | PASS | Test run with 14 tests in 0 suites passed after 0.013 seconds. |
| option3 | unit | swift test in Options/Option3-SwiftSyntax | PASS | Test run with 11 tests in 0 suites passed after 0.143 seconds. |
| hybrid | unit | swift test in Options/Hybrid-SnippetGraph | PASS | Test run with 2 tests in 0 suites passed after 0.011 seconds. |
| scanner vs swift-markdown | unit | swift test in validation/directive-oracle | PASS | Test run with 2 tests in 0 suites passed after 0.436 seconds with 3 known issues. |
| option1 | 1 | swift build succeeds | **FAIL** | exit 1, 19 errors |
| option1 | 2 | swift test succeeds | **FAIL** | exit 1; tests did not run |
| option1 | 3 | documentation builds with --warnings-as-errors | PASS | exit 0 |
| option1 | 4 | render JSON contains the production code | PASS | 4 code blocks; restoreSession() and a second declaration match the source |
| option1 | 5 | markers are not rendered | PASS | 0 marker lines |
| option1 | 6 | a production edit reaches the documentation | PASS | exit 0 |
| option1 | 7 | a broken reference fails the build by default | **FAIL** | exit 0; exit 1 with --warnings-as-errors |
| option1 | 8 | package targets and tracked files are unchanged | **FAIL** | 3 extra targets |
| option1 | 9 | Xcode docbuild of the authored catalog renders the code | **FAIL** | exit 0, 0 code blocks |
| option1 | 10 | every snippet has a link to its exact lines at a commit | **FAIL** | 0 of 0 links verified with git show |
| option1 variants | 1a | a file without module dependencies builds and renders | PASS | build exit 0 |
| option1 variants | 1b | a symbolic link to a directory is followed | **FAIL** | ignored without a diagnostic about the link |
| option1 variants | 1c | equal file names in two modules both render | **FAIL** | 1 blocks, 1 distinct |
| option1 variants | 1d | slice names may start with end, show, or hide | **FAIL** | 'end-session' reads as 'end'; 'hide-token' hides the rest of the file |
| option1 variants | 1e | a file header comment is not rendered as prose | **FAIL** | the header becomes a paragraph above the code |
| option1 variants | 1f | workaround: a '.SWIFT' link escapes SwiftPM but not the extractor | PASS | undocumented |
| option1 variants | 1g | a dangling link fails the documentation build | **FAIL** | exit 0; 1 stale block(s) from the previous run |
| option1 variants | 1h | relative links survive a clone to another location | PASS | 3 links resolve |
| option1 variants | 1i | links survive a clone with core.symlinks=false (Windows default) | **FAIL** | file contains '../../Sources/AcmeAuth/SessionManager.swift' |
| option1 variants | 1j | Xcode renders an ordinary snippet, without any link | **FAIL** | Xcode does not extract snippets |
| option1b | 1 | swift build succeeds | PASS | exit 0, 0 errors |
| option1b | 2 | swift test succeeds | PASS | exit 0; Test run with 8 tests in 0 suites passed after 0.017 seconds. |
| option1b | 3 | documentation builds with --warnings-as-errors | PASS | exit 0 |
| option1b | 4 | render JSON contains the production code | PASS | 4 code blocks; restoreSession() and a second declaration match the source |
| option1b | 5 | markers are not rendered | PASS | 0 marker lines |
| option1b | 6 | a production edit reaches the documentation | PASS | exit 0 |
| option1b | 7 | a broken reference fails the build by default | **FAIL** | exit 0; exit 1 with --warnings-as-errors |
| option1b | 8 | package targets and tracked files are unchanged | PASS | 0 extra targets |
| option1b | 9 | Xcode docbuild of the authored catalog renders the code (after the generate step) | PASS | exit 0, 4 code blocks |
| option1b | 10 | every snippet has a link to its exact lines at a commit | **FAIL** | 0 of 0 links verified with git show |
| option2 | 1 | swift build succeeds | PASS | exit 0, 0 errors |
| option2 | 2 | swift test succeeds | PASS | exit 0; Test run with 8 tests in 0 suites passed after 0.004 seconds. |
| option2 | 3 | documentation builds with --warnings-as-errors | PASS | exit 0 |
| option2 | 4 | render JSON contains the production code | PASS | 9 code blocks; restoreSession() and a second declaration match the source |
| option2 | 5 | markers are not rendered | PASS | 0 marker lines |
| option2 | 6 | a production edit reaches the documentation | PASS | exit 0 |
| option2 | 7 | a broken reference fails the build by default | PASS | exit 1; exit 1 with --warnings-as-errors |
| option2 | 8 | package targets and tracked files are unchanged | PASS | 0 extra targets |
| option2 | 9 | Xcode docbuild of the authored catalog renders the code | **FAIL** | exit 0, 1 code blocks |
| option2 | 10 | every snippet has a link to its exact lines at a commit | PASS | 8 of 8 links verified with git show |
| option2 | 7+ | missing file | PASS | exit 1 |
| option2 | 7+ | missing region | PASS | exit 1 |
| option2 | 7+ | invalid line range | PASS | exit 1 |
| option2 | 7+ | malformed directive | PASS | exit 1 |
| option2 | 7+ | duplicate region | PASS | exit 1 |
| option3 | 1 | swift build succeeds | PASS | exit 0, 0 errors |
| option3 | 2 | swift test succeeds | PASS | exit 0; Test run with 8 tests in 0 suites passed after 0.006 seconds. |
| option3 | 3 | documentation builds with --warnings-as-errors | PASS | exit 0 |
| option3 | 4 | render JSON contains the production code | PASS | 16 code blocks; restoreSession() and a second declaration match the source |
| option3 | 5 | markers are not rendered | PASS | 0 marker lines |
| option3 | 6 | a production edit reaches the documentation | PASS | exit 0 |
| option3 | 7 | a broken reference fails the build by default | PASS | exit 1; exit 1 with --warnings-as-errors |
| option3 | 8 | package targets and tracked files are unchanged | PASS | 0 extra targets |
| option3 | 9 | Xcode docbuild of the authored catalog renders the code | **FAIL** | exit 0, 0 code blocks |
| option3 | 10 | every snippet has a link to its exact lines at a commit | PASS | 16 of 16 links verified with git show |
| option3 | 7+ | missing symbol | PASS | exit 1 |
| option3 | 7+ | ambiguous overload | PASS | exit 1 |
| option3 | 7+ | same name in two modules | PASS | exit 1 |
| option3 | 7+ | body of a requirement | PASS | exit 1 |
| option3 | 6+ | a declaration moved to another file still resolves | PASS | exit 0 |
| option3 | + | sources outside any Swift package | PASS | exit 0 |
| option3 | 9+ | Xcode renders a catalog that was generated into the target | PASS | 16 code blocks; the authored catalog moves out of the target |
| option3 | + | an extension of a type alias resolves to the real type | **FAIL** | needs semantic information |
| symbol graph | + | the compiler's symbol graph resolves the same extension | PASS | {"path": ["SessionManager", "throughAlias()"], "line": {"line": 1, "character": 32}} |
| hybrid | 1 | swift build succeeds | PASS | exit 0, 0 errors |
| hybrid | 2 | swift test succeeds | PASS | exit 0; Test run with 8 tests in 0 suites passed after 0.003 seconds. |
| hybrid | 3 | documentation builds with --warnings-as-errors | PASS | exit 0 |
| hybrid | 4 | render JSON contains the production code | PASS | 8 code blocks; restoreSession() and a second declaration match the source |
| hybrid | 5 | markers are not rendered | PASS | 0 marker lines |
| hybrid | 6 | a production edit reaches the documentation | PASS | exit 0 |
| hybrid | 7 | a broken reference fails the build by default | PASS | exit 1; exit 1 with --warnings-as-errors |
| hybrid | 8 | package targets and tracked files are unchanged | PASS | 0 extra targets |
| hybrid | 9 | Xcode docbuild of the authored catalog renders the code (after the generate step) | PASS | exit 0, 8 code blocks |
| hybrid | 10 | every snippet has a link to its exact lines at a commit | PASS | 8 of 8 links verified with git show |
| hybrid | 9+ | Xcode docbuild alone regenerates through the scheme pre-action and shows an edit | PASS | exit 0, 8 code blocks |
| hybrid | 9+ | a broken reference fails the Xcode docbuild with file and line | PASS | exit 65 |
