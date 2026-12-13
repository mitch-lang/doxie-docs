# Use DoxieDocs with Xcode

Update the code in your articles whenever Xcode builds documentation.

## Run it before each build

Choose Product > Scheme > Edit Scheme, then Build > Pre-actions, and add a Run Script action. Under "Provide build settings
from", choose your target. A broken reference then fails the build.

For a package opened in Xcode:

```bash
set -e
cd "${WORKSPACE_PATH%%/.swiftpm/*}"
xcrun --sdk macosx swift package --allow-writing-to-package-directory dxd
```

An Xcode project needs the command line tool, see <doc:Installing>. Tell it where each module is, because there is no package
manifest:

```bash
set -e
PATH="$HOME/.local/bin:$PATH"
dxd --root "$PROJECT_DIR" --module Shop=Shop --module ShopKit=Frameworks/ShopKit
```

Only builds through that scheme run `dxd`. Other schemes show what it generated last. `dxd snippets --help` lists all options.
