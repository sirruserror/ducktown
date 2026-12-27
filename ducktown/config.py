from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

DEFAULT_CONFIG_NAMES = ["ducktown.json", "site.json", "config/Sitefile", "Sitefile", ".Site"]

DEFAULT_CONFIG: dict[str, Any] = {
    "title": "My Ducktown Site",
    "description": "",
    "base_url": "",
    "language": "en",
    "content_dir": "content",
    "output_dir": "public",
    "static_dir": "static",
    "template": None,
    "stylesheet": None,
    "script": None,
    "clean": True,
    "pretty_urls": False,
}


def strip_json_comments(text: str) -> str:
    # Remove // line comments and /* */ block comments (JSONC-style Sitefile).
    text = re.sub(r"//.*?(\n|$)", "\n", text)
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    return text


def _read_jsonish(path: Path) -> dict[str, Any]:
    raw = path.read_text(encoding="utf-8")
    try:
        data = json.loads(strip_json_comments(raw))
    except json.JSONDecodeError as exc:
        raise ValueError(f"Invalid config {path}: {exc}") from exc
    if not isinstance(data, dict):
        raise ValueError(f"Config must be a JSON object: {path}")
    return data


def _normalize_legacy(data: dict[str, Any], config_path: Path) -> dict[str, Any]:
    """Support the original Sitefile shape."""
    meta = data.get("metadata") or {}
    files = data.get("Files") or {}
    cfg = dict(DEFAULT_CONFIG)
    cfg["title"] = meta.get("Title") or cfg["title"]
    cfg["description"] = meta.get("Description") or ""
    cfg["stylesheet"] = meta.get("Stylesheet-file")
    cfg["script"] = meta.get("Script-file")
    # Legacy layout was build/marks + build/out relative to repo root.
    cfg["content_dir"] = "build/marks"
    cfg["output_dir"] = "build/out"
    cfg["static_dir"] = None
    cfg["legacy_files"] = files
    cfg["_legacy"] = True
    cfg["_config_path"] = str(config_path)
    return cfg


def load_config(root: Path, config_arg: str | None = None) -> dict[str, Any]:
    root = root.resolve()
    candidates: list[Path] = []
    if config_arg:
        candidates.append((root / config_arg).resolve())
    else:
        for name in DEFAULT_CONFIG_NAMES:
            candidates.append(root / name)

    config_path = next((p for p in candidates if p.is_file()), None)
    if config_path is None:
        # No config: use defaults (init/build can still work).
        cfg = dict(DEFAULT_CONFIG)
        cfg["_config_path"] = None
        cfg["_legacy"] = False
        cfg["_root"] = str(root)
        return cfg

    data = _read_jsonish(config_path)
    if "metadata" in data and "Files" in data:
        cfg = _normalize_legacy(data, config_path)
    else:
        cfg = dict(DEFAULT_CONFIG)
        cfg.update({k: v for k, v in data.items() if k in DEFAULT_CONFIG or k in {
            "title", "description", "base_url", "language", "content_dir",
            "output_dir", "static_dir", "template", "stylesheet", "script",
            "clean", "pretty_urls", "site_name", "author",
        }})
        # friendly aliases
        if "site_name" in data and "title" not in data:
            cfg["title"] = data["site_name"]
        cfg["_legacy"] = False
        cfg["_config_path"] = str(config_path)

    cfg["_root"] = str(root)
    return cfg


def resolve_path(root: Path, value: str | None) -> Path | None:
    if not value:
        return None
    p = Path(value)
    return p if p.is_absolute() else (root / p)
