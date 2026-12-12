#!/bin/bash
# Runs swift-docc-plugin's own snippet-extract on Docs/Snippets, which SwiftPM does not treat as snippet targets,
# and puts the result into the catalog, where both Xcode and the SwiftPM plugin pick it up.
# usage: generate.sh <package-dir>
set -euo pipefail
cd "$1"
plugin=.build/checkouts/swift-docc-plugin
[ -d "$plugin" ] || swift package resolve
# snippet-extract is not a public product of the plugin package, so it is built from the checkout.
swift build --quiet --package-path "$plugin" --scratch-path .build/snippet-extract --product snippet-extract
tool="$(swift build --package-path "$plugin" --scratch-path .build/snippet-extract --show-bin-path)/snippet-extract"
output=Sources/AcmeAuth/AcmeAuth.docc/snippets.symbols.json
rm -f "$output"
find "$PWD/Docs/Snippets" -name '*.swift' -print0 | xargs -0 "$tool" --module-name AcmeKit --output "$PWD/$output"
