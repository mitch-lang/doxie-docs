#!/bin/bash
# Entry point for every experiment. usage: ./run.sh <option1|option1b|option2|option3|hybrid|test|validate|benchmark> [args]
set -euo pipefail
cd "$(dirname "$0")"
tool() { swift build -c release --package-path "Options/$1" --product "$2" >&2; echo "$PWD/Options/$1/.build/release/$2"; }
plugin() { # Builds documentation with the unmodified swift-docc-plugin.
  mkdir -p "$1/.docs-build"
  (cd "$1" && swift package --allow-writing-to-directory .docs-build generate-documentation --target AcmeAuth \
    --output-path .docs-build/AcmeAuth.doccarchive)
}
show() { python3 validation/renderjson.py "$1/.docs-build/AcmeAuth.doccarchive" acmeauth/sessionlifecycle; echo "archive: $1/.docs-build/AcmeAuth.doccarchive"; }

case "${1:-}" in
  option1)
    scripts/stage.sh Option1-Symlinks Workspaces/option1
    plugin Workspaces/option1; show Workspaces/option1
    echo "--- swift build (expected to fail)"; (cd Workspaces/option1 && swift build 2>&1 | grep '^/.*error:' | sort -u | head -5) ;;
  option1b)
    scripts/stage.sh Option1b-OfficialExtractor Workspaces/option1b
    Options/Option1b-OfficialExtractor/generate.sh Workspaces/option1b
    plugin Workspaces/option1b; show Workspaces/option1b ;;
  option2)
    t="$(tool Option2-Preprocessor embed-source)"; scripts/stage.sh Option2-Preprocessor Workspaces/option2
    scripts/docs.sh Workspaces/option2 "$t"; show Workspaces/option2 ;;
  option3)
    t="$(tool Option3-SwiftSyntax embed-symbols)"; scripts/stage.sh Option3-SwiftSyntax Workspaces/option3
    scripts/docs.sh Workspaces/option3 "$t"; show Workspaces/option3 ;;
  hybrid)
    t="$(tool Hybrid-SnippetGraph generate-snippets)"; scripts/stage.sh Hybrid-SnippetGraph Workspaces/hybrid
    GENERATE_SNIPPETS="$t" Workspaces/hybrid/Scripts/generate-snippets.sh
    plugin Workspaces/hybrid; show Workspaces/hybrid ;;
  test) for p in Options/Option2-Preprocessor Options/Option3-SwiftSyntax Options/Hybrid-SnippetGraph validation/directive-oracle; do swift test --package-path "$p"; done ;;
  validate) exec python3 validation/validate.py ;;
  benchmark) shift; exec python3 validation/benchmark.py "$@" ;;
  *) sed -n 2p "$0"; exit 2 ;;
esac
