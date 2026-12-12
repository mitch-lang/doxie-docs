#!/bin/bash
# Regenerates the snippet graph inside the catalog. Run by the AcmeAuth scheme before every build, and by CI.
set -euo pipefail
cd "$(dirname "$0")/.."
tool="${GENERATE_SNIPPETS:-../../Options/Hybrid-SnippetGraph/.build/release/generate-snippets}"
catalog=Sources/AcmeAuth/AcmeAuth.docc

# A link is only truthful if HEAD contains exactly the sources being shown.
link=()
if git diff --quiet HEAD -- 'Sources/*.swift'; then
  origin="$(git remote get-url origin)"
  link=(--source-url "${origin%.git}/blob/$(git rev-parse HEAD)")
fi
"$tool" "$catalog" --output "$catalog/snippets.symbols.json" ${link[@]+"${link[@]}"}
