# Downtown

A tiny Python static site generator. Write Markdown, run `downtown build`, get a website.

## Features

- **Markdown → HTML** with fenced code, tables, and table-of-contents support
- **Front matter** (`title`, `description`, `draft`, `date`, `tags`)
- **Simple CLI**: `init`, `build`, `serve`, `new`, `clean`
- **Local dev server** with `--watch` rebuilds
- **Static assets** copied from `static/`
- **Sitemap** generation when `base_url` is set
- **Clean templates** (bring your own, or use the built-in default)
- **Pretty URLs** (`/about/` instead of `/about.html`) optional
- **Legacy Sitefile support** for existing Downtown projects

## Install

```bash
git clone https://github.com/sirruserror/downtown.git
cd downtown
pip install -e .
```

Or just install the dependencies and run it as a module:

```bash
pip install -r requirements.txt
python -m downtown --help
```

## Quick start

```bash
downtown init my-site
cd my-site
downtown serve --watch
```

Then open http://127.0.0.1:8000.

## CLI

```text
downtown init [path]            Scaffold a new site
downtown new "Page title"       Create a new Markdown page in content/
downtown build                  Build the site into the output directory
downtown serve [--watch]        Build, serve locally, and optionally watch for changes
downtown clean                  Remove the output directory

Options:
  --root ROOT                   Project root (default: .)
  --config CONFIG               Config file (default: auto-detect)
  --version                     Show version
```

## Project layout

```text
my-site/
  downtown.json      # site config
  content/           # Markdown pages
    index.md
    about.md
  static/            # files copied as-is (images, css, js, favicon)
  templates/
    default.html     # HTML template
  public/            # build output (generated)
```

## Config (`downtown.json`)

```json
{
  "title": "My Downtown Site",
  "description": "A small site built with Downtown.",
  "base_url": "https://example.com",
  "content_dir": "content",
  "output_dir": "public",
  "static_dir": "static",
  "template": "templates/default.html",
  "clean": true,
  "pretty_urls": false
}
```

## Page front matter

```md
---
title: About
description: About this site.
draft: false
---

# About

Hello.
```

Set `draft: true` to skip a page during build.

## Templates

Templates are plain HTML. Downtown uses these hooks:

- `data-downtown-content` — where page content is rendered
- `data-downtown-nav` — filled with links to built pages
- `data-downtown-brand` — replaced with the site title

See `templates/default.html` for a working example.

## Legacy Sitefile projects

Downtown 0.2 still builds the original `config/Sitefile` layout:

```json
{
  "metadata": { "Title": "...", "Description": "...", "Stylesheet-file": "...", "Script-file": "..." },
  "Files": { "Index": "build/marks/index.md" }
}
```

## License

BSD-3-Clause. See [LICENSE](LICENSE).
