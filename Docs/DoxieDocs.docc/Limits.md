# Limits

What DoxieDocs cannot do, and what to do instead.

## Code in articles

- **The data format is not a published specification.** DocC documents that it reads symbol graph files from a catalog, but not
  how they describe snippets. After an Xcode update, run `swift test` in this repository: one test builds documentation with the
  installed DocC and checks the result.
- DoxieDocs parses code but does not compile it. It does not resolve type aliases, so `extension Alias` is not found under the
  original type. It sees every branch of `#if`, and cannot tell apart overloads that differ only in generic constraints. In these
  cases it reports an error; use a region instead.
- The package plugin and `dxd build` know which files a target leaves out. With `--module`, `dxd` reads every Swift file in the
  directory.
- It only reads articles and tutorials in a catalog, not `@Snippet` in documentation comments.
- Ordinary files in `Snippets` still work next to it, but only with swift-docc-plugin, not in Xcode.

## Websites

- Tutorials are left out, with a warning for each one. So are images and downloads that are symbolic links.
- The pages open over HTTP, not from the Finder, because their addresses are directories. `dxd serve` shows them.
- `dxd serve` does not notice changes in other packages that a `target` depends on. Start it again after those.
- `swift package dxd` only generates snippets. A plugin cannot compile the package it belongs to.
- DocC drops HTML in articles, so `Array<Int>` loses `<Int>` unless it is in backticks.
- Only Swift code gets colors.

## Books

- Tutorials are left out, as on a website.
- A table cell can only contain text. A cell that spans others is shown as a single cell, with empty cells next to it.
- A book cannot play videos. It shows the poster of a video, and leads to the video on the website if there is one.
- If `dxd` runs as root, as in many containers, diagrams stay code. The browser that draws them would have to run without
  its sandbox.
- Only some readers show the dark variants of pictures. Kindle, for example, always shows the light ones.
