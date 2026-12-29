#!/usr/bin/env python3
"""Helper CLI to inspect manifest packs, query CC0 APIs, and fetch Phase 1 CC0 assets.

Reads optional API keys (SKETCHFAB_API_TOKEN, POLY_PIZZA_API_KEY) from environment
or local gitignored .env without ever printing token values.
Stages temporary zip archives strictly inside gitignored _downloads/.
"""

from __future__ import annotations

import argparse
import io
import json
import os
import shutil
import struct
import sys
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST_PATH = ROOT / "assets_manifest.json"
ENV_PATH = ROOT / ".env"
DOWNLOADS_DIR = ROOT / "_downloads"
USER_AGENT = "DeadzoneOpenWorldSurvival/0.1.0 (Godot4-AssetFetcher)"
MAX_TEXTURE_SIZE = 1024

GLB_MAGIC = 0x46546C67  # b'glTF'
GLB_CHUNK_JSON = 0x4E4F534A  # b'JSON'
GLB_CHUNK_BIN = 0x004E4942  # b'BIN\x00'

COMPONENT_SIZES = {
    5120: 1,  # BYTE
    5121: 1,  # UNSIGNED_BYTE
    5122: 2,  # SHORT
    5123: 2,  # UNSIGNED_SHORT
    5125: 4,  # UNSIGNED_INT
    5126: 4,  # FLOAT
}
TYPE_COUNTS = {
    "SCALAR": 1,
    "VEC2": 2,
    "VEC3": 3,
    "VEC4": 4,
    "MAT2": 4,
    "MAT3": 9,
    "MAT4": 16,
}

KENNEY_DOWNLOAD_IDS = {
    "nature_kit": ("6173736574732f6e61747572652d6b6974", "https://kenney.nl/assets/nature-kit"),
    "survival_kit": ("6173736574732f737572766976616c2d6b6974", "https://kenney.nl/assets/survival-kit"),
    "mini_characters": ("6173736574732f6d696e692d63686172616374657273", "https://kenney.nl/assets/mini-characters-1"),
}

MINT_DIRECT_ASSETS = [
    (
        "commercial_airliner.glb",
        ROOT / "assets/models/pois/commercial_airliner.glb",
        [
            "https://mint.gg/free-3d-models/download/commercial-passenger-airliner.glb",
        ],
    ),
    (
        "mint_rustic_axe.glb",
        ROOT / "assets/models/weapons_loot/mint_rustic_axe.glb",
        [
            "https://mint.gg/free-3d-models/download/rustic-wood-axe.glb",
        ],
    ),
    (
        "mint_flashlight.glb",
        ROOT / "assets/models/weapons_loot/mint_flashlight.glb",
        [
            "https://mint.gg/examples/library-imports/yellow-6v-torch.glb",
            "https://mint.gg/free-3d-models/download/yellow-6v-torch.glb",
        ],
    ),
]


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


def http_get_bytes(url: str, referer: str | None = None, timeout: int = 60) -> bytes:
    headers = {"User-Agent": USER_AGENT}
    if referer:
        headers["Referer"] = referer
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read()


def downscale_image_file(img_path: Path, max_tex: int = MAX_TEXTURE_SIZE) -> tuple[int, int]:
    from PIL import Image

    with Image.open(img_path) as im:
        w, h = im.size
        if max(w, h) <= max_tex:
            return w, h
        scale = max_tex / float(max(w, h))
        new_w = max(1, int(round(w * scale)))
        new_h = max(1, int(round(h * scale)))
        resized = im.resize((new_w, new_h), Image.Resampling.LANCZOS)
        ext = img_path.suffix.lower()
        if ext in (".jpg", ".jpeg"):
            if resized.mode not in ("RGB", "L"):
                resized = resized.convert("RGB")
            resized.save(img_path, format="JPEG", quality=85, optimize=True)
        else:
            resized.save(img_path, format="PNG", optimize=True)
        print(f"    [downscale] {img_path.name}: {w}x{h} -> {new_w}x{new_h}")
        return new_w, new_h


def _read_glb(glb_path: Path) -> tuple[dict, bytearray]:
    raw = glb_path.read_bytes()
    if len(raw) < 20:
        raise ValueError(f"File too small to be valid GLB: {glb_path}")
    magic, version, total_len = struct.unpack_from("<III", raw, 0)
    if magic != GLB_MAGIC or version != 2:
        raise ValueError(f"Invalid GLB header (magic={hex(magic)}, version={version}): {glb_path}")
    offset = 12
    gltf_json: dict | None = None
    bin_chunk = bytearray()
    while offset + 8 <= min(len(raw), total_len):
        chunk_len, chunk_type = struct.unpack_from("<II", raw, offset)
        offset += 8
        chunk_data = raw[offset : offset + chunk_len]
        offset += chunk_len
        if chunk_type == GLB_CHUNK_JSON:
            gltf_json = json.loads(chunk_data.decode("utf-8").rstrip(" \x00"))
        elif chunk_type == GLB_CHUNK_BIN:
            bin_chunk = bytearray(chunk_data)
    if gltf_json is None:
        raise ValueError(f"GLB missing JSON chunk: {glb_path}")
    return gltf_json, bin_chunk


def _write_glb(glb_path: Path, gltf_json: dict, bin_chunk: bytes) -> None:
    json_bytes = json.dumps(gltf_json, separators=(",", ":")).encode("utf-8")
    json_pad = (4 - (len(json_bytes) % 4)) % 4
    json_bytes += b" " * json_pad

    bin_pad = (4 - (len(bin_chunk) % 4)) % 4
    bin_bytes = bytes(bin_chunk) + (b"\x00" * bin_pad)

    total_len = 12 + 8 + len(json_bytes) + (8 + len(bin_bytes) if len(bin_bytes) > 0 else 0)
    out = bytearray()
    out += struct.pack("<III", GLB_MAGIC, 2, total_len)
    out += struct.pack("<II", len(json_bytes), GLB_CHUNK_JSON)
    out += json_bytes
    if len(bin_bytes) > 0:
        out += struct.pack("<II", len(bin_bytes), GLB_CHUNK_BIN)
        out += bin_bytes
    glb_path.write_bytes(bytes(out))


def inspect_and_optimize_glb(glb_path: Path, max_tex: int = MAX_TEXTURE_SIZE) -> dict:
    from PIL import Image

    gltf, bin_chunk = _read_glb(glb_path)
    accessors = gltf.get("accessors", [])
    buffer_views = gltf.get("bufferViews", [])
    meshes = gltf.get("meshes", [])
    images = gltf.get("images", [])

    # Triangle count & AABB from accessors
    triangles = 0
    aabb_min = [float("inf"), float("inf"), float("inf")]
    aabb_max = [float("-inf"), float("-inf"), float("-inf")]
    for mesh in meshes:
        for prim in mesh.get("primitives", []):
            mode = prim.get("mode", 4)
            if mode == 4:  # TRIANGLES
                if "indices" in prim:
                    idx_acc = accessors[prim["indices"]]
                    triangles += int(idx_acc.get("count", 0)) // 3
                elif "POSITION" in prim.get("attributes", {}):
                    pos_acc = accessors[prim["attributes"]["POSITION"]]
                    triangles += int(pos_acc.get("count", 0)) // 3
            pos_idx = prim.get("attributes", {}).get("POSITION")
            if pos_idx is not None:
                pos_acc = accessors[pos_idx]
                if "min" in pos_acc and "max" in pos_acc:
                    for i in range(3):
                        aabb_min[i] = min(aabb_min[i], float(pos_acc["min"][i]))
                        aabb_max[i] = max(aabb_max[i], float(pos_acc["max"][i]))

    # Check & downscale embedded textures if > max_tex
    modified_bin = False
    max_embedded_dim = 0
    replaced_bvs: dict[int, tuple[bytes, str]] = {}

    for img in images:
        bv_idx = img.get("bufferView")
        if bv_idx is None:
            continue
        bv = buffer_views[bv_idx]
        start = int(bv.get("byteOffset", 0))
        length = int(bv.get("byteLength", 0))
        img_bytes = bytes(bin_chunk[start : start + length])
        try:
            with Image.open(io.BytesIO(img_bytes)) as im:
                w, h = im.size
                if max(w, h) <= max_tex:
                    max_embedded_dim = max(max_embedded_dim, w, h)
                    continue
                scale = max_tex / float(max(w, h))
                new_w = max(1, int(round(w * scale)))
                new_h = max(1, int(round(h * scale)))
                resized = im.resize((new_w, new_h), Image.Resampling.LANCZOS)
                mime = img.get("mimeType", "")
                out_buf = io.BytesIO()
                if mime == "image/jpeg" or (im.format or "").upper() == "JPEG":
                    if resized.mode not in ("RGB", "L"):
                        resized = resized.convert("RGB")
                    resized.save(out_buf, format="JPEG", quality=85, optimize=True)
                    new_mime = "image/jpeg"
                else:
                    resized.save(out_buf, format="PNG", optimize=True)
                    new_mime = "image/png"
                replaced_bvs[bv_idx] = (out_buf.getvalue(), new_mime)
                img["mimeType"] = new_mime
                max_embedded_dim = max(max_embedded_dim, new_w, new_h)
                modified_bin = True
                print(f"    [glb-downscale] {glb_path.name} image bv[{bv_idx}]: {w}x{h} -> {new_w}x{new_h}")
        except Exception as exc:
            print(f"    [warn] {glb_path.name} image bv[{bv_idx}] decode skipped: {exc}")

    if modified_bin:
        new_bin = bytearray()
        # Preserve every bufferView tightly with 4-byte alignment
        bv_order = sorted(range(len(buffer_views)), key=lambda i: int(buffer_views[i].get("byteOffset", 0)))
        for idx in bv_order:
            bv = buffer_views[idx]
            pad = (4 - (len(new_bin) % 4)) % 4
            if pad:
                new_bin += b"\x00" * pad
            new_offset = len(new_bin)
            if idx in replaced_bvs:
                data, _ = replaced_bvs[idx]
            else:
                old_start = int(bv.get("byteOffset", 0))
                old_len = int(bv.get("byteLength", 0))
                data = bytes(bin_chunk[old_start : old_start + old_len])
            new_bin += data
            bv["byteOffset"] = new_offset
            bv["byteLength"] = len(data)
        if gltf.get("buffers"):
            gltf["buffers"][0]["byteLength"] = len(new_bin)
        _write_glb(glb_path, gltf, bytes(new_bin))

    if aabb_min[0] == float("inf"):
        aabb_size = [0.0, 0.0, 0.0]
        aabb_min = [0.0, 0.0, 0.0]
        aabb_max = [0.0, 0.0, 0.0]
    else:
        aabb_size = [round(aabb_max[i] - aabb_min[i], 3) for i in range(3)]
        aabb_min = [round(aabb_min[i], 3) for i in range(3)]
        aabb_max = [round(aabb_max[i], 3) for i in range(3)]

    anims = [a.get("name", f"anim_{i}") for i, a in enumerate(gltf.get("animations", []))]
    size_kb = round(glb_path.stat().st_size / 1024.0, 1)
    mesh_names = [m.get("name", f"mesh_{i}") for i, m in enumerate(meshes)]
    info = {
        "file": glb_path.name,
        "triangles": triangles,
        "aabb_min": aabb_min,
        "aabb_max": aabb_max,
        "aabb_size": aabb_size,
        "size_kb": size_kb,
        "max_embedded_tex": max_embedded_dim,
        "meshes": len(meshes),
        "mesh_names": mesh_names[:6],
        "animations": anims,
        "external_images": [img.get("uri") for img in images if img.get("uri")],
        "has_skins": bool(gltf.get("skins")),
    }
    print(
        f"  [glb] {info['file']}: tris={triangles}, size={size_kb}KB, "
        f"aabb={aabb_size}, meshes={len(meshes)}, tex_max={max_embedded_dim}px, "
        f"anims={anims}"
    )
    return info


def download_kenney_zip(pack_key: str) -> Path:
    DOWNLOADS_DIR.mkdir(parents=True, exist_ok=True)
    zip_path = DOWNLOADS_DIR / f"kenney_{pack_key}.zip"
    if zip_path.exists() and zip_path.stat().st_size > 10000:
        print(f"  [cache] Using existing {zip_path.name} ({round(zip_path.stat().st_size/1024, 1)} KB)")
        return zip_path

    download_id, referer = KENNEY_DOWNLOAD_IDS[pack_key]
    meta_bytes = http_get_bytes(f"https://kenney.nl/download-link/{download_id}", referer=referer, timeout=20)
    meta = json.loads(meta_bytes.decode("utf-8"))
    dl_url = meta.get("url")
    if not dl_url:
        raise RuntimeError(f"Kenney download-link returned no URL for {pack_key}: {meta}")
    print(f"  [download] Kenney {pack_key} -> {zip_path.name}")
    data = http_get_bytes(dl_url, referer=referer, timeout=120)
    zip_path.write_bytes(data)
    print(f"  [saved] {zip_path.name} ({round(len(data)/1024, 1)} KB)")
    return zip_path


def _pick_zip_entries(
    names: list[str],
    patterns: list[tuple[str, int]],
) -> list[str]:
    glb_entries = sorted(
        n for n in names
        if n.lower().endswith(".glb") and "gltf" in n.lower()
    )
    if not glb_entries:
        glb_entries = sorted(n for n in names if n.lower().endswith(".glb"))

    chosen: list[str] = []
    used: set[str] = set()
    for substr, limit in patterns:
        count = 0
        for entry in glb_entries:
            base = Path(entry).name.lower()
            if entry in used:
                continue
            if substr in base:
                chosen.append(entry)
                used.add(entry)
                count += 1
                if count >= limit:
                    break
    return chosen


def _extract_selected_from_kenney(
    zip_path: Path,
    dest_dir: Path,
    patterns: list[tuple[str, int]],
    fallback_count: int = 0,
) -> list[dict]:
    dest_dir.mkdir(parents=True, exist_ok=True)
    # Clean old extracted GLBs in folder to keep deterministic curated set
    for old_glb in dest_dir.glob("*.glb"):
        old_glb.unlink()
    old_tex_dir = dest_dir / "Textures"
    if old_tex_dir.exists():
        shutil.rmtree(old_tex_dir)

    results: list[dict] = []
    with zipfile.ZipFile(zip_path, "r") as zf:
        all_names = zf.namelist()
        glb_entries = sorted(n for n in all_names if n.lower().endswith(".glb") and "gltf" in n.lower())
        if not glb_entries:
            glb_entries = sorted(n for n in all_names if n.lower().endswith(".glb"))
        print(f"  [zip] {zip_path.name}: {len(glb_entries)} GLB entries found")
        sample = [Path(e).name for e in glb_entries[:18]]
        print(f"    sample: {sample}")

        chosen = _pick_zip_entries(all_names, patterns)
        if not chosen and fallback_count > 0:
            chosen = glb_entries[:fallback_count]

        if not chosen:
            raise RuntimeError(f"No matching GLBs found in {zip_path.name}")

        # Copy sibling Textures/ inside the GLTF folder if any exist
        gltf_parent_dirs = {str(Path(c).parent).replace("\\", "/") for c in chosen}
        copied_tex: set[str] = set()
        for entry in all_names:
            norm = entry.replace("\\", "/")
            low = norm.lower()
            if not (low.endswith(".png") or low.endswith(".jpg") or low.endswith(".jpeg")):
                continue
            for parent in gltf_parent_dirs:
                tex_prefix = f"{parent}/Textures/"
                if norm.startswith(tex_prefix):
                    rel_name = norm[len(tex_prefix) :]
                    if rel_name and "/" not in rel_name and rel_name not in copied_tex:
                        out_tex = dest_dir / "Textures" / rel_name
                        out_tex.parent.mkdir(parents=True, exist_ok=True)
                        out_tex.write_bytes(zf.read(entry))
                        downscale_image_file(out_tex)
                        copied_tex.add(rel_name)
                        print(f"    [tex] Textures/{rel_name}")

        for entry in chosen:
            fname = Path(entry).name
            out_path = dest_dir / fname
            out_path.write_bytes(zf.read(entry))
            results.append(inspect_and_optimize_glb(out_path))

    return results


def fetch_mint_glbs() -> dict[str, dict]:
    results: dict[str, dict] = {}
    for label, dest, urls in MINT_DIRECT_ASSETS:
        dest.parent.mkdir(parents=True, exist_ok=True)
        last_err: Exception | None = None
        data: bytes | None = None
        for u in urls:
            try:
                print(f"  [download] Mint {label} <- {u}")
                cand = http_get_bytes(u, timeout=60)
                if cand[:4] == b"glTF":
                    data = cand
                    break
                last_err = ValueError(f"Non-GLB magic bytes from {u}: {cand[:16]!r}")
            except Exception as exc:
                last_err = exc
        if data is None:
            raise RuntimeError(f"Failed to download Mint asset {label}: {last_err}")
        dest.write_bytes(data)
        results[label] = inspect_and_optimize_glb(dest)
    return results


def fetch_polyhaven_forest_floor() -> list[dict]:
    dest_dir = ROOT / "assets/textures/polyhaven"
    dest_dir.mkdir(parents=True, exist_ok=True)
    meta_bytes = http_get_bytes("https://api.polyhaven.com/files/forest_leaves_02", timeout=20)
    files = json.loads(meta_bytes.decode("utf-8"))
    wanted = [
        ("Diffuse", "forest_leaves_02_diffuse_1k.jpg"),
        ("nor_gl", "forest_leaves_02_nor_gl_1k.jpg"),
        ("Rough", "forest_leaves_02_rough_1k.jpg"),
    ]
    out: list[dict] = []
    for key, fname in wanted:
        entry = files.get(key, {}).get("1k", {}).get("jpg")
        if not entry:
            raise RuntimeError(f"Poly Haven forest_leaves_02 missing 1k jpg for {key}")
        url = entry["url"]
        print(f"  [download] Poly Haven {fname} <- {url}")
        raw = http_get_bytes(url, timeout=60)
        dest = dest_dir / fname
        dest.write_bytes(raw)
        w, h = downscale_image_file(dest, MAX_TEXTURE_SIZE)
        out.append({"file": fname, "size_kb": round(len(raw) / 1024.0, 1), "dimensions": f"{w}x{h}"})
    return out


def cmd_fetch_phase1() -> int:
    print("=== PHASE 1 REAL CC0 ASSET FETCH ===")
    report: dict[str, object] = {}

    print("\n1) Kenney Nature Kit (CC0)")
    nat_zip = download_kenney_zip("nature_kit")
    report["kenney_nature_kit"] = _extract_selected_from_kenney(
        nat_zip,
        ROOT / "assets/models/nature/kenney_nature",
        [
            ("tree_pine", 3),
            ("tree_oak", 1),
            ("tree_detailed", 1),
            ("tree_default", 1),
            ("tree_fat", 1),
            ("tree_simple", 1),
            ("tree_bare", 1),
            ("stump_", 1),
            ("log_large", 1),
            ("log_stack", 1),
            ("log.glb", 1),
            ("rock_large", 2),
            ("rock_tall", 1),
            ("rock_small", 1),
            ("grass_large", 1),
            ("grass.glb", 1),
            ("plant_bush", 2),
            ("mushroom_", 1),
        ],
    )

    print("\n2) Kenney Survival Kit (CC0)")
    surv_zip = download_kenney_zip("survival_kit")
    report["kenney_survival_kit"] = _extract_selected_from_kenney(
        surv_zip,
        ROOT / "assets/models/weapons_loot/kenney_survival",
        [
            ("campfire", 2),
            ("tent", 2),
            ("box", 2),
            ("crate", 2),
            ("barrel", 1),
            ("workbench", 1),
            ("chest", 1),
            ("tool-axe", 1),
            ("axe", 1),
            ("lantern", 1),
            ("bucket", 1),
        ],
        fallback_count=8,
    )

    print("\n3) Kenney Mini Characters (CC0)")
    char_zip = download_kenney_zip("mini_characters")
    report["kenney_mini_characters"] = _extract_selected_from_kenney(
        char_zip,
        ROOT / "assets/models/characters/kenney_mini_characters",
        [
            ("character-male-a.glb", 1),
            ("character-male", 1),
            ("character-", 1),
        ],
        fallback_count=1,
    )

    print("\n4) Mint Direct CC0 GLBs (Airliner, Rustic Wood Axe, 6V Lantern Torch)")
    report["mint_direct"] = fetch_mint_glbs()

    print("\n5) Poly Haven 1K CC0 PBR (forest_leaves_02)")
    report["polyhaven_forest_leaves_02"] = fetch_polyhaven_forest_floor()

    report_path = DOWNLOADS_DIR / "phase1_fetch_report.json"
    report_path.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(f"\n=== FETCH COMPLETE === Report saved: {report_path}")
    return 0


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
    raw = http_get_bytes("https://api.polyhaven.com/assets?t=textures", timeout=20)
    assets = json.loads(raw.decode("utf-8"))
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
    parser.add_argument("--fetch-phase1", action="store_true", help="Download & optimize Phase 1 CC0 assets")
    parser.add_argument("--inspect-glb", metavar="PATH", help="Inspect/downscale a single GLB file")
    parser.add_argument("--search-polyhaven", metavar="QUERY", help="Search Poly Haven CC0 textures")
    parser.add_argument("--search-sketchfab", metavar="QUERY", help="Search downloadable Sketchfab models")
    args = parser.parse_args()

    if args.fetch_phase1:
        return cmd_fetch_phase1()
    if args.inspect_glb:
        inspect_and_optimize_glb(Path(args.inspect_glb))
        return 0
    if args.search_polyhaven:
        return cmd_search_polyhaven(args.search_polyhaven)
    if args.search_sketchfab:
        return cmd_search_sketchfab(args.search_sketchfab)
    return cmd_list(args.phase)


if __name__ == "__main__":
    sys.exit(main())
