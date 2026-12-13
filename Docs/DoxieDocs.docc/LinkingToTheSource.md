# Link to the Source

Lead readers from each snippet to the exact lines in your repository.

## Overview

Each snippet gets a link to its lines in the checked-out commit if `origin` is on github.com. The link works once that commit is
pushed. A file that differs from the commit gets no link, because the line numbers could be wrong.

## Use another host

Pass the URL of a line range, or write it as `link_format` in `doxie.yml`. The package plugin accepts the same options as the
tool.

```bash
dxd --link-format 'https://gitlab.com/acme/kit/-/blob/{commit}/{path}#L{first}-{last}'
```

Pass `--no-links` to leave links out.
