# Change the Look

Choose colors, add your logo, and replace parts of the pages.

## Colors and fonts

```yaml
theme:
  accent: "#7c3aed"          # the color of links
  custom_dir: theme          # your own templates and files
extra_css: [theme/extra.css] # loaded after the built-in style sheet
```

The built-in [style sheet](https://github.com/mitch-lang/doxie-docs/blob/main/Sources/DoxieDocsSite/Resources/doxiedocs.css)
begins with variables for colors and fonts, which `extra_css` can change:

```css
:root {
  --font: "Inter", system-ui, sans-serif;
  --background: light-dark(#fffdf8, #1a1916);
}
```

## Your own files

Files in `custom_dir` are copied to the site, such as a logo, fonts, or `CNAME`. They replace generated files of the same name.
Hidden files and symbolic links are not copied, and a template cannot be a symbolic link.

Files that end in `.mustache` are templates, and replace the
[built-in ones](https://github.com/mitch-lang/doxie-docs/tree/main/Sources/DoxieDocsSite/Resources) of the same name:

| Template | |
|---|---|
| `footer`, `head` | Empty. Yours add a footer, or tags such as `<link rel="icon" …>` |
| `header` | The bar at the top |
| `article`, `symbol`, `landing`, `not-found` | The kinds of pages |
| `base` | The frame around all of them |

Any other name is a new layout, see <doc:WritingTemplates>.

The pages are marked as English. For another language, change `lang` in your own `base.mustache`.
