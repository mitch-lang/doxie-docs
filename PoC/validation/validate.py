#!/usr/bin/env python3
"""End-to-end validation of every approach. Run ./run.sh validate (about 5-10 minutes).

A check passes when the approach meets the requirement. Known shortcomings are marked `known_failure=True`: they are
reported as FAIL, but only a result that differs from what is recorded here makes this script exit with status 1.
"""
import json, os, re, shutil, subprocess, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import renderjson

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORK = os.path.join(ROOT, "Workspaces")
RESULTS = os.path.join(ROOT, "results")
PAGE = "acmeauth/sessionlifecycle"
ARTICLE = "Sources/AcmeAuth/AcmeAuth.docc/SessionLifecycle.md"
results, transcript = [], []


def sh(cwd, *command):
    run = subprocess.run(command, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    return run.returncode, run.stdout


def read(*path):
    with open(os.path.join(*path), encoding="utf-8") as f:
        return f.read()


def write(text, *path):
    os.makedirs(os.path.dirname(os.path.join(*path)), exist_ok=True)
    with open(os.path.join(*path), "w", encoding="utf-8") as f:
        f.write(text)


def check(approach, requirement, title, ok, evidence="", known_failure=False):
    ok = bool(ok)
    unexpected = ok == known_failure
    results.append(dict(approach=approach, requirement=requirement, title=title, passed=ok, unexpected=unexpected, evidence=evidence))
    status = ("PASS" if ok else "FAIL") + (" (UNEXPECTED)" if unexpected else " (known)" if not ok else "")
    print(f"{status:18} [{approach}] {requirement}. {title}" + (f" -- {evidence}" if evidence else ""), flush=True)


def record(title, output, *needles):
    """Keeps the relevant lines of a command's output for the report."""
    lines = [l for l in output.split("\n") if any(n in l for n in needles)] if needles else output.strip().split("\n")
    transcript.append(f"## {title}\n\n```text\n" + "\n".join(dict.fromkeys(lines)).replace(ROOT + "/", "")[:2500] + "\n```\n")


def dedent(lines):
    lines = [l for l in lines if not re.match(r"\s*// snippet\.", l)]
    while lines and not lines[0].strip(): lines.pop(0)
    while lines and not lines[-1].strip(): lines.pop()
    indent = min((len(l) - len(l.lstrip()) for l in lines if l.strip()), default=0)
    return [l[indent:].rstrip() for l in lines]


def production(workspace, path, start):
    """The declaration that begins with `start`, cut out by indentation. Independent of every tool under test."""
    lines = read(workspace, path).split("\n")
    first = next(i for i, l in enumerate(lines) if l.strip().startswith(start))
    indent = lines[first][: len(lines[first]) - len(lines[first].lstrip())]
    last = next(i for i in range(first, len(lines)) if lines[i] == indent + "}")
    return dedent(lines[first : last + 1])


def contains(blocks, expected):
    text = "\n".join(expected)
    return any(text in "\n".join(l.rstrip() for l in block) for block in blocks)


class Approach:
    """A staged package, how to prepare its catalog, and how to build documentation from it."""

    def __init__(self, key, option, directory, blocks, tool=None, generate=None):
        self.key, self.option, self.blocks, self.tool, self.generate = key, option, blocks, tool, generate
        self.path = os.path.join(WORK, directory)
        self.archive = os.path.join(self.path, ".docs-build", "AcmeAuth.doccarchive")
        self.stage()

    def stage(self, dest=None):
        code, out = sh(ROOT, "scripts/stage.sh", self.option, dest or self.path)
        assert code == 0, out
        os.makedirs(os.path.join(dest or self.path, ".docs-build"), exist_ok=True)

    def docs(self, strict=False):
        """Returns (exit status, output). The first failing step ends the build, as it would in CI."""
        flags = ["--warnings-as-errors"] if strict else []
        shutil.rmtree(self.archive, ignore_errors=True)
        if self.tool:
            return sh(ROOT, "scripts/docs.sh", self.path, self.tool, *flags)
        output = ""
        if self.generate:
            code, output = self.generate(self.path)
            if code != 0: return code, output
        code, text = sh(self.path, "swift", "package", "--allow-writing-to-directory", ".docs-build", "generate-documentation",
                        "--target", "AcmeAuth", "--output-path", self.archive, *flags)
        return code, output + text

    def rendered(self, archive=None):
        try: return renderjson.code_listings(archive or self.archive, PAGE)
        except FileNotFoundError: return []

    def xcode(self):
        derived = os.path.join(self.path, ".docs-build", "DerivedData")
        shutil.rmtree(os.path.join(derived, "Build", "Products"), ignore_errors=True)
        code, out = sh(self.path, "xcodebuild", "docbuild", "-scheme", "AcmeAuth", "-destination", "platform=macOS", "-derivedDataPath", derived)
        return code, out, os.path.join(derived, "Build", "Products", "Debug", "AcmeAuth.doccarchive")


def baseline_targets():
    sh(ROOT, "scripts/stage.sh", "none", os.path.join(WORK, "baseline"))
    return targets(os.path.join(WORK, "baseline"))


def targets(path):
    out = subprocess.run(["swift", "package", "describe", "--type", "json"], cwd=path, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True).stdout
    return sorted((t["name"], t["type"]) for t in json.loads(out)["targets"])


def common(a, baseline, broken, build_breaks=False, xcode_native=False, lenient=False, links=True):
    """The ten requirements of the brief."""
    k = a.key
    code, out = sh(a.path, "swift", "build")
    errors = len(set(re.findall(r"^/.*error: .*$", out, re.M)))
    check(k, 1, "swift build succeeds", code == 0, f"exit {code}, {errors} errors", build_breaks)
    if code: record(f"{k}: swift build", out, "error: cannot find")
    code, out = sh(a.path, "swift", "test")
    check(k, 2, "swift test succeeds", code == 0, f"exit {code}; " + (re.findall(r"Test run with .*", out) or ["tests did not run"])[0], build_breaks)

    code, out = a.docs(strict=True)
    check(k, 3, "documentation builds with --warnings-as-errors", code == 0 and os.path.isdir(a.archive), f"exit {code}")
    if code: record(f"{k}: docs", out, "error", "warning")

    blocks = a.rendered()
    restore = production(a.path, "Sources/AcmeAuth/SessionManager.swift", "public func restoreSession()")
    store = production(a.path, "Sources/AcmeAuth/SessionStore.swift" if k != "hybrid" else "Sources/AcmeAuth/Configuration.swift",
                       "public final class SessionStore" if k != "hybrid" else "public func validate()")
    check(k, 4, "render JSON contains the production code", len(blocks) >= a.blocks and contains(blocks, restore) and contains(blocks, store),
          f"{len(blocks)} code blocks; restoreSession() and a second declaration match the source")
    leaked = [l for b in blocks for l in b if "// snippet." in l]
    check(k, 5, "markers are not rendered", blocks and not leaked, f"{len(leaked)} marker lines")

    source = os.path.join("Sources", "AcmeAuth", "SessionManager.swift")
    original, article = read(a.path, source), read(a.path, ARTICLE)
    write(original.replace("currentSession = stored\n", "currentSession = stored // EDITED\n"), a.path, source)
    code, _ = a.docs()
    check(k, 6, "a production edit reaches the documentation", any("// EDITED" in l for b in a.rendered() for l in b), f"exit {code}")
    write(original, a.path, source)

    write(article.replace(*broken), a.path, ARTICLE)
    assert read(a.path, ARTICLE) != article, "the reference was not broken"
    code, out = a.docs()
    strict, _ = a.docs(strict=True)
    located = bool(re.search(r"SessionLifecycle\.md:\d+", out))
    check(k, 7, "a broken reference fails the build by default", code != 0 and located, f"exit {code}; exit {strict} with --warnings-as-errors", lenient)
    record(f"{k}: broken reference", out, "couldn't be found", "SessionLifecycle.md:", "suggestion:", "did you mean", "  Acme")
    write(article, a.path, ARTICLE)

    _, status = sh(a.path, "git", "status", "--porcelain")
    check(k, 8, "package targets and tracked files are unchanged", targets(a.path) == baseline and not status.strip(),
          f"{len(targets(a.path)) - len(baseline)} extra targets", build_breaks)

    if a.generate: a.generate(a.path)
    code, out, archive = a.xcode()
    found = len(a.rendered(archive))
    check(k, 9, "Xcode docbuild of the authored catalog renders the code" + (" (after the generate step)" if a.generate else ""),
          found >= a.blocks, f"exit {code}, {found} code blocks", not xcode_native)
    if not found: record(f"{k}: Xcode docbuild", out, "SessionLifecycle.md:7")

    code, out = a.docs()
    check_links(a, links)


def check_links(a, expected):
    """Follows every link through `git show` and compares the lines it points at with the rendered code."""
    blocks = [[l.rstrip() for l in b] for b in a.rendered()]
    urls = [u for u in renderjson.links(a.archive, PAGE) if "/blob/" in u]
    good = 0
    for url in urls:
        commit, path, first, last = re.match(r".*/blob/([0-9a-f]{40})/(.+)#L(\d+)-L(\d+)$", url).groups()
        text = subprocess.run(["git", "show", f"{commit}:{path}"], cwd=a.path, stdout=subprocess.PIPE, text=True).stdout
        lines = text.split("\n")[int(first) - 1 : int(last)]
        shown = dedent(lines)
        # A signature ends before the opening brace of its last line.
        good += shown in blocks or (shown[:-1] + [re.sub(r"\s*\{$", "", shown[-1])]) in blocks
    check(a.key, 10, "every snippet has a link to its exact lines at a commit", urls and good == len(urls), f"{good} of {len(urls)} links verified with git show", not expected)


def failures(a, approach_tool, cases):
    """Each broken directive must fail the build and name the article line and the reason."""
    article = read(a.path, ARTICLE)
    log = []
    for title, directive, expected in cases:
        write("# Session lifecycle\n\nText.\n\n" + directive + "\n", a.path, ARTICLE)
        code, out = sh(a.path, approach_tool, "Sources/AcmeAuth/AcmeAuth.docc", "--output", ".docs-build/Broken.docc")
        ok = code == 1 and "SessionLifecycle.md:5: error: " in out and expected in out and not os.path.exists(os.path.join(a.path, ".docs-build/Broken.docc"))
        check(a.key, "7+", title, ok, f"exit {code}")
        log.append(out.strip())
    write(article, a.path, ARTICLE)
    record(f"{a.key}: diagnostics", "\n".join(log))


def option1_details(a):
    """How far symbolic links get, one variant at a time."""
    k = "option1 variants"
    scratch = os.path.join(WORK, "option1-variants")
    shutil.rmtree(scratch, ignore_errors=True)

    def variant(name, links, files={}, article=None):
        path = os.path.join(scratch, name)
        a.stage(path)
        shutil.rmtree(os.path.join(path, "Snippets"))
        for file, text in files.items(): write(text, path, file)
        for link, target in links.items():
            os.makedirs(os.path.dirname(os.path.join(path, link)), exist_ok=True)
            os.symlink(target, os.path.join(path, link))
        if article: write("# Session lifecycle\n\nText.\n\n" + article + "\n", path, ARTICLE)
        v = Approach.__new__(Approach)
        v.__dict__.update(a.__dict__, path=path, archive=os.path.join(path, ".docs-build", "AcmeAuth.doccarchive"))
        return v

    v = variant("self-contained", {"Snippets/RetryPolicy.swift": "../Sources/AcmeNetworking/RetryPolicy.swift"}, article='@Snippet(path: "RetryPolicy", slice: "backoff")')
    code, _ = sh(v.path, "swift", "build"); v.docs()
    check(k, "1a", "a file without module dependencies builds and renders", code == 0 and len(v.rendered()) == 1, f"build exit {code}")

    v = variant("directory-link", {"Snippets/AcmeNetworking": "../Sources/AcmeNetworking"}, article='@Snippet(path: "AcmeNetworking/RetryPolicy")')
    _, out = v.docs()
    check(k, "1b", "a symbolic link to a directory is followed", len(v.rendered()) == 1, "ignored without a diagnostic about the link", True)

    same = {f"Sources/{m}/Limits.swift": f"enum {m}Limits {{}}\n" for m in ("AcmeAuth", "AcmeNetworking")}
    v = variant("same-file-name", {f"Snippets/{m}/Limits.swift": f"../../Sources/{m}/Limits.swift" for m in ("AcmeAuth", "AcmeNetworking")}, same,
                '@Snippet(path: "AcmeAuth/Limits")\n\n@Snippet(path: "AcmeNetworking/Limits")')
    _, out = v.docs()
    rendered = ["".join(b) for b in v.rendered()]
    check(k, "1c", "equal file names in two modules both render", len(set(rendered)) == 2, f"{len(rendered)} blocks, {len(set(rendered))} distinct", True)
    record("option1: equal file names", out, "duplicate product", "couldn't be found")

    trap = "func before() {}\n// snippet.end-session\nfunc endSession() {}\n// snippet.end\n// snippet.hide-token\nfunc hideToken() {}\n// snippet.end\nfunc after() {}\n"
    v = variant("slice-names", {"Snippets/Trap.swift": "../Sources/AcmeAuth/Trap.swift"}, {"Sources/AcmeAuth/Trap.swift": trap}, '@Snippet(path: "Trap", slice: "end-session")\n\n@Snippet(path: "Trap")')
    _, out = v.docs()
    check(k, "1d", "slice names may start with end, show, or hide", len(v.rendered()) == 2 and any("func after() {}" in b for b in v.rendered()),
          "'end-session' reads as 'end'; 'hide-token' hides the rest of the file", True)

    header = "// Copyright Acme. All rights reserved.\n\nenum Header {}\n"
    v = variant("license-header", {"Snippets/Header.swift": "../Sources/AcmeAuth/Header.swift"}, {"Sources/AcmeAuth/Header.swift": header}, '@Snippet(path: "Header")')
    v.docs()
    prose = [n.get("text", "") for n in renderjson.walk(renderjson.load(v.archive, PAGE)["primaryContentSections"]) if n.get("type") == "text"]
    check(k, "1e", "a file header comment is not rendered as prose", not any("Copyright" in t for t in prose), "the header becomes a paragraph above the code", True)

    v = variant("uppercase-extension", {"Snippets/AcmeAuth/SessionManager.SWIFT": "../../Sources/AcmeAuth/SessionManager.swift"}, article='@Snippet(path: "AcmeAuth/SessionManager", slice: "restore-session")')
    code, _ = sh(v.path, "swift", "build"); v.docs()
    check(k, "1f", "workaround: a '.SWIFT' link escapes SwiftPM but not the extractor", code == 0 and len(v.rendered()) == 1, "undocumented")

    os.remove(os.path.join(v.path, "Snippets/AcmeAuth/SessionManager.SWIFT"))
    os.symlink("../../Sources/AcmeAuth/Gone.swift", os.path.join(v.path, "Snippets/AcmeAuth/SessionManager.SWIFT"))
    code, out = v.docs(strict=True)
    check(k, "1g", "a dangling link fails the documentation build", code != 0, f"exit {code}; {len(v.rendered())} stale block(s) from the previous run", True)
    record("option1: dangling link", out, "Fatal error")

    clone = os.path.join(scratch, "clone")
    sh(ROOT, "git", "clone", "-q", a.path, clone)
    links = [os.path.join(d, f) for d, _, fs in os.walk(os.path.join(clone, "Snippets")) for f in fs]
    check(k, "1h", "relative links survive a clone to another location", len(links) == 3 and all(os.path.islink(l) and os.path.exists(l) for l in links), f"{len(links)} links resolve")
    plain = os.path.join(scratch, "clone-without-symlinks")
    sh(ROOT, "git", "-c", "core.symlinks=false", "clone", "-q", a.path, plain)
    text = read(plain, "Snippets/AcmeAuth/SessionManager.swift")
    check(k, "1i", "links survive a clone with core.symlinks=false (Windows default)", "actor" in text, f"file contains '{text}'", True)

    v = variant("ordinary-snippet", {}, {"Snippets/Plain.swift": "import AcmeAuth\n\nprint(Configuration(issuer: \"acme\"))\n"}, '@Snippet(path: "Plain")')
    _, _, archive = v.xcode()
    check(k, "1j", "Xcode renders an ordinary snippet, without any link", len(v.rendered(archive)) == 1, "Xcode does not extract snippets", True)


def option3_details(a):
    k, tool = a.key, a.tool
    article = read(a.path, ARTICLE)
    auth = os.path.join(a.path, "Sources", "AcmeAuth")
    moved = read(auth, "SessionManager+Refresh.swift")
    os.remove(os.path.join(auth, "SessionManager+Refresh.swift"))
    write(moved, auth, "Moved", "Elsewhere.swift")
    code, _ = a.docs()
    check(k, "6+", "a declaration moved to another file still resolves", code == 0 and any("func validToken" in l for b in a.rendered() for l in b), f"exit {code}")
    shutil.rmtree(os.path.join(auth, "Moved")); write(moved, auth, "SessionManager+Refresh.swift")

    outside = os.path.join(WORK, "outside-any-package", "App")
    write("import UIKit\n\nfinal class AppDelegate: UIResponder {\n    func launch() { start() }\n}\n", outside, "AppDelegate.swift")
    write('# Session lifecycle\n\nText.\n\n@Source(symbol: "App.AppDelegate.launch()")\n\n@Source(path: "../outside-any-package/App/AppDelegate.swift", lines: "3-5")\n', a.path, ARTICLE)
    code, out = sh(a.path, tool, "Sources/AcmeAuth/AcmeAuth.docc", "--output", ".docs-build/Outside.docc", "--module", "App=../outside-any-package/App")
    text = read(a.path, ".docs-build/Outside.docc/SessionLifecycle.md") if code == 0 else out
    check(k, "+", "sources outside any Swift package", text.count("func launch() { start() }") == 2, f"exit {code}")
    write(article, a.path, ARTICLE)

    # Xcode only knows the catalog inside the target, so the authored one has to live elsewhere.
    target, authored = os.path.join(auth, "AcmeAuth.docc"), os.path.join(a.path, "Documentation", "AcmeAuth.docc")
    shutil.move(target, authored)
    code, _ = sh(a.path, tool, "Documentation/AcmeAuth.docc", "--output", "Sources/AcmeAuth/AcmeAuth.docc")
    _, _, archive = a.xcode()
    check(k, "9+", "Xcode renders a catalog that was generated into the target", code == 0 and len(a.rendered(archive)) == a.blocks,
          f"{len(a.rendered(archive))} code blocks; the authored catalog moves out of the target")
    shutil.rmtree(target); shutil.move(authored, target); os.rmdir(os.path.dirname(authored))

    # What syntax alone cannot see, compared with the compiler's symbol graph.
    write("public typealias Manager = SessionManager\nextension Manager { public func throughAlias() {} }\n", auth, "Alias.swift")
    write('# Session lifecycle\n\nText.\n\n@Source(symbol: "SessionManager.throughAlias()")\n', a.path, ARTICLE)
    code, _ = sh(a.path, tool, "Sources/AcmeAuth/AcmeAuth.docc", "--output", ".docs-build/Alias.docc")
    check(k, "+", "an extension of a type alias resolves to the real type", code == 0, "needs semantic information", True)
    sh(a.path, "swift", "build", "--target", "AcmeAuth")
    _, module = sh(a.path, "swift", "build", "--show-bin-path")
    graph = os.path.join(a.path, ".docs-build", "semantic"); shutil.rmtree(graph, ignore_errors=True); os.makedirs(graph)
    machine = os.uname().machine
    _, sdk = sh(a.path, "xcrun", "--show-sdk-path")
    sh(a.path, "xcrun", "swift-symbolgraph-extract", "-module-name", "AcmeAuth", "-minimum-access-level", "private", "-target", f"{machine}-apple-macosx14.0",
       "-sdk", sdk.strip(), "-I", module.strip().split("\n")[-1] + "/Modules", "-output-dir", graph)
    symbols = json.loads(read(graph, "AcmeAuth.symbols.json"))["symbols"]
    symbol = next((s for s in symbols if s["names"]["title"].startswith("throughAlias")), None)
    check("symbol graph", "+", "the compiler's symbol graph resolves the same extension", symbol and symbol["pathComponents"][0] == "SessionManager",
          json.dumps(dict(path=symbol["pathComponents"], line=symbol["location"]["position"])) if symbol else "missing")
    os.remove(os.path.join(auth, "Alias.swift")); write(article, a.path, ARTICLE)


def scheme_details(a):
    """The checked-in scheme regenerates the graph, so Build Documentation is the only step."""
    graph, source = os.path.join(a.path, "Sources/AcmeAuth/AcmeAuth.docc/snippets.symbols.json"), "Sources/AcmeAuth/Configuration.swift"
    original = read(a.path, source)
    os.remove(graph)
    write(original.replace("throw AuthenticationError.missingIssuer\n", "throw AuthenticationError.missingIssuer // EDITED\n"), a.path, source)
    code, _, archive = a.xcode()
    found = a.rendered(archive)
    check(a.key, "9+", "Xcode docbuild alone regenerates through the scheme pre-action and shows an edit",
          len(found) == a.blocks and any("// EDITED" in l for b in found for l in b), f"exit {code}, {len(found)} code blocks")
    write(original, a.path, source)

    article = read(a.path, ARTICLE)
    write(article.replace("restoreSession()#body", "restoreSesion()#body"), a.path, ARTICLE)
    code, out, _ = a.xcode()
    check(a.key, "9+", "a broken reference fails the Xcode docbuild with file and line",
          code != 0 and "SessionLifecycle.md:11: error: no declaration matches" in out, f"exit {code}")
    record(f"{a.key}: broken reference in Xcode", out, "no declaration matches", "  AcmeAuth.", "BUILD DOCUMENTATION FAILED")
    write(article, a.path, ARTICLE)
    a.docs()


def unit_tests(name, path):
    code, out = sh(os.path.join(ROOT, path), "swift", "test")
    check(name, "unit", f"swift test in {path}", code == 0, (re.findall(r"Test run with .*", out) or ["did not run"])[0])


def main():
    started = time.time()
    os.makedirs(RESULTS, exist_ok=True)
    tools = {}
    for name, path in [("embed-source", "Options/Option2-Preprocessor"), ("embed-symbols", "Options/Option3-SwiftSyntax"), ("generate-snippets", "Options/Hybrid-SnippetGraph")]:
        code, out = sh(os.path.join(ROOT, path), "swift", "build", "-c", "release")
        assert code == 0, out
        tools[name] = os.path.join(ROOT, path, ".build", "release", name)
    unit_tests("option2", "Options/Option2-Preprocessor")
    unit_tests("option3", "Options/Option3-SwiftSyntax")
    unit_tests("hybrid", "Options/Hybrid-SnippetGraph")
    unit_tests("scanner vs swift-markdown", "validation/directive-oracle")
    baseline = baseline_targets()

    one = Approach("option1", "Option1-Symlinks", "option1", 4)
    common(one, baseline, ("AcmeAuth/SessionStore", "AcmeAuth/SessionStor"), build_breaks=True, lenient=True, links=False)
    option1_details(one)

    def extractor(path): return sh(ROOT, "Options/Option1b-OfficialExtractor/generate.sh", path)
    common(Approach("option1b", "Option1b-OfficialExtractor", "option1b", 4, generate=extractor), baseline,
           ("AcmeAuth/SessionStore", "AcmeAuth/SessionStor"), xcode_native=True, lenient=True, links=False)

    two = Approach("option2", "Option2-Preprocessor", "option2", 8, tool=tools["embed-source"])
    common(two, baseline, ('slice: "sign-in"', 'slice: "sign-inn"'))
    path = "Sources/AcmeAuth/SessionManager.swift"
    failures(two, tools["embed-source"], [
        ("missing file", '@Source(path: "Sources/AcmeAuth/Nope.swift")', "cannot read source file"),
        ("missing region", f'@Source(path: "{path}", slice: "nope")', "no region 'nope'"),
        ("invalid line range", f'@Source(path: "{path}", lines: "80-900")', "is outside"),
        ("malformed directive", f"@Source(path: {path})", "malformed @Source"),
    ])
    duplicate = os.path.join(two.path, "Sources/AcmeAuth/Duplicate.swift")
    write("// snippet.a\nenum A {}\n// snippet.end\n// snippet.a\nenum B {}\n// snippet.end\n", duplicate)
    failures(two, tools["embed-source"], [("duplicate region", '@Source(path: "Sources/AcmeAuth/Duplicate.swift", slice: "a")', "duplicate region 'a'")])
    os.remove(duplicate)

    three = Approach("option3", "Option3-SwiftSyntax", "option3", 16, tool=tools["embed-symbols"])
    common(three, baseline, ("SessionManager.validToken(at:)", "SessionManager.validTokn(at:)"))
    failures(three, tools["embed-symbols"], [
        ("missing symbol", '@Source(symbol: "SessionManager.restoreSesion()")', "did you mean:\n  AcmeAuth.SessionManager.restoreSession()"),
        ("ambiguous overload", '@Source(symbol: "SessionManager.signIn(with:)")', "is ambiguous; use one of:\n  AcmeAuth.SessionManager.signIn(with: Credentials)"),
        ("same name in two modules", '@Source(symbol: "Configuration")', "AcmeNetworking.Configuration"),
        ("body of a requirement", '@Source(symbol: "AuthenticationService.revoke(_:)", content: "body")', "has no body"),
    ])
    option3_details(three)

    def generator(path): return sh(path, "Scripts/generate-snippets.sh")
    hybrid = Approach("hybrid", "Hybrid-SnippetGraph", "hybrid", 8, generate=generator)
    common(hybrid, baseline, ("SessionManager.signIn(with: SSOAssertion)", "SessionManager.signIn(with: SAMLAssertion)"), xcode_native=True)
    scheme_details(hybrid)

    unexpected = [r for r in results if r["unexpected"]]
    write(json.dumps(results, indent=1), RESULTS, "validation.json")
    write("# Command output captured by validate.py\n\n" + "\n".join(transcript), RESULTS, "transcript.md")
    rows = [f"| {r['approach']} | {r['requirement']} | {r['title']} | {'PASS' if r['passed'] else '**FAIL**'} | {r['evidence'].replace('|', '/')} |" for r in results]
    write("# Results of validate.py\n\n| Approach | Requirement | Check | Result | Evidence |\n|---|---|---|---|---|\n" + "\n".join(rows) + "\n", RESULTS, "validation.md")
    passed = sum(r["passed"] for r in results)
    print(f"\n{passed} passed, {len(results) - passed} failed, {len(unexpected)} unexpected, {time.time() - started:.0f} s")
    sys.exit(1 if unexpected else 0)


if __name__ == "__main__":
    main()
