from __future__ import annotations

import re
import shutil
from pathlib import Path
from typing import Any

import markdown as md
from bs4 import BeautifulSoup


FRONT_MATTER_RE = re.compile(r"\A---\s*\n(.*?)\n---\s*\n?(.*)\Z", re.DOTALL)


def parse_front_matter(text: str) -> tuple[dict[str, Any], str]:
    """Parse a tiny YAML-like front matter block.

    Supports:
        ---
        title: Hello
        description: A page
        draft: true
        date: 2026-12-19
        tags: one, two
        ---
    """
    m = FRONT_MATTER_RE.match(text)
    if not m:
        return {}, text
    block, body = m.group(1), m.group(2)
    meta: dict[str, Any] = {}
    for line in block.splitlines():
        line = line.strip()
        if not line or line.startswith("#") or ":" not in line:
            continue
        key, value = line.split(":", 1)
        key = key.strip().lower().replace("-", "_")
        value = value.strip().strip('"').strip("'")
        if value.lower() in {"true", "yes"}:
            meta[key] = True
        elif value.lower() in {"false", "no"}:
            meta[key] = False
        elif "," in value and key in {"tags", "keywords"}:
            meta[key] = [v.strip() for v in value.split(",") if v.strip()]
        else:
            meta[key] = value
    return meta, body


def render_markdown(text: str) -> str:
    return md.markdown(
        text,
        extensions=["fenced_code", "tables", "toc", "attr_list", "md_in_html"],
        output_format="html5",
    )


def extract_title(html: str, fallback: str) -> str:
    soup = BeautifulSoup(html, "html.parser")
    h1 = soup.find(["h1", "h2"])
    if h1 and h1.get_text(strip=True):
        return h1.get_text(strip=True)
    return fallback


def slugify(name: str) -> str:
    s = name.strip().lower()
    s = re.sub(r"[^a-z0-9]+", "-", s).strip("-")
    return s or "page"


def ensure_clean_dir(path: Path) -> None:
    if path.exists():
        shutil.rmtree(path)
    path.mkdir(parents=True, exist_ok=True)


def copy_tree(src: Path, dst: Path) -> int:
    """Copy src contents into dst. Returns number of files copied."""
    if not src.exists() or not src.is_dir():
        return 0
    count = 0
    for item in src.rglob("*"):
        rel = item.relative_to(src)
        target = dst / rel
        if item.is_dir():
            target.mkdir(parents=True, exist_ok=True)
        else:
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(item, target)
            count += 1
    return count


def pretty_url_path(name: str, pretty_urls: bool) -> str:
    """Return output-relative URL/path for a page name (stem)."""
    stem = Path(name).stem
    if stem.lower() == "index":
        return "index.html"
    if pretty_urls:
        return f"{stem}/index.html"
    return f"{stem}.html"


def page_href(name: str, pretty_urls: bool, base_url: str = "") -> str:
    stem = Path(name).stem
    base = base_url.rstrip("/")
    if stem.lower() == "index":
        return f"{base}/" if base else "/"
    if pretty_urls:
        return f"{base}/{stem}/" if base else f"/{stem}/"
    return f"{base}/{stem}.html" if base else f"/{stem}.html"
