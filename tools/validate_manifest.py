#!/usr/bin/env python3
"""Validate assets_manifest.json, CREDITS.md, textures <=1K, and export_presets.cfg for CI."""

from __future__ import annotations

import json
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST_PATH = ROOT / "assets_manifest.json"
CREDITS_PATH = ROOT / "CREDITS.md"
EXPORT_PRESETS_PATH = ROOT / "export_presets.cfg"
ASSETS_DIR = ROOT / "assets"

REQUIRED_TOP_KEYS = {
    "schema_version",
    "project",
    "budget_tl",
    "hardware_profile",
    "license_policy",
    "excluded_sources",
    "assets",
}

REQUIRED_ASSET_KEYS = {
    "id",
    "name",
    "category",
    "role",
    "source_site",
    "url",
    "license",
    "attribution_required",
    "credits_ref",
    "format",
    "triangle_count",
    "triangle_budget",
    "max_texture_size",
    "rig_family",
    "instancing_strategy",
    "local_path",
    "status",
    "placeholder_primitive",
    "replacement_plan",
    "requires_api_token",
    "token_env_var",
    "phase_target",
}

VALID_STATUSES = {"placeholder", "downloaded", "ready", "integrated"}
VALID_RIG_FAMILIES = {
    "quaternius_humanoid",
    "kenney_humanoid",
    "mixamo_65_bone",
    "mint_lowpoly",
    "static_mesh",
    "pbr_texture",
    "none",
}
FORBIDDEN_LICENSE_TOKENS = ("paid", "pirated", "unknown", "proprietary", "unlicensed")
REAL_ASSET_EXTS = {".glb", ".gltf", ".png", ".jpg", ".jpeg", ".hdr"}


def fail(errors: list[str], msg: str) -> None:
    errors.append(msg)


def _res_to_path(res_path: str) -> Path:
    if res_path.startswith("res://"):
        return ROOT / res_path[len("res://") :]
    return ROOT / res_path


def validate_manifest(errors: list[str]) -> tuple[dict | None, Counter, Counter, int]:
    if not MANIFEST_PATH.exists():
        fail(errors, f"Missing {MANIFEST_PATH}")
        return None, Counter(), Counter(), 0

    try:
        data = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        fail(errors, f"Invalid JSON in assets_manifest.json: {exc}")
        return None, Counter(), Counter(), 0

    missing_top = REQUIRED_TOP_KEYS - set(data.keys())
    if missing_top:
        fail(errors, f"Missing top-level manifest keys: {sorted(missing_top)}")

    if data.get("budget_tl") != 0:
        fail(errors, f"budget_tl must be 0, got {data.get('budget_tl')!r}")

    hw = data.get("hardware_profile", {})
    if hw.get("max_texture_size", 9999) > 1024:
        fail(errors, f"hardware_profile.max_texture_size exceeds 1024: {hw.get('max_texture_size')}")

    assets = data.get("assets")
    if not isinstance(assets, list) or not assets:
        fail(errors, "'assets' must be a non-empty list")
        return data, Counter(), Counter(), 0

    credits_text = CREDITS_PATH.read_text(encoding="utf-8") if CREDITS_PATH.exists() else ""
    if not CREDITS_PATH.exists():
        fail(errors, f"Missing {CREDITS_PATH}")

    seen_ids: set[str] = set()
    by_category: Counter = Counter()
    by_status: Counter = Counter()
    cc_by_required = 0

    allowed_licenses = set(data.get("license_policy", {}).get("allowed", []))

    for idx, entry in enumerate(assets):
        if not isinstance(entry, dict):
            fail(errors, f"Asset at index {idx} is not an object")
            continue

        aid = entry.get("id", f"<index:{idx}>")
        missing = REQUIRED_ASSET_KEYS - set(entry.keys())
        if missing:
            fail(errors, f"Asset '{aid}' missing keys: {sorted(missing)}")

        if aid in seen_ids:
            fail(errors, f"Duplicate asset id: '{aid}'")
        seen_ids.add(aid)

        name_lower = str(entry.get("name", "")).lower()
        site_lower = str(entry.get("source_site", "")).lower()
        if "megascans" in name_lower or "quixel" in name_lower or "megascans" in site_lower:
            fail(errors, f"Excluded source Quixel Megascans must not appear in assets: '{aid}'")

        status = entry.get("status")
        if status not in VALID_STATUSES:
            fail(errors, f"Asset '{aid}' invalid status: {status!r}")
        by_status[str(status)] += 1
        by_category[str(entry.get("category", "unknown"))] += 1

        max_tex = entry.get("max_texture_size")
        if not isinstance(max_tex, int) or max_tex < 0 or max_tex > 1024:
            fail(errors, f"Asset '{aid}' max_texture_size must be int in 0..1024, got {max_tex!r}")

        rig = entry.get("rig_family")
        if rig not in VALID_RIG_FAMILIES:
            fail(errors, f"Asset '{aid}' invalid rig_family: {rig!r}")

        lic = str(entry.get("license", ""))
        lic_lower = lic.lower()
        if allowed_licenses and lic not in allowed_licenses:
            fail(errors, f"Asset '{aid}' license not in license_policy.allowed: {lic!r}")
        for bad in FORBIDDEN_LICENSE_TOKENS:
            if bad in lic_lower:
                fail(errors, f"Asset '{aid}' has forbidden license keyword '{bad}': {lic!r}")

        attr_req = bool(entry.get("attribution_required", False))
        if "cc by" in lic_lower and "verify" not in lic_lower and not attr_req:
            fail(errors, f"Asset '{aid}' is CC BY but attribution_required is false")

        if attr_req:
            cc_by_required += 1
            ref = str(entry.get("credits_ref") or aid)
            if ref not in credits_text and str(entry.get("name", "")) not in credits_text:
                fail(errors, f"Asset '{aid}' requires attribution but '{ref}' not found in CREDITS.md")

        if status == "integrated":
            disk_path = _res_to_path(str(entry.get("local_path", "")))
            if not disk_path.exists():
                fail(errors, f"Integrated asset '{aid}' local_path does not exist: {disk_path}")
            elif disk_path.is_dir():
                real_files = [
                    p for p in disk_path.rglob("*")
                    if p.is_file() and p.suffix.lower() in REAL_ASSET_EXTS
                ]
                if not real_files:
                    fail(errors, f"Integrated asset '{aid}' directory has no real asset files: {disk_path}")
            elif disk_path.suffix.lower() not in REAL_ASSET_EXTS:
                fail(errors, f"Integrated asset '{aid}' unexpected extension: {disk_path}")

    return data, by_category, by_status, cc_by_required


def validate_texture_sizes(errors: list[str]) -> int:
    if not ASSETS_DIR.exists():
        return 0
    try:
        from PIL import Image
    except ImportError:
        return 0

    checked = 0
    for img_path in sorted(ASSETS_DIR.rglob("*")):
        if not img_path.is_file() or img_path.suffix.lower() not in {".png", ".jpg", ".jpeg"}:
            continue
        checked += 1
        try:
            with Image.open(img_path) as im:
                w, h = im.size
                if max(w, h) > 1024:
                    fail(errors, f"Texture exceeds 1K limit ({w}x{h}): {img_path.relative_to(ROOT)}")
        except Exception as exc:
            fail(errors, f"Failed to read texture {img_path.relative_to(ROOT)}: {exc}")
    return checked


def validate_export_presets(errors: list[str]) -> None:
    if not EXPORT_PRESETS_PATH.exists():
        fail(errors, f"Missing {EXPORT_PRESETS_PATH}")
        return

    text = EXPORT_PRESETS_PATH.read_text(encoding="utf-8")
    checks = [
        ("architectures/arm64-v8a=true", "export_presets.cfg must enable arm64-v8a"),
        ("package/signed=true", "export_presets.cfg must enable package/signed=true"),
        ('include_filter="*.json"', 'export_presets.cfg must include "*.json" so assets_manifest.json is packaged'),
        ("_raw_assets/*", "export_presets.cfg exclude_filter must include _raw_assets/*"),
    ]
    for needle, err_msg in checks:
        if needle not in text:
            fail(errors, err_msg)


def validate_no_godot46_scenes(errors: list[str]) -> None:
    for ext in ("*.tscn", "*.tres"):
        for f in ROOT.rglob(ext):
            if ".godot" in f.parts or "_downloads" in f.parts:
                continue
            head = f.read_text(encoding="utf-8", errors="ignore")[:120]
            if "Starter-Kit-City-Builder" in str(f) or "format=4" in head:
                fail(errors, f"Disallowed Godot 4.6 scene/resource detected: {f.relative_to(ROOT)}")


def main() -> int:
    errors: list[str] = []
    data, by_category, by_status, cc_by_required = validate_manifest(errors)
    tex_checked = validate_texture_sizes(errors)
    validate_export_presets(errors)
    validate_no_godot46_scenes(errors)

    if errors:
        print("VALIDATION FAILED:")
        for err in errors:
            print(f"  - {err}")
        return 1

    total = len(data["assets"]) if data else 0
    print(
        f"VALIDATION OK: {total} assets | budget_tl=0 | max_texture=1024px "
        f"(checked {tex_checked} images) | cc_by_required={cc_by_required}"
    )
    print("  By status:   " + ", ".join(f"{k}={v}" for k, v in sorted(by_status.items())))
    print("  By category: " + ", ".join(f"{k}={v}" for k, v in sorted(by_category.items())))
    print('  export_presets.cfg: arm64-v8a=true, signed=true, include_filter="*.json", _raw_assets/* excluded OK')
    return 0


if __name__ == "__main__":
    sys.exit(main())
