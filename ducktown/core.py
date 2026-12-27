from __future__ import annotations

import shutil
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

from bs4 import BeautifulSoup

from .config import load_config, resolve_path
from .utils import (
    copy_tree,
    ensure_clean_dir,
    extract_title,
    page_href,
    parse_front_matter,
    pretty_url_path,
    render_markdown,
)


@dataclass
class Page:
    source: Path
    name: str
    title: str
    description: str
    content_html: str
    output_rel: str
    href: str
    draft: bool = False
    meta: dict[str, Any] = field(default_factory=dict)


class BuildError(RuntimeError):
    pass


def _load_template(root: Path, cfg: dict[str, Any]) -> str:
    tpl = resolve_path(root, cfg.get("template"))
    if tpl and tpl.is_file():
        return tpl.read_text(encoding="utf-8")
    # packaged default (works when installed)
    bundled = Path(__file__).resolve().parent / "templates" / "default.html"
    if bundled.is_file():
        return bundled.read_text(encoding="utf-8")
    # repo default
    repo = Path(__file__).resolve().parent.parent / "templates" / "default.html"
    if repo.is_file():
        return repo.read_text(encoding="utf-8")
    # legacy fallback
    legacy = root / "src" / "templates" / "template.html"
    if legacy.is_file():
        return legacy.read_text(encoding="utf-8")
    raise BuildError("No template found. Set `template` in config or add templates/default.html.")


def _discover_legacy_pages(root: Path, cfg: dict[str, Any]) -> list[tuple[str, Path, dict[str, Any]]]:
    files = cfg.get("legacy_files") or {}
    pages: list[tuple[str, Path, dict[str, Any]]] = []
    for name, rel in files.items():
        pages.append((name, (root / str(rel)).resolve(), {}))
    return pages


def _discover_content_pages(content_dir: Path) -> list[tuple[str, Path, dict[str, Any]]]:
    if not content_dir.exists():
        return []
    pages = []
    for path in sorted(content_dir.rglob("*")):
        if path.suffix.lower() not in {".md", ".markdown"}:
            continue
        name = path.stem
        pages.append((name, path, {}))
    # ensure index first
    pages.sort(key=lambda p: (0 if p[0].lower() == "index" else 1, p[0].lower()))
    return pages


def _read_page_source(name: str, source: Path, cfg: dict[str, Any]) -> Page:
    raw = source.read_text(encoding="utf-8")
    meta, body = parse_front_matter(raw)
    content_html = render_markdown(body)
    title = str(meta.get("title") or extract_title(content_html, name))
    description = str(meta.get("description") or cfg.get("description") or "")
    draft = bool(meta.get("draft", False))
    output_rel = pretty_url_path(name, bool(cfg.get("pretty_urls")))
    href = page_href(name, bool(cfg.get("pretty_urls")), str(cfg.get("base_url") or ""))
    return Page(
        source=source,
        name=name,
        title=title,
        description=description,
        content_html=content_html,
        output_rel=output_rel,
        href=href,
        draft=draft,
        meta=meta,
    )


def _apply_template(template: str, page: Page, cfg: dict[str, Any], pages: list[Page]) -> str:
    soup = BeautifulSoup(template, "html.parser")
    if soup.title:
        soup.title.string = page.title
    else:
        if soup.head:
            t = soup.new_tag("title")
            t.string = page.title
            soup.head.append(t)

    # meta description
    meta_desc = soup.find("meta", attrs={"name": "description"})
    if meta_desc:
        meta_desc["content"] = page.description
    elif soup.head:
        m = soup.new_tag("meta")
        m.attrs["name"] = "description"
        m.attrs["content"] = page.description
        soup.head.append(m)

    # html lang
    if soup.html and cfg.get("language"):
        soup.html["lang"] = str(cfg["language"])

    # stylesheet
    stylesheet = resolve_path(Path(cfg["_root"]), cfg.get("stylesheet"))
    if stylesheet and stylesheet.is_file():
        link = soup.find("link", attrs={"rel": "stylesheet"})
        if link:
            link["href"] = f"/{stylesheet.name}"
        elif soup.head:
            new_link = soup.new_tag("link", rel="stylesheet", href=f"/{stylesheet.name}")
            soup.head.append(new_link)

    # script
    script = resolve_path(Path(cfg["_root"]), cfg.get("script"))
    if script and script.is_file():
        existing = soup.find("script", attrs={"src": True})
        if existing:
            existing["src"] = f"/{script.name}"
        elif soup.body:
            s = soup.new_tag("script", src=f"/{script.name}")
            soup.body.append(s)

    # nav
    nav = soup.find(attrs={"data-ducktown-nav": True})
    if nav is not None:
        nav.clear()
        for p in pages:
            if p.draft:
                continue
            a = soup.new_tag("a", href=p.href)
            a.string = p.title
            if p.name == page.name:
                a["aria-current"] = "page"
            nav.append(a)

    # main content
    main = soup.find(attrs={"data-ducktown-content": True}) or soup.body
    if main is None:
        raise BuildError("Template has no <body> and no data-ducktown-content element.")
    content = BeautifulSoup(page.content_html, "html.parser")
    # Replace marker children, not the container itself.
    if main.get("data-ducktown-content") is not None:
        main.clear()
    main.append(content)

    # brand / site name
    for brand in soup.find_all(attrs={"data-ducktown-brand": True}):
        brand.string = str(cfg.get("title") or "Ducktown")

    return str(soup)


def _write_sitemap(out_dir: Path, pages: list[Page], base_url: str) -> None:
    if not base_url:
        return
    base = base_url.rstrip('/')
    urls = []
    for p in pages:
        if p.draft:
            continue
        loc = base + (p.href if p.href.startswith('/') else '/' + p.href)
        urls.append(f"  <url><loc>{loc}</loc></url>")
    xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" \
          "<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">\n" + \
          "\n".join(urls) + "\n</urlset>\n"
    (out_dir / "sitemap.xml").write_text(xml, encoding="utf-8")


def build_site(root: str | Path = ".", config_path: str | None = None, *, clean: bool | None = None) -> dict[str, Any]:
    root = Path(root).resolve()
    cfg = load_config(root, config_path)
    out_dir = resolve_path(root, str(cfg.get("output_dir") or "public"))
    if out_dir is None:
        raise BuildError("output_dir is not set")

    template = _load_template(root, cfg)

    # discover pages
    if cfg.get("_legacy"):
        discovered = _discover_legacy_pages(root, cfg)
        content_dir = resolve_path(root, cfg.get("content_dir"))
    else:
        content_dir = resolve_path(root, str(cfg.get("content_dir") or "content"))
        discovered = _discover_content_pages(content_dir) if content_dir else []

    if not discovered:
        raise BuildError(f"No markdown pages found. Looked in: {content_dir}")

    pages: list[Page] = []
    for name, source, _extra in discovered:
        if not source.is_file():
            raise BuildError(f"Markdown file not found: {source}")
        pages.append(_read_page_source(name, source, cfg))

    published = [p for p in pages if not p.draft]

    # clean / prepare output
    if clean is None:
        clean = bool(cfg.get("clean", True))
    if clean:
        ensure_clean_dir(out_dir)
    else:
        out_dir.mkdir(parents=True, exist_ok=True)

    # render pages
    for page in pages:
        if page.draft:
            continue
        html = _apply_template(template, page, cfg, published)
        dest = out_dir / page.output_rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(html, encoding="utf-8")

    # copy static assets
    static_dir = resolve_path(root, cfg.get("static_dir"))
    static_count = copy_tree(static_dir, out_dir) if static_dir else 0

    # copy stylesheet/script if they exist and are outside static dir
    for key in ("stylesheet", "script"):
        asset = resolve_path(root, cfg.get(key))
        if not asset or not asset.is_file():
            continue
        target = out_dir / asset.name
        if not target.exists():
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(asset, target)

    _write_sitemap(out_dir, published, str(cfg.get("base_url") or ""))

    return {
        "root": str(root),
        "output": str(out_dir),
        "pages": len(published),
        "drafts": len(pages) - len(published),
        "static_files": static_count,
        "config": cfg.get("_config_path"),
    }
