# Publish on GitHub Pages

Let GitHub build and publish the site whenever you push a change.

## Set it up

1. In the settings of the repository, under Pages, choose "GitHub Actions" as the source.
2. Run `dxd init`. In a repository on GitHub, it also writes the workflow below. If you already have a `doxie.yml`, add the
   workflow yourself, as `.github/workflows/documentation.yml`.
3. Commit what `dxd init` wrote, and the documentation that `doxie.yml` names, and push.

The workflow publishes the site whenever you push to the branch that it names. `dxd init` names the first branch of
`origin`, and tells you which one it is.

```yaml
name: Documentation
on:
  push:
    branches: ["main"]
  workflow_dispatch:
permissions:
  contents: read
  pages: write
  id-token: write
concurrency:
  group: pages
jobs:
  deploy:
    runs-on: macos-latest
    environment:
      name: github-pages
      url: ${{ steps.deployment.outputs.page_url }}
    steps:
      - uses: actions/checkout@v7
      - uses: mitch-lang/doxie-docs@0.2.0
      - id: deployment
        uses: actions/deploy-pages@v5
```

The address comes from the settings of the repository, so a custom domain works without changing `doxie.yml`.

## Change what it does

```yaml
      - uses: mitch-lang/doxie-docs@0.2.0
        with:
          config: Docs/doxie.yml
          strict: true
```

| Setting | |
|---|---|
| `config` | The configuration file, if it is not `doxie.yml` at the top of the repository |
| `strict` | With `true`, a warning such as a broken link fails the build |

If `doxie.yml` lists only catalogs and archives, `dxd init` writes `runs-on: ubuntu-latest` instead, because nothing
has to compile. Linux costs less in a private repository, and works for a `target` as well if your code builds on Linux.

With a version number, the action downloads `dxd`. With a branch or a commit, or on a Linux older than Ubuntu 24.04, it
compiles `dxd` first, which takes a few minutes.

## Publish elsewhere

`dxd build` writes plain files, which any host can serve. Pass the address if it is not the one in `doxie.yml`:

```bash
dxd build --strict --site-url https://docs.example.org
```
