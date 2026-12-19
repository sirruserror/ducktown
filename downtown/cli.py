from __future__ import annotations

import argparse
import http.server
import os
import shutil
import sys
import threading
import time
from pathlib import Path

from . import __version__
from .config import load_config, resolve_path
from .core import BuildError, build_site


def _cmd_init(args: argparse.Namespace) -> int:
    target = Path(args.path).resolve()
    if target.exists() and any(target.iterdir()) and not args.force:
        print(f"[X] {target} is not empty. Use --force to scaffold anyway.", file=sys.stderr)
        return 1
    (target / "content").mkdir(parents=True, exist_ok=True)
    (target / "static").mkdir(parents=True, exist_ok=True)
    (target / "templates").mkdir(parents=True, exist_ok=True)

    config = target / "downtown.json"
    if not config.exists() or args.force:
        config.write_text(
            '{\n'
            '  "title": "My Downtown Site",\n'
            '  "description": "A small site built with Downtown.",\n'
            '  "base_url": "",\n'
            '  "content_dir": "content",\n'
            '  "output_dir": "public",\n'
            '  "static_dir": "static",\n'
            '  "template": "templates/default.html",\n'
            '  "clean": true,\n'
            '  "pretty_urls": false\n'
            '}\n',
            encoding="utf-8",
        )

    index = target / "content" / "index.md"
    if not index.exists() or args.force:
        index.write_text(
            "---\n"
            "title: Home\n"
            "description: Welcome to my Downtown site.\n"
            "---\n\n"
            "# Hello from Downtown\n\n"
            "This site is built with **Downtown**, a tiny Python static site generator.\n\n"
            "- Edit `content/index.md`\n"
            "- Run `downtown build`\n"
            "- Run `downtown serve` for local preview\n",
            encoding="utf-8",
        )

    about = target / "content" / "about.md"
    if not about.exists() or args.force:
        about.write_text(
            "---\n"
            "title: About\n"
            "description: About this site.\n"
            "---\n\n"
            "# About\n\n"
            "Write something here.\n",
            encoding="utf-8",
        )

    tpl = target / "templates" / "default.html"
    if not tpl.exists() or args.force:
        bundled = Path(__file__).resolve().parent / "templates" / "default.html"
        repo = Path(__file__).resolve().parent.parent / "templates" / "default.html"
        src = bundled if bundled.is_file() else repo
        if src.is_file():
            shutil.copy2(src, tpl)

    gitignore = target / ".gitignore"
    if not gitignore.exists():
        gitignore.write_text("public/\n__pycache__/\n*.pyc\n", encoding="utf-8")

    print(f"[*] Initialized Downtown site in {target}")
    print("    next: cd into the folder, then run `downtown build` or `downtown serve`")
    return 0


def _cmd_build(args: argparse.Namespace) -> int:
    result = build_site(args.root, args.config)
    print(f"[*] Built {result['pages']} page(s) -> {result['output']}")
    if result["drafts"]:
        print(f"    skipped drafts: {result['drafts']}")
    if result["static_files"]:
        print(f"    copied static files: {result['static_files']}")
    if result["config"]:
        print(f"    config: {result['config']}")
    return 0


def _cmd_clean(args: argparse.Namespace) -> int:
    root = Path(args.root).resolve()
    cfg = load_config(root, args.config)
    out_dir = resolve_path(root, str(cfg.get("output_dir") or "public"))
    if out_dir and out_dir.exists():
        shutil.rmtree(out_dir)
        print(f"[*] Removed {out_dir}")
    else:
        print("[*] Nothing to clean")
    return 0


def _cmd_new(args: argparse.Namespace) -> int:
    root = Path(args.root).resolve()
    cfg = load_config(root, args.config)
    content_dir = resolve_path(root, str(cfg.get("content_dir") or "content"))
    assert content_dir is not None
    content_dir.mkdir(parents=True, exist_ok=True)
    name = args.name
    slug = "".join(c.lower() if c.isalnum() else "-" for c in name).strip("-")
    slug = "-".join(filter(None, slug.split("-"))) or "new-page"
    path = content_dir / f"{slug}.md"
    if path.exists() and not args.force:
        print(f"[X] {path} already exists (use --force to overwrite)", file=sys.stderr)
        return 1
    title = name.strip() or slug.replace("-", " ").title()
    path.write_text(
        "---\n"
        f"title: {title}\n"
        f"description: \n"
        "draft: false\n"
        "---\n\n"
        f"# {title}\n\n"
        "Write here.\n",
        encoding="utf-8",
    )
    print(f"[*] Created {path}")
    return 0


def _serve_once(out_dir: Path, host: str, port: int) -> http.server.ThreadingHTTPServer:
    handler = lambda *a, **kw: http.server.SimpleHTTPRequestHandler(*a, directory=str(out_dir), **kw)
    server = http.server.ThreadingHTTPServer((host, port), handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


def _snapshot(root: Path, cfg: dict) -> dict[str, float]:
    watch: dict[str, float] = {}
    for key in ("content_dir", "static_dir", "template"):
        val = cfg.get(key)
        if not val:
            continue
        path = resolve_path(root, str(val))
        if path is None:
            continue
        if path.is_file():
            watch[str(path)] = path.stat().st_mtime
        elif path.is_dir():
            for f in path.rglob("*"):
                if f.is_file():
                    watch[str(f)] = f.stat().st_mtime
    # also watch config
    cfg_path = cfg.get("_config_path")
    if cfg_path and Path(cfg_path).exists():
        watch[cfg_path] = Path(cfg_path).stat().st_mtime
    return watch


def _cmd_serve(args: argparse.Namespace) -> int:
    # initial build
    result = build_site(args.root, args.config)
    out_dir = Path(result["output"])
    host = args.host
    port = args.port
    server = _serve_once(out_dir, host, port)
    print(f"[*] Serving {out_dir} at http://{host}:{port}")
    print("    press Ctrl+C to stop")
    if not args.watch:
        try:
            while True:
                time.sleep(1)
        except KeyboardInterrupt:
            print("\n[*] Stopped")
        finally:
            server.shutdown()
        return 0

    print("[*] Watching for changes...")
    root = Path(args.root).resolve()
    cfg = load_config(root, args.config)
    snap = _snapshot(root, cfg)
    try:
        while True:
            time.sleep(0.8)
            new_cfg = load_config(root, args.config)
            new_snap = _snapshot(root, new_cfg)
            if new_snap != snap:
                try:
                    result = build_site(args.root, args.config)
                    snap = new_snap
                    print(f"[*] Rebuilt {result['pages']} page(s)")
                except Exception as exc:
                    print(f"[X] Rebuild failed: {exc}", file=sys.stderr)
                    snap = new_snap
    except KeyboardInterrupt:
        print("\n[*] Stopped")
    finally:
        server.shutdown()
    return 0


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog="downtown", description="Downtown ? a tiny Python static site generator.")
    p.add_argument("--version", action="version", version=f"downtown {__version__}")
    p.add_argument("--root", default=".", help="Project root (default: .)")
    p.add_argument("--config", help="Config file path (default: auto-detect)")

    sub = p.add_subparsers(dest="command", required=True)

    b = sub.add_parser("build", help="Build the site")
    b.add_argument("--config", default=argparse.SUPPRESS, help="Config file path")
    b.set_defaults(func=_cmd_build)

    s = sub.add_parser("serve", help="Build and serve locally")
    s.add_argument("--host", default="127.0.0.1")
    s.add_argument("--port", type=int, default=8000)
    s.add_argument("--watch", action="store_true", help="Rebuild when source files change")
    s.add_argument("--config", default=argparse.SUPPRESS, help="Config file path")
    s.set_defaults(func=_cmd_serve)

    c = sub.add_parser("clean", help="Remove the output directory")
    c.add_argument("--config", default=argparse.SUPPRESS, help="Config file path")
    c.set_defaults(func=_cmd_clean)

    i = sub.add_parser("init", help="Scaffold a new Downtown site")
    i.add_argument("path", nargs="?", default=".")
    i.add_argument("--force", action="store_true")
    i.set_defaults(func=_cmd_init)

    n = sub.add_parser("new", help="Create a new markdown page")
    n.add_argument("name", help="Page title/name (used for filename)")
    n.add_argument("--force", action="store_true")
    n.add_argument("--config", default=argparse.SUPPRESS, help="Config file path")
    n.set_defaults(func=_cmd_new)

    return p


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return int(args.func(args))
    except BuildError as exc:
        print(f"[X] {exc}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("\n[*] Stopped")
        return 130
