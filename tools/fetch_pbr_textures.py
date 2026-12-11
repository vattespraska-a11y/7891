#!/usr/bin/env python3
"""
Download CC0 1K PBR textures (Diffuse, nor_gl, Rough) from Poly Haven API into
G:\\反重力\\ai软件\\3d_raw\\pbr_textures\\<asset_id>\\ and save compact 512x512 copies
of core architectural materials into assets/textures/pbr/.
"""

import json
import os
import shutil
import subprocess
import sys
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW_PBR = r"G:\反重力\ai软件\3d_raw\pbr_textures"
GODOT_PBR = os.path.join(ROOT, "assets", "textures", "pbr")
BLENDER_EXE = r"G:\反重力\ai软件\blender\blender-4.2.0-windows-x64\blender.exe"

ASSETS = [
    "grey_roof_tiles",
    "dark_planks",
    "brown_planks_04",
    "beige_wall_002",
    "castle_wall_slates",
    "brick_moss_001",
    "chinese_cedar_bark",
    "cliff_side",
    "green_metal_rust",
]

CORE_GODOT_ASSETS = [
    "grey_roof_tiles",
    "dark_planks",
    "beige_wall_002",
    "castle_wall_slates",
    "brick_moss_001",
]

MAPS_WANTED = {
    "diff": ["Diffuse", "diffuse", "albedo"],
    "nor_gl": ["nor_gl", "Nor_GL"],
    "rough": ["Rough", "roughness", "arm"],
}


def fetch_json(url: str) -> dict:
    req = urllib.request.Request(url, headers={"User-Agent": "Antigravity-Wuxia/1.0"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        return json.loads(resp.read().decode("utf-8"))


def download_file(url: str, dst: str) -> None:
    if os.path.exists(dst) and os.path.getsize(dst) > 1024:
        return
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    req = urllib.request.Request(url, headers={"User-Agent": "Antigravity-Wuxia/1.0"})
    with urllib.request.urlopen(req, timeout=45) as resp:
        data = resp.read()
    if len(data) < 256:
        raise RuntimeError(f"Empty download from {url}")
    with open(dst, "wb") as f:
        f.write(data)


def pick_map_entry(files_json: dict, candidate_keys: list):
    for key in candidate_keys:
        if key not in files_json:
            continue
        res_block = files_json[key]
        if not isinstance(res_block, dict):
            continue
        for res in ("1k", "2k", "512", "4k"):
            if res in res_block and isinstance(res_block[res], dict):
                fmt_block = res_block[res]
                for fmt in ("jpg", "png"):
                    if fmt in fmt_block and isinstance(fmt_block[fmt], dict) and "url" in fmt_block[fmt]:
                        return key, fmt, fmt_block[fmt]["url"]
    return None, None, None


def resize_with_pil_or_blender(jobs: list) -> None:
    try:
        from PIL import Image  # type: ignore

        for src, dst, is_normal in jobs:
            im = Image.open(src)
            im = im.resize((512, 512), Image.Resampling.LANCZOS)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            if is_normal:
                im = im.convert("RGB")
                im.save(dst, format="PNG", optimize=True)
            else:
                im = im.convert("RGB")
                im.save(dst, format="JPEG", quality=85)
        print("Resized core PBR textures via Pillow.")
        return
    except Exception:
        pass

    # Fallback: use Blender headless to resize cleanly to 512x512
    env = os.environ.copy()
    tmp_dir = r"G:\反重力\ai软件\tmp"
    os.makedirs(tmp_dir, exist_ok=True)
    env["TEMP"] = tmp_dir
    env["TMP"] = tmp_dir
    jobs_json = json.dumps(jobs)
    py_expr = f"""
import bpy, json
jobs = json.loads({json.dumps(jobs_json)})
scene = bpy.context.scene
for src, dst, is_normal in jobs:
    img = bpy.data.images.load(src, check_existing=False)
    img.scale(512, 512)
    if is_normal:
        scene.render.image_settings.file_format = 'PNG'
        scene.render.image_settings.color_mode = 'RGB'
    else:
        scene.render.image_settings.file_format = 'JPEG'
        scene.render.image_settings.quality = 85
        scene.render.image_settings.color_mode = 'RGB'
    img.save_render(dst)
print('BLENDER_RESIZE_OK', len(jobs))
"""
    # Actually save_render renders camera, use filepath_raw + save()!
    py_expr = f"""
import bpy, json
jobs = json.loads({json.dumps(jobs_json)})
scene = bpy.context.scene
for src, dst, is_normal in jobs:
    img = bpy.data.images.load(src, check_existing=False)
    if is_normal:
        img.colorspace_settings.name = 'Non-Color'
    img.scale(512, 512)
    img.filepath_raw = dst
    img.file_format = 'PNG' if is_normal else 'JPEG'
    scene.render.image_settings.file_format = img.file_format
    scene.render.image_settings.quality = 85
    img.save()
print('BLENDER_RESIZE_OK', len(jobs))
"""
    subprocess.run([BLENDER_EXE, "-b", "--python-expr", py_expr], env=env, check=True)


def main():
    os.makedirs(RAW_PBR, exist_ok=True)
    os.makedirs(GODOT_PBR, exist_ok=True)
    resize_jobs = []

    for asset_id in ASSETS:
        asset_dir = os.path.join(RAW_PBR, asset_id)
        os.makedirs(asset_dir, exist_ok=True)
        files_json = fetch_json(f"https://api.polyhaven.com/files/{asset_id}")
        found = {}
        for short_name, cand_keys in MAPS_WANTED.items():
            matched_key, fmt, url = pick_map_entry(files_json, cand_keys)
            if not url:
                raise RuntimeError(f"Missing {short_name} map for {asset_id}")
            dst_path = os.path.join(asset_dir, f"{short_name}.{fmt}")
            download_file(url, dst_path)
            found[short_name] = (matched_key, dst_path, os.path.getsize(dst_path))
            print(f"[{asset_id}] {short_name} ({matched_key}, {fmt}) -> {os.path.getsize(dst_path)//1024} KB")

        if asset_id in CORE_GODOT_ASSETS:
            for short_name, (_mk, src_path, _sz) in found.items():
                is_nor = short_name == "nor_gl"
                ext = "png" if is_nor else "jpg"
                dst_godot = os.path.join(GODOT_PBR, f"{asset_id}_{short_name}.{ext}")
                resize_jobs.append((src_path, dst_godot, is_nor))

    if resize_jobs:
        resize_with_pil_or_blender(resize_jobs)

    # Verify all raw and godot PBR files exist and are non-empty
    for asset_id in ASSETS:
        asset_dir = os.path.join(RAW_PBR, asset_id)
        for short_name in ("diff", "nor_gl", "rough"):
            matches = [f for f in os.listdir(asset_dir) if f.startswith(short_name + ".")]
            assert matches and os.path.getsize(os.path.join(asset_dir, matches[0])) > 1024, (
                f"Missing or empty raw PBR {asset_id}/{short_name}"
            )
    for asset_id in CORE_GODOT_ASSETS:
        for short_name, ext in (("diff", "jpg"), ("nor_gl", "png"), ("rough", "jpg")):
            p = os.path.join(GODOT_PBR, f"{asset_id}_{short_name}.{ext}")
            assert os.path.exists(p) and os.path.getsize(p) > 512, f"Missing/empty godot PBR {p}"
    print("ALL_PBR_TEXTURES_VERIFIED")


if __name__ == "__main__":
    main()
