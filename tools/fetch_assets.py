#!/usr/bin/env python3
"""Helper CLI to inspect manifest packs, query CC0 APIs, and fetch Phase 1 / 1.5 CC0 assets.

Reads optional API keys (SKETCHFAB_API_TOKEN, POLY_PIZZA_API_KEY) from environment
or local gitignored .env without ever printing token values.
Stages temporary zip archives strictly inside gitignored _downloads/.
"""

from __future__ import annotations

import argparse
import base64
import io
import json
import math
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
USER_AGENT = "DeadzoneOpenWorldSurvival/0.1.5 (Godot4-AssetFetcher)"
MAX_TEXTURE_SIZE = 1024

GLB_MAGIC = 0x46546C67  # b'glTF'
GLB_CHUNK_JSON = 0x4E4F534A  # b'JSON'
GLB_CHUNK_BIN = 0x004E4942  # b'BIN\x00'

QUATERNIUS_MATT_URL = (
    "https://raw.githubusercontent.com/ruiguitos/horde-breaker/master/"
    "assets/models/quaternius_zombie_apocalypse/characters/Characters_Matt.gltf"
)
QUATERNIUS_SHOWCASE_BASE = (
    "https://raw.githubusercontent.com/trebeljahr/quaternius-showcase/main/public/glb"
)

PHASE15_SURVIVAL_FILES = [
    "Axe.glb",
    "Torch.glb",
    "Tent.glb",
    "Bonfire.glb",
    "Bonfire_Fire.glb",
    "Backpack.glb",
    "FirstAidKit.glb",
    "GasCan.glb",
    "PropaneTank.glb",
    "Radio.glb",
    "Shovel.glb",
    "WaterBottle_1.glb",
    "WoodLog.glb",
    "Can_Closed.glb",
]

PHASE15_NATURE_FILES = [
    # Trees (cohesive low-poly foliage, no floating blocks)
    "PineTree_1.glb",
    "PineTree_2.glb",
    "PineTree_3.glb",
    "PineTree_4.glb",
    "CommonTree_1.glb",
    "CommonTree_2.glb",
    "BirchTree_1.glb",
    "CommonTree_Dead_1.glb",
    # Dense 3D undergrowth
    "Grass.glb",
    "Grass_2.glb",
    "Grass_Short.glb",
    "Plant_1.glb",
    "Plant_2.glb",
    "Plant_3.glb",
    "Bush_1.glb",
    "Bush_2.glb",
    "BushBerries_1.glb",
    # Rocks & stumps
    "Rock_1.glb",
    "Rock_3.glb",
    "Rock_Moss_1.glb",
    "Rock_Moss_3.glb",
    "TreeStump.glb",
    "TreeStump_Moss.glb",
]

KENNEY_DOWNLOAD_IDS = {
    "nature_kit": ("6173736574732f6e61747572652d6b6974", "https://kenney.nl/assets/nature-kit"),
    "survival_kit": ("6173736574732f737572766976616c2d6b6974", "https://kenney.nl/assets/survival-kit"),
    "mini_characters": ("6173736574732f6d696e692d63686172616374657273", "https://kenney.nl/assets/mini-characters-1"),
}

MINT_DIRECT_ASSETS = [
    (
        "commercial_airliner.glb",
        ROOT / "assets/models/pois/commercial_airliner.glb",
        ["https://mint.gg/free-3d-models/download/commercial-passenger-airliner.glb"],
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


def _quat_to_mat3(q: list[float]) -> list[list[float]]:
    x, y, z, w = q
    return [
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
    ]


def _mat4_mul(a: list[list[float]], b: list[list[float]]) -> list[list[float]]:
    return [[sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)] for i in range(4)]


def _node_local_mat4(node: dict) -> list[list[float]]:
    if "matrix" in node:
        m = node["matrix"]
        return [[m[col * 4 + row] for col in range(4)] for row in range(4)]
    t = node.get("translation", [0.0, 0.0, 0.0])
    r = node.get("rotation", [0.0, 0.0, 0.0, 1.0])
    s = node.get("scale", [1.0, 1.0, 1.0])
    rm = _quat_to_mat3(r)
    return [
        [rm[0][0] * s[0], rm[0][1] * s[1], rm[0][2] * s[2], t[0]],
        [rm[1][0] * s[0], rm[1][1] * s[1], rm[1][2] * s[2], t[1]],
        [rm[2][0] * s[0], rm[2][1] * s[1], rm[2][2] * s[2], t[2]],
        [0.0, 0.0, 0.0, 1.0],
    ]


def _transform_point(m: list[list[float]], p: tuple[float, float, float]) -> tuple[float, float, float]:
    x, y, z = p
    return (
        m[0][0] * x + m[0][1] * y + m[0][2] * z + m[0][3],
        m[1][0] * x + m[1][1] * y + m[1][2] * z + m[1][3],
        m[2][0] * x + m[2][1] * y + m[2][2] * z + m[2][3],
    )


def analyze_world_space_bounds(glb_path: Path, print_materials: bool = False) -> dict:
    gltf, bin_chunk = _read_glb(glb_path)
    nodes = gltf.get("nodes", [])
    meshes = gltf.get("meshes", [])
    mats = gltf.get("materials", [])
    accs = gltf.get("accessors", [])
    bvs = gltf.get("bufferViews", [])
    scenes = gltf.get("scenes", [])

    ident = [[1.0 if i == j else 0.0 for j in range(4)] for i in range(4)]
    w_min = [float("inf"), float("inf"), float("inf")]
    w_max = [float("-inf"), float("-inf"), float("-inf")]
    mat_stats: dict[str, dict[str, list[float]]] = {}

    def walk(node_idx: int, parent_m: list[list[float]]) -> None:
        node = nodes[node_idx]
        cur_m = _mat4_mul(parent_m, _node_local_mat4(node))
        if "mesh" in node:
            mesh = meshes[node["mesh"]]
            for prim in mesh.get("primitives", []):
                pos_idx = prim.get("attributes", {}).get("POSITION")
                if pos_idx is None:
                    continue
                acc = accs[pos_idx]
                bv = bvs[acc["bufferView"]]
                start = int(bv.get("byteOffset", 0)) + int(acc.get("byteOffset", 0))
                stride = int(bv.get("byteStride", 12))
                cnt = int(acc["count"])
                mat_name = mats[prim["material"]].get("name", f"mat_{prim['material']}") if "material" in prim else "default"
                pmin = [float("inf"), float("inf"), float("inf")]
                pmax = [float("-inf"), float("-inf"), float("-inf")]
                psum = [0.0, 0.0, 0.0]
                for i in range(cnt):
                    raw_pt = struct.unpack_from("<fff", bin_chunk, start + i * stride)
                    wp = _transform_point(cur_m, raw_pt)
                    for k in range(3):
                        w_min[k] = min(w_min[k], wp[k])
                        w_max[k] = max(w_max[k], wp[k])
                        pmin[k] = min(pmin[k], wp[k])
                        pmax[k] = max(pmax[k], wp[k])
                        psum[k] += wp[k]
                if print_materials and cnt > 0:
                    cent = [round(psum[k] / cnt, 3) for k in range(3)]
                    print(
                        f"    [mat] {mat_name:<12} n={cnt:<4} "
                        f"min={[round(v, 3) for v in pmin]} max={[round(v, 3) for v in pmax]} cent={cent}"
                    )
                    mat_stats[mat_name] = {"min": pmin, "max": pmax, "cent": cent}
        for ch in node.get("children", []):
            walk(ch, cur_m)

    if scenes:
        for rn in scenes[0].get("nodes", []):
            walk(rn, ident)

    if w_min[0] == float("inf"):
        return {"min": [0, 0, 0], "max": [0, 0, 0], "size": [0, 0, 0], "mats": mat_stats}
    size = [round(w_max[k] - w_min[k], 3) for k in range(3)]
    return {
        "min": [round(v, 3) for v in w_min],
        "max": [round(v, 3) for v in w_max],
        "size": size,
        "mats": mat_stats,
    }


def inspect_and_optimize_glb(glb_path: Path, max_tex: int = MAX_TEXTURE_SIZE) -> dict:
    from PIL import Image

    gltf, bin_chunk = _read_glb(glb_path)
    accessors = gltf.get("accessors", [])
    buffer_views = gltf.get("bufferViews", [])
    meshes = gltf.get("meshes", [])
    images = gltf.get("images", [])

    triangles = 0
    for mesh in meshes:
        for prim in mesh.get("primitives", []):
            if prim.get("mode", 4) == 4:
                if "indices" in prim:
                    triangles += int(accessors[prim["indices"]].get("count", 0)) // 3
                elif "POSITION" in prim.get("attributes", {}):
                    triangles += int(accessors[prim["attributes"]["POSITION"]].get("count", 0)) // 3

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

    wb = analyze_world_space_bounds(glb_path, print_materials=False)
    anims = [a.get("name", f"anim_{i}") for i, a in enumerate(gltf.get("animations", []))]
    size_kb = round(glb_path.stat().st_size / 1024.0, 1)
    info = {
        "file": glb_path.name,
        "triangles": triangles,
        "world_size": wb["size"],
        "world_min": wb["min"],
        "world_max": wb["max"],
        "size_kb": size_kb,
        "max_embedded_tex": max_embedded_dim,
        "meshes": len(meshes),
        "animations": anims,
        "has_skins": bool(gltf.get("skins")),
    }
    print(
        f"  [glb] {info['file']:<24} tris={triangles:>5} size={size_kb:>6}KB "
        f"wsize={info['world_size']} tex={max_embedded_dim}px skins={info['has_skins']} anims={len(anims)}"
    )
    return info


def convert_embedded_gltf_to_glb(gltf_bytes: bytes, dest_glb: Path) -> None:
    gltf = json.loads(gltf_bytes.decode("utf-8"))
    buffers = gltf.get("buffers", [])
    if len(buffers) != 1 or not str(buffers[0].get("uri", "")).startswith("data:"):
        raise ValueError("Expected single embedded base64 data URI buffer in glTF")
    uri: str = str(buffers[0].pop("uri"))
    _, b64_data = uri.split(",", 1)
    bin_bytes = base64.b64decode(b64_data)
    buffers[0]["byteLength"] = len(bin_bytes)
    dest_glb.parent.mkdir(parents=True, exist_ok=True)
    _write_glb(dest_glb, gltf, bin_bytes)


def cmd_fetch_phase15() -> int:
    print("=== PHASE 1.5 COHESIVE QUATERNIUS CC0 FETCH ===")
    report: dict[str, object] = {}

    # 1) Quaternius Zombie Apocalypse Kit — Characters_Matt.glb
    print("\n1) Quaternius Zombie Apocalypse Kit (CC0): Characters_Matt.glb")
    char_dir = ROOT / "assets/models/characters/quaternius_zombie_apocalypse_kit"
    char_dir.mkdir(parents=True, exist_ok=True)
    matt_raw = http_get_bytes(QUATERNIUS_MATT_URL, timeout=60)
    matt_glb = char_dir / "Characters_Matt.glb"
    convert_embedded_gltf_to_glb(matt_raw, matt_glb)
    matt_info = inspect_and_optimize_glb(matt_glb)
    print(f"    anims: {matt_info['animations']}")
    report["quaternius_zombie_apocalypse_kit"] = [matt_info]

    # 2) Quaternius Survival Pack — camp props & FPS tools
    print("\n2) Quaternius Survival Pack (CC0)")
    surv_dir = ROOT / "assets/models/weapons_loot/quaternius_survival"
    surv_dir.mkdir(parents=True, exist_ok=True)
    surv_results: list[dict] = []
    for fname in PHASE15_SURVIVAL_FILES:
        url = f"{QUATERNIUS_SHOWCASE_BASE}/survival_pack/{fname}"
        dest = surv_dir / fname
        dest.write_bytes(http_get_bytes(url, timeout=30))
        info = inspect_and_optimize_glb(dest)
        if fname in ("Axe.glb", "Torch.glb"):
            print(f"  -- Material axis bounds for {fname}:")
            analyze_world_space_bounds(dest, print_materials=True)
        surv_results.append(info)
    report["quaternius_survival_pack"] = surv_results

    # 3) Quaternius Ultimate Stylized Nature Pack — cohesive trees, grass, ferns, bushes, mossy rocks
    print("\n3) Quaternius Stylized Nature Pack (CC0)")
    nat_dir = ROOT / "assets/models/nature/quaternius_stylized_nature"
    nat_dir.mkdir(parents=True, exist_ok=True)
    nat_results: list[dict] = []
    for fname in PHASE15_NATURE_FILES:
        url = f"{QUATERNIUS_SHOWCASE_BASE}/nature_pack/{fname}"
        dest = nat_dir / fname
        dest.write_bytes(http_get_bytes(url, timeout=30))
        nat_results.append(inspect_and_optimize_glb(dest))
    report["quaternius_stylized_nature"] = nat_results

    # 4) Verify existing Mint airliner stays <=1K
    print("\n4) Verify existing Mint Airliner (CC0)")
    airliner = ROOT / "assets/models/pois/commercial_airliner.glb"
    if airliner.exists():
        report["mint_poi_airliner"] = inspect_and_optimize_glb(airliner)

    # 5) Clean obsolete clashing Phase 1 assets (replaced by cohesive Quaternius Stylized set)
    print("\n5) Removing clashing Phase 1 assets replaced in Phase 1.5")
    for obsolete in [
        ROOT / "assets/models/characters/kenney_mini_characters",
        ROOT / "assets/models/weapons_loot/kenney_survival",
        ROOT / "assets/models/nature/kenney_nature",
        ROOT / "assets/textures/polyhaven",
        ROOT / "assets/models/weapons_loot/mint_rustic_axe.glb",
        ROOT / "assets/models/weapons_loot/mint_flashlight.glb",
    ]:
        if obsolete.is_dir():
            shutil.rmtree(obsolete)
            print(f"  [removed dir] {obsolete.relative_to(ROOT)}")
        elif obsolete.is_file():
            obsolete.unlink()
            print(f"  [removed file] {obsolete.relative_to(ROOT)}")

    DOWNLOADS_DIR.mkdir(parents=True, exist_ok=True)
    report_path = DOWNLOADS_DIR / "phase15_fetch_report.json"
    report_path.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(f"\n=== PHASE 1.5 FETCH COMPLETE === Report: {report_path}")
    return 0


def cmd_fetch_phase16() -> int:
    import subprocess

    print("=== PHASE 1.6 ASSET FETCH (Adventurer.glb + 1K Ground/Bark) ===")
    report: dict[str, object] = {}

    # 1) Quaternius Ultimate Modular Men — Adventurer.glb (CC0, clean 4-mesh human survivor, 24 anims, NO stray weapons!)
    print("\n1) Quaternius Ultimate Modular Men — Adventurer.glb (CC0)")
    adv_dir = ROOT / "assets/models/characters/quaternius_modular_men"
    adv_dir.mkdir(parents=True, exist_ok=True)
    adv_dest = adv_dir / "Adventurer.glb"

    adv_urls: list[str] = []
    try:
        dl = subprocess.check_output(
            ["gh", "api", "repos/Nossayba-dev/dress-upGame/contents/assets/characters/adventurer.glb", "--jq", ".download_url"],
            stderr=subprocess.DEVNULL,
        ).decode().strip()
        if dl and dl != "null":
            adv_urls.append(dl)
    except Exception:
        pass
    adv_urls.extend([
        "https://raw.githubusercontent.com/Nossayba-dev/dress-upGame/main/assets/characters/adventurer.glb",
        "https://raw.githubusercontent.com/Nossayba-dev/dress-upGame/master/assets/characters/adventurer.glb",
    ])
    adv_data: bytes | None = None
    last_err: Exception | None = None
    for u in adv_urls:
        try:
            print(f"  [download] {u}")
            cand = http_get_bytes(u, timeout=60)
            if cand[:4] == b"glTF":
                adv_data = cand
                break
        except Exception as exc:
            last_err = exc
    if adv_data is None:
        raise RuntimeError(f"Failed to download Adventurer.glb: {last_err}")
    adv_dest.write_bytes(adv_data)
    adv_info = inspect_and_optimize_glb(adv_dest)
    print(f"    anims: {adv_info['animations']}")
    report["quaternius_modular_men"] = adv_info

    # Remove old Characters_Matt.glb (chibi + 10 overlapping hand weapons)
    old_matt_dir = ROOT / "assets/models/characters/quaternius_zombie_apocalypse_kit"
    if old_matt_dir.exists():
        for f in old_matt_dir.glob("*.glb"):
            f.unlink()
            print(f"  [removed] {f.relative_to(ROOT)}")

    # 2) Poly Haven 1K CC0 Ground & Bark detail textures
    print("\n2) Poly Haven 1K CC0 Ground (leafy_grass) & Bark (bark_brown_02 / fallback bark_bluegum)")
    tex_dir = ROOT / "assets/textures/polyhaven"
    tex_dir.mkdir(parents=True, exist_ok=True)
    for old_f in tex_dir.glob("*"):
        if old_f.is_file():
            old_f.unlink()

    tex_results: list[dict] = []

    def fetch_ph_pair(candidates: list[str], prefix: str) -> str:
        for asset_id in candidates:
            try:
                meta = json.loads(http_get_bytes(f"https://api.polyhaven.com/files/{asset_id}", timeout=20).decode("utf-8"))
                diff_entry = meta.get("Diffuse", {}).get("1k", {}).get("jpg")
                norm_entry = meta.get("nor_gl", {}).get("1k", {}).get("jpg")
                if not diff_entry or not norm_entry:
                    continue
                for kind, entry in [("diff", diff_entry), ("nor_gl", norm_entry)]:
                    fname = f"{asset_id}_{kind}_1k.jpg"
                    dest = tex_dir / fname
                    print(f"  [download] {fname} <- {entry['url']}")
                    raw = http_get_bytes(entry["url"], timeout=60)
                    dest.write_bytes(raw)
                    w, h = downscale_image_file(dest, MAX_TEXTURE_SIZE)
                    tex_results.append({"asset": asset_id, "file": fname, "dims": f"{w}x{h}", "kb": round(len(raw) / 1024.0, 1)})
                return asset_id
            except Exception as exc:
                print(f"  [warn] Poly Haven {asset_id} failed: {exc}")
        raise RuntimeError(f"Could not fetch {prefix} from candidates: {candidates}")

    ground_id = fetch_ph_pair(["leafy_grass", "aerial_grass_rock", "forest_ground_04"], "ground")
    bark_id = fetch_ph_pair(["bark_brown_02", "bark_bluegum", "bark_brown_01"], "bark")
    report["polyhaven_textures"] = {"ground_id": ground_id, "bark_id": bark_id, "files": tex_results}

    DOWNLOADS_DIR.mkdir(parents=True, exist_ok=True)
    report_path = DOWNLOADS_DIR / "phase16_fetch_report.json"
    report_path.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(f"\n=== PHASE 1.6 FETCH COMPLETE === Report: {report_path}")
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
    matches = [
        (aid, meta.get("name", aid))
        for aid, meta in assets.items()
        if q in f"{aid} {meta.get('name', '')} {' '.join(meta.get('tags', []))}".lower()
    ]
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
    parser.add_argument("--fetch-phase15", action="store_true", help="Fetch cohesive Quaternius CC0 assets for Phase 1.5")
    parser.add_argument("--fetch-phase16", action="store_true", help="Fetch Adventurer.glb & 1K ground/bark textures for Phase 1.6")
    parser.add_argument("--inspect-glb", metavar="PATH", help="Inspect/downscale a single GLB file")
    parser.add_argument("--search-polyhaven", metavar="QUERY", help="Search Poly Haven CC0 textures")
    parser.add_argument("--search-sketchfab", metavar="QUERY", help="Search downloadable Sketchfab models")
    args = parser.parse_args()

    if args.fetch_phase16:
        return cmd_fetch_phase16()
    if args.fetch_phase15:
        return cmd_fetch_phase15()
    if args.inspect_glb:
        inspect_and_optimize_glb(Path(args.inspect_glb))
        analyze_world_space_bounds(Path(args.inspect_glb), print_materials=True)
        return 0
    if args.search_polyhaven:
        return cmd_search_polyhaven(args.search_polyhaven)
    if args.search_sketchfab:
        return cmd_search_sketchfab(args.search_sketchfab)
    return cmd_list(args.phase)


if __name__ == "__main__":
    sys.exit(main())
