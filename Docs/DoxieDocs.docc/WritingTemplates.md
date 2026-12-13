# Write Templates

Give some pages a layout of their own.

## Choose a layout

An article chooses its layout, and can pass values to it:

```markdown
@Metadata {
   @CustomMetadata(key: "layout", value: "team")
   @CustomMetadata(key: "contact", value: "Anna")
}
```

```html
{{! theme/team.mustache }}
{{<base}}
{{$main}}
<article data-pagefind-body>
  {{{intro}}}
  <p>Contact: {{custom.contact}}</p>
  {{{content}}}
</article>
{{/main}}
{{/base}}
```

The templates use [Mustache](https://github.com/hummingbird-project/swift-mustache), where `{{…}}` is text and `{{{…}}}` is HTML.
`dxd` reports unknown names with the file and line.

## A page without a sidebar

`landing` is a built-in layout for a first page:

@Snippet(path: "Sources/DoxieDocsSite/Resources/landing.mustache")

## Values

| Values | |
|---|---|
| `title`, `description`, `image` | Of the page. `image` is the one from `@PageImage(purpose: card, …)` |
| `intro`, `content` | HTML: the title with the first paragraph, and the rest |
| `sidebar`, `breadcrumbs`, `toc` | HTML: the pages, the way to this one, and its headings |
| `custom` | The values of `@CustomMetadata`, such as `custom.contact` |
| `root` | The way to the top of the site. Write it in front of every path: `{{root}}logo.svg` |
| `site_name`, `site_url`, `path`, `layout` | The settings, the address below `site_url`, and the name of the layout |
