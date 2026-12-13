# DoxieDocs

@Metadata {
   @TechnologyRoot
   @CustomMetadata(key: "layout", value: "home")
}

Shows live production Swift code in DocC articles, and turns them into a website or a book.

## Overview

`dxd` is a command line tool for documentation that you write with DocC. It does these things, and you can use each one
without the others:

- **Code in articles.** An article names a function, and shows it as it is in your sources right now. If the function is gone,
  the build fails. This also works in Xcode. Start with <doc:ShowingCode>.
- **A website.** One configuration file describes a site with full-text search, diagrams, and your own look. Start with
  <doc:BuildingAWebsite>.
- **A book.** The same articles become an EPUB or a PDF. See <doc:MakingABook>.

This site is made with both. For example, this is the code that decides what an article can show of a declaration:

@Snippet(path: "DoxieDocsCore.Reference.Part")

## Topics

### Code in articles

- <doc:ShowingCode>
- <doc:UsingXcode>
- <doc:LinkingToTheSource>

### Websites

- <doc:BuildingAWebsite>
- <doc:PublishingOnGitHubPages>
- <doc:ChangingTheLook>
- <doc:WritingTemplates>

### Books

- <doc:MakingABook>

### More

- <doc:Installing>
- <doc:Limits>
