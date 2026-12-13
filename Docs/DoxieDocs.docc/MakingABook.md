# Make a Book

Turn the articles into an EPUB or a PDF.

## Write the Markdown

The documentation that `doxie.yml` lists can also become a book. This writes `book/book.md`, with the pictures that it shows:

```bash
dxd book
```

Each article is a chapter, in the order of the topic groups. DocC puts articles that no group lists into a group of their
own. The title of an article becomes a heading of level 1, and the headings inside keep their levels.

`--symbols` makes chapters of the pages of symbols too. Without it, a link to a symbol leads to its page on the website, if
`site_url` says where the website is, and is plain text otherwise. `--strict` makes any warning fail the build, and a failed
build leaves the previous book in place.

## Make an EPUB or a PDF

[Pandoc](https://pandoc.org) turns the Markdown into an EPUB, and with [Typst](https://typst.app) into a PDF. On a Mac, Homebrew
installs both with `brew install pandoc typst`. Then:

```bash
dxd book --epub --pdf
```

This writes `book.epub` and `book.pdf` next to `book.md`. Both start with a table of contents. To choose other options, or
another format, run Pandoc yourself in the `book` directory, and write the result outside it, as `dxd book` replaces only
a directory with nothing but what it wrote:

```bash
pandoc book.md --toc --lua-filter=book.lua --output ../book.docx
```

The filter `book.lua` puts in what Pandoc's Markdown cannot say: the number of a list inside a list item, which it always
starts at 1, and spaces at the ends of code. For a PDF, it also writes languages of code that Typst cannot read, such as
`c++` and `c#`, as `cpp` and `csharp`.

## Light and dark

A reader in dark mode sees the dark variant of a picture, such as `diagram~dark.png` next to `diagram.png` in the catalog.
This works in readers that support `prefers-color-scheme` in their style sheets, such as Apple Books. Other readers, and the
PDF, show the light variant.

## Diagrams

A Mermaid diagram becomes a picture in a light and a dark variant. This needs `mmdc` from Mermaid's
[command-line tool](https://github.com/mermaid-js/mermaid-cli). If that is not installed, `dxd` gets version 12.2.0 through
`npx`, which comes with [Node.js](https://nodejs.org), and downloads a browser the first time. Without either, diagrams stay
code, with a warning.

## Describe the book

All settings are optional:

```yaml
book:
  title: The Acme Book       # instead of 'site_name'
  author: Jane Doe
  cover: Docs/cover.png      # the cover of the EPUB
```
