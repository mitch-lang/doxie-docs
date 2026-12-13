# Install dxd

Get the command line tool. A Swift package that only shows code in its articles does not need it.

## Download it

`dxd` is a single file, and needs no installation. This puts it into `~/.local/bin`, which has to be in your `PATH`:

```bash
mkdir -p ~/.local/bin
curl -fL https://github.com/mitch-lang/doxie-docs/releases/latest/download/dxd-macos.tar.gz | tar -xz -C ~/.local/bin
```

On Linux, the file is `dxd-linux-x86_64.tar.gz` or `dxd-linux-aarch64.tar.gz`. These need glibc 2.38 or later, as in
Ubuntu 24.04 and Debian 13.

`dxd` runs DocC, which comes with Xcode, or with Swift for Linux. Showing code needs the one from Swift 6.2.1 or later. The
search of a website also needs [Node.js](https://nodejs.org) or [Pagefind](https://pagefind.app). An EPUB or a PDF needs
other programs, which <doc:MakingABook> lists.

## Build it yourself

This takes a few minutes, because it compiles swift-syntax.

```bash
git clone https://github.com/mitch-lang/doxie-docs
cd doxie-docs
swift build -c release --product dxd
mkdir -p ~/.local/bin
cp .build/release/dxd ~/.local/bin/
```
