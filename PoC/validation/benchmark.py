#!/usr/bin/env python3
"""Measures tool build time, run time, code size, and dependencies. Run ./run.sh benchmark [<large Swift source dir>]."""
import json, os, re, shutil, statistics, subprocess, sys, tempfile, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OPTIONS = {"option2": ("Options/Option2-Preprocessor", "embed-source"),
           "option3": ("Options/Option3-SwiftSyntax", "embed-symbols"),
           "hybrid": ("Options/Hybrid-SnippetGraph", "generate-snippets")}


def timed(cwd, *command):
    start = time.perf_counter()
    run = subprocess.run(command, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    assert run.returncode == 0, run.stdout[-2000:]
    return time.perf_counter() - start


def median(runs, cwd, *command):
    return round(statistics.median(timed(cwd, *command) for _ in range(runs)), 3)


def lines_of_code(directory):
    total = 0
    for base, _, files in os.walk(directory):
        for name in files:
            if name.endswith((".swift", ".sh")) and not os.path.islink(os.path.join(base, name)):
                with open(os.path.join(base, name)) as f:
                    total += sum(1 for l in f if l.strip() and not l.strip().startswith(("//", "#")))
    return total


def main():
    result = {"lines_of_code": {}, "clean_build_seconds": {}, "dependencies": {}, "run_seconds": {}}
    for key, (path, tool) in OPTIONS.items():
        package = os.path.join(ROOT, path)
        result["lines_of_code"][key] = {"sources": lines_of_code(package + "/Sources"), "tests": lines_of_code(package + "/Tests")}
        resolved = os.path.join(package, "Package.resolved")
        pins = json.load(open(resolved))["pins"] if os.path.exists(resolved) else []
        result["dependencies"][key] = [f"{p['identity']} {p['state'].get('version')}" for p in pins]
        for configuration in ("debug", "release"):
            scratch = tempfile.mkdtemp()
            # Dependencies are fetched first so that only compilation is measured.
            timed(package, "swift", "package", "--scratch-path", scratch, "resolve")
            result["clean_build_seconds"].setdefault(key, {})[configuration] = round(
                timed(package, "swift", "build", "-c", configuration, "--scratch-path", scratch, "--product", tool), 1)
            shutil.rmtree(scratch)
        print(key, result["clean_build_seconds"][key], flush=True)
    result["lines_of_code"]["option1b (script only)"] = lines_of_code(os.path.join(ROOT, "Options/Option1b-OfficialExtractor"))

    binaries = {k: os.path.join(ROOT, p, ".build", "release", t) for k, (p, t) in OPTIONS.items()}
    for key, output in [("option2", "B.docc"), ("option3", "B.docc"), ("hybrid", "B.symbols.json")]:
        work = os.path.join(ROOT, "Workspaces", key)
        result["run_seconds"][key + ", AcmeKit"] = median(10, work, binaries[key], "Sources/AcmeAuth/AcmeAuth.docc", "--output", ".docs-build/" + output)
    work = os.path.join(ROOT, "Workspaces", "option2")
    result["run_seconds"]["docc convert alone, AcmeKit"] = median(
        10, work, "xcrun", "docc", "convert", ".docs-build/AcmeAuth.docc", "--additional-symbol-graph-dir", ".docs-build/symbols", "--output-dir", ".docs-build/Bench.doccarchive")

    if len(sys.argv) > 1:
        corpus = os.path.abspath(sys.argv[1])
        swift = [os.path.join(b, f) for b, _, fs in os.walk(corpus) for f in fs if f.endswith(".swift")]
        count = sum(sum(1 for _ in open(f, errors="ignore")) for f in swift)
        result["corpus"] = {"name": os.path.basename(corpus), "files": len(swift), "lines": count}
        with tempfile.TemporaryDirectory() as temporary:
            for name, directive in [("option2", f'@Source(path: "{os.path.relpath(max(swift, key=os.path.getsize), corpus)}", lines: "1-20")'),
                                    ("option3", '@Source(symbol: "DocumentationContext", content: "signature")')]:
                catalog = os.path.join(temporary, name, "A.docc")
                os.makedirs(catalog)
                with open(catalog + "/A.md", "w") as f: f.write("# A\n\n" + directive + "\n")
                extra = ["--module", "Corpus=" + corpus] if name == "option3" else []
                result["run_seconds"][f"{name}, {len(swift)} files"] = median(
                    5, corpus, binaries[name], catalog, "--output", os.path.join(temporary, name, "B.docc"), *extra)
    os.makedirs(os.path.join(ROOT, "results"), exist_ok=True)
    with open(os.path.join(ROOT, "results", "benchmark.json"), "w") as f: json.dump(result, f, indent=1)
    print(json.dumps(result, indent=1))


if __name__ == "__main__":
    main()
