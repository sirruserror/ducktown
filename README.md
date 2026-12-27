# Ducktown

A tiny static site generator written in Zig. Markdown in, website out — with a JS/TS asset pipeline and custom Markdown syntax for extra features.

Live site: <https://sirruserror.github.io/ducktown/>

## Requirements

- **Zig 0.17.1** to build from source.
- **Bun** only if you configure `"js.entries"` to bundle TypeScript/JavaScript assets. Everything else has no runtime dependency.

## Build

```bash
git clone https://github.com/sirruserror/ducktown.git
cd ducktown
zig build -Doptimize=ReleaseFast
./zig-out/bin/ducktown --help
```

Optionally install it on your `PATH`:

```bash
install -m 755 zig-out/bin/ducktown ~/.local/bin/ducktown
```

## Quick start

```bash
ducktown init my-site
cd my-site
ducktown build
ducktown serve --watch
```

`serve` binds to `127.0.0.1:8000` by default and rebuilds on request after content, template, static, JS entry, or config changes.

## CLI

```text
ducktown init [path] [--force]     Scaffold config, pages, template, static dir
ducktown new <title> [--force]     Create a Markdown page in content/
ducktown build                     Build the site into the output directory
ducktown serve [--watch]           Build, serve locally, and optionally watch for changes
ducktown clean                     Remove the output directory
ducktown version | help

Global options:
  --root PATH      Project root (default: .)
  --config FILE    Config file (default: auto-detect)
  --host HOST      Serve host (default: 127.0.0.1)
  --port PORT      Serve port (default: 8000)
```

## Project layout

```text
my-site/
  ducktown.json      # site config
  content/           # Markdown pages
    index.md
    about.md
  templates/
    default.html     # HTML template with Ducktown hooks
  static/            # copied to the root of public/
  src/               # optional TS/JS entries
  public/            # build output (generated)
```

## Config (`ducktown.json`)

```json
{
  "title": "My Ducktown Site",
  "description": "A small site built with Ducktown.",
  "base_url": "https://example.com",
  "language": "en",
  "content_dir": "content",
  "output_dir": "public",
  "static_dir": "static",
  "template": "templates/default.html",
  "stylesheet": null,
  "script": null,
  "clean": true,
  "pretty_urls": false,
  "highlight": true,
  "js": {
    "entries": ["src/app.ts", "src/widget.tsx"],
    "outdir": "assets",
    "minify": true,
    "sourcemap": false,
    "target": "browser",
    "format": "esm"
  }
}
```

- `pretty_urls: true` writes `about/index.html` and links `/about/`.
- `base_url` enables `sitemap.xml` and absolute links.
- `highlight` defaults to `true` for JS/TS-family code blocks.
- Auto-detected config names: `ducktown.json`, `site.json`, `config/Sitefile`, `Sitefile`, `.Site`. JSON comments are allowed.

## JS / TS support

Set `js.entries` and Ducktown runs `bun build` for each entry:

```json
{
  "js": {
    "entries": ["src/app.ts", "src/widget.tsx"],
    "outdir": "assets",
    "minify": true,
    "sourcemap": true
  }
}
```

- Entry types: `.js`, `.mjs`, `.cjs`, `.jsx`, `.ts`, `.mts`, `.cts`, `.tsx`, `.json`.
- Bun resolves relative imports, JSON imports, JSX/TSX, and TS syntax, then writes `.js` (and optional `.js.map` / `.css`) into `public/<outdir>/`.
- `target`: `browser` (default), `bun`, `node`; `format`: `esm` (default), `cjs`, `iife`.
- Requires `bun` on `PATH`. Build fails with Bun's error output if bundling fails.

Code fences and `:::code` includes for `js`, `javascript`, `jsx`, `ts`, `typescript`, `tsx`, `mjs`, `cjs`, `mts`, `cts`, `json`, `jsonc`, `json5` are syntax-highlighted by Ducktown itself.

## Custom Markdown syntax

Standard Markdown supported: headings (with auto IDs or `{#id}`), paragraphs, emphasis, strong, inline code, links, images, lists, task lists, blockquotes, tables, horizontal rules, fenced code, and raw HTML blocks.

Ducktown adds:

### Callouts and details

```md
:::note Read this
Callout bodies render normal **Markdown**.
:::

:::warning Careful
...
:::

:::details More info
...
:::
```

Types: `note`, `tip`, `warning`, `danger`, `caution`, `info`, `details`. Add a title after the type (`:::note Read this`) or with `title="..."`.

### Code includes

```md
:::code file="src/app.ts" lang="ts" title="app.ts" lines="1-20"
:::
```

Reads the file relative to the project root, optionally slices line numbers, and highlights it. `lang` is inferred from the extension when omitted. Fenced code blocks accept an optional `title="..."` too.

### Variables

```md
{{site.title}}, {{site.description}}, {{title}}, {{date}}, {{tags}}
```

Page front matter keys win for bare names; `site.*` and `page.*` namespaces are explicit. Unknown variables stay literal. Variables are not expanded inside code spans or code blocks.

### Table of contents and highlights

- Put `[[toc]]` on its own line to render a table of contents from page headings.
- `==highlighted==` renders `<mark>`.
- `## Heading {#custom-id}` sets an explicit heading ID.

## Templates

Templates are plain HTML. Ducktown fills three data attributes:

- `data-ducktown-content` — rendered page content
- `data-ducktown-nav` — links to every published page (with `aria-current="page"`)
- `data-ducktown-brand` — site title

Ducktown also updates `<title>`, `<meta name="description">`, and optional stylesheet/script links from config. The built-in default template styles callouts, code highlighting, tables, and TOCs.

## Legacy Sitefile projects

Original `config/Sitefile` projects still build. Ducktown reads `metadata` + `Files`, uses `build/marks` as content and `build/out` as output, and copies configured stylesheet/script assets.

## Tests

```bash
zig build test
```

## License

BSD-3-Clause. See [LICENSE](LICENSE).
