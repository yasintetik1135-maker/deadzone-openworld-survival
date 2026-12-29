#!/usr/bin/env python3
"""Helper CLI to inspect manifest packs and query CC0 APIs safely.

Reads optional API keys (SKETCHFAB_API_TOKEN, POLY_PIZZA_API_KEY) from environment
or local gitignored .env without ever printing token values.
Stages any downloaded files strictly inside gitignored _downloads/.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST_PATH = ROOT / "assets_manifest.json"
ENV_PATH = ROOT / ".env"
DOWNLOADS_DIR = ROOT / "_downloads"
USER_AGENT = "DeadzoneOpenWorldSurvival/0.0.1 (Godot4-AssetFetcher)"


def load_dotenv_if_present() -> None:
    if not ENV_PATH.exists():
        return
    for raw_line in ENV_PATH.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, val = line.split("=", 1)
        key = key.strip()
        val = val.strip().strip('"').strip("'")
        if key and key not in os.environ:
            os.environ[key] = val


def load_manifest() -> dict:
    return json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))


def cmd_list(phase: int | None) -> int:
    data = load_manifest()
    assets = data.get("assets", [])
    if phase is not None:
        assets = [a for a in assets if a.get("phase_target") == phase]

    if not assets:
        print("Eslesen varlik bulunamadi.")
        return 0

    header = f"{'ID':<34} {'PH':>2} {'STATUS':<12} {'TOKEN':<6} {'LICENSE':<22} SOURCE"
    print(header)
    print("-" * len(header))
    for a in assets:
        token_flag = "YES" if a.get("requires_api_token") else "no"
        print(
            f"{a['id']:<34} {str(a.get('phase_target', '-')):>2} "
            f"{a['status']:<12} {token_flag:<6} {a['license'][:22]:<22} {a['source_site']}"
        )
    print(f"\nToplam: {len(assets)} kayit. Indirme klasoru (gitignored): {DOWNLOADS_DIR}")
    return 0


def cmd_search_polyhaven(query: str) -> int:
    url = "https://api.polyhaven.com/assets?t=textures"
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            assets = json.loads(resp.read().decode("utf-8"))
    except urllib.error.URLError as exc:
        print(f"Poly Haven API hatasi: {exc}", file=sys.stderr)
        return 1

    q = query.lower()
    matches = []
    for asset_id, meta in assets.items():
        haystack = f"{asset_id} {meta.get('name', '')} {' '.join(meta.get('tags', []))}".lower()
        if q in haystack:
            matches.append((asset_id, meta.get("name", asset_id)))

    print(f"Poly Haven '{query}' sonuclari ({min(len(matches), 20)}/{len(matches)}):")
    for aid, name in matches[:20]:
        print(f"  - {aid}: {name} (https://polyhaven.com/a/{aid}) [CC0, 1K sec]")
    return 0


def cmd_search_sketchfab(query: str) -> int:
    token = os.environ.get("SKETCHFAB_API_TOKEN", "").strip()
    params = urllib.parse.urlencode({"type": "models", "downloadable": "true", "q": query})
    url = f"https://api.sketchfab.com/v3/search?{params}"
    headers = {"User-Agent": USER_AGENT}
    if token:
        headers["Authorization"] = f"Token {token}"
    else:
        print("Bilgi: SKETCHFAB_API_TOKEN tanimli degil; yalnizca genel arama yapiliyor (indirme icin token gerekir).")

    req = urllib.request.Request(url, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            payload = json.loads(resp.read().decode("utf-8"))
    except urllib.error.URLError as exc:
        print(f"Sketchfab API hatasi: {exc}", file=sys.stderr)
        return 1

    results = payload.get("results", [])
    print(f"Sketchfab '{query}' indirilebilir sonuclari ({len(results)}):")
    for item in results[:15]:
        uid = item.get("uid", "")
        name = item.get("name", "")
        lic = (item.get("license") or {}).get("label", "unknown")
        faces = item.get("faceCount", "?")
        print(f"  - [{uid}] {name} | lisans={lic} | faces={faces} | https://sketchfab.com/3d-models/{uid}")
    return 0


def main() -> int:
    load_dotenv_if_present()
    parser = argparse.ArgumentParser(description="Deadzone zero-budget asset manifest & API helper")
    parser.add_argument("--list", action="store_true", help="List manifest entries")
    parser.add_argument("--phase", type=int, default=None, help="Filter --list by phase_target")
    parser.add_argument("--search-polyhaven", metavar="QUERY", help="Search Poly Haven CC0 textures")
    parser.add_argument("--search-sketchfab", metavar="QUERY", help="Search downloadable Sketchfab models")
    args = parser.parse_args()

    if args.search_polyhaven:
        return cmd_search_polyhaven(args.search_polyhaven)
    if args.search_sketchfab:
        return cmd_search_sketchfab(args.search_sketchfab)
    return cmd_list(args.phase)


if __name__ == "__main__":
    sys.exit(main())
