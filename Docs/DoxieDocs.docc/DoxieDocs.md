# DoxieDocs

@Metadata {
   @TechnologyRoot
   @CustomMetadata(key: "layout", value: "home")
}

Shows live production Swift code in DocC articles, and turns them into a website.

## Overview

`dxd` is a command line tool for documentation that you write with DocC. It does two things, and you can use either one
without the other:

- **Code in articles.** An article names a function, and shows it as it is in your sources right now. If the function is gone,
  the build fails. This also works in Xcode. Start with <doc:ShowingCode>.
- **A website.** One configuration file describes a site with full-text search, diagrams, and your own look. Start with
  <doc:BuildingAWebsite>.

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

### More

- <doc:Installing>
- <doc:Limits>
