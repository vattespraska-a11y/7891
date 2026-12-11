#!/usr/bin/env python3
"""
Download CC0 1K terrain PBR sets from Poly Haven (with local PBR fallback) and
pack 1024x1024 Terrain3D RGBA maps into assets/world/terrain_textures/:
  - dirt_road_alb_ht.png  (RGB = Albedo sRGB, A = Height)
  - dirt_road_nrm_rgh.png (RGB = OpenGL Normal, A = Roughness)
  - wet_flagstone_alb_ht.png
  - wet_flagstone_nrm_rgh.png
"""

import json
import os
import subprocess
import sys
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW_PBR = r"G:\反重力\ai软件\3d_raw\pbr_textures"
OUT_DIR = os.path.join(ROOT, "assets", "world", "terrain_textures")
BLENDER_EXE = r"G:\反重力\ai软件\blender\blender-4.2.0-windows-x64\blender.exe"

TERRAIN_SETS = {
    "dirt_road": {
        "candidates": ["dirt_floor", "mud_cracked_dry_03", "aerial_rocks_04"],
        "fallback": "beige_wall_002",
        "tint": (0.90, 0.88, 0.82),
        "gamma_lift": 0.70,
        "rough_bias": 0.06,
        "rough_min": 0.68,
        "rough_max": 0.96,
    },
    "wet_flagstone": {
        "candidates": ["cobblestone_floor_08", "stone_tiles_02", "cobblestone_large_01"],
        "fallback": "castle_wall_slates",
        "tint": (0.82, 0.84, 0.86),
        "gamma_lift": 1.0,
        "rough_bias": -0.20,
        "rough_min": 0.30,
        "rough_max": 0.76,
    },
}


def fetch_json(url: str) -> dict:
    req = urllib.request.Request(url, headers={"User-Agent": "Antigravity-Wuxia/1.0"})
    with urllib.request.urlopen(req, timeout=18) as resp:
        return json.loads(resp.read().decode("utf-8"))


def download_file(url: str, dst: str) -> None:
    if os.path.exists(dst) and os.path.getsize(dst) > 2048:
        return
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    req = urllib.request.Request(url, headers={"User-Agent": "Antigravity-Wuxia/1.0"})
    with urllib.request.urlopen(req, timeout=45) as resp:
        data = resp.read()
    if len(data) < 512:
        raise RuntimeError(f"Empty download: {url}")
    with open(dst, "wb") as f:
        f.write(data)


def pick_map(files_json: dict, keys: list):
    for key in keys:
        if key not in files_json or not isinstance(files_json[key], dict):
            continue
        for res in ("1k", "2k", "512"):
            blk = files_json[key].get(res)
            if not isinstance(blk, dict):
                continue
            for fmt in ("png", "jpg"):
                if fmt in blk and isinstance(blk[fmt], dict) and "url" in blk[fmt]:
                    return fmt, blk[fmt]["url"]
    return None, None


def resolve_pbr_folder(spec: dict) -> str:
    for cid in spec["candidates"]:
        cdir = os.path.join(RAW_PBR, cid)
        have_diff = any(os.path.exists(os.path.join(cdir, f"diff.{e}")) for e in ("jpg", "png"))
        have_nor = any(os.path.exists(os.path.join(cdir, f"nor_gl.{e}")) for e in ("jpg", "png"))
        have_rgh = any(os.path.exists(os.path.join(cdir, f"rough.{e}")) for e in ("jpg", "png"))
        if have_diff and have_nor and have_rgh:
            print(f"[CACHE] using {cid}")
            return cdir
    for cid in spec["candidates"]:
        try:
            fjson = fetch_json(f"https://api.polyhaven.com/files/{cid}")
            cdir = os.path.join(RAW_PBR, cid)
            ok = True
            for sname, keys in (
                ("diff", ["Diffuse", "diffuse", "albedo"]),
                ("nor_gl", ["nor_gl", "Nor_GL"]),
                ("rough", ["Rough", "roughness"]),
            ):
                fmt, url = pick_map(fjson, keys)
                if not url:
                    ok = False
                    break
                download_file(url, os.path.join(cdir, f"{sname}.{fmt}"))
            disp_fmt, disp_url = pick_map(fjson, ["Displacement", "displacement", "bump", "Bump"])
            if disp_url:
                download_file(disp_url, os.path.join(cdir, f"disp.{disp_fmt}"))
            if ok:
                print(f"[POLYHAVEN] downloaded {cid}")
                return cdir
        except Exception as e:
            print(f"[WARN] {cid} download failed: {e}")
    fb = os.path.join(RAW_PBR, spec["fallback"])
    print(f"[FALLBACK] using local PBR {spec['fallback']}")
    return fb


def find_tex(folder: str, stem: str):
    for ext in ("png", "jpg"):
        p = os.path.join(folder, f"{stem}.{ext}")
        if os.path.exists(p):
            return p
    return None


def main():
    os.makedirs(RAW_PBR, exist_ok=True)
    os.makedirs(OUT_DIR, exist_ok=True)
    jobs = []
    for name, spec in TERRAIN_SETS.items():
        folder = resolve_pbr_folder(spec)
        diff_p = find_tex(folder, "diff")
        nor_p = find_tex(folder, "nor_gl")
        rgh_p = find_tex(folder, "rough")
        disp_p = find_tex(folder, "disp") or diff_p
        assert diff_p and nor_p and rgh_p, f"Missing base maps in {folder}"
        jobs.append({
            "name": name,
            "diff": diff_p,
            "nor": nor_p,
            "rgh": rgh_p,
            "disp": disp_p,
            "tint": spec["tint"],
            "gamma_lift": spec.get("gamma_lift", 1.0),
            "rough_bias": spec["rough_bias"],
            "rough_min": spec["rough_min"],
            "rough_max": spec["rough_max"],
            "out_alb": os.path.join(OUT_DIR, f"{name}_alb_ht.png"),
            "out_nrm": os.path.join(OUT_DIR, f"{name}_nrm_rgh.png"),
        })

    pack_expr = r"""
import bpy, json, numpy as np, sys

jobs = json.loads(sys.argv[sys.argv.index('--') + 1])
scene = bpy.context.scene
scene.render.image_settings.file_format = 'PNG'
scene.render.image_settings.color_mode = 'RGBA'
scene.render.image_settings.color_depth = '8'

def load_rgba_np(path, target_size=1024, non_color=False):
    img = bpy.data.images.load(path, check_existing=False)
    if non_color:
        img.colorspace_settings.name = 'Non-Color'
    img.scale(target_size, target_size)
    arr = np.empty(target_size * target_size * 4, dtype=np.float32)
    img.pixels.foreach_get(arr)
    bpy.data.images.remove(img)
    return arr.reshape((target_size, target_size, 4))

def save_rgba_np(name, arr, dst_path, non_color=False):
    h, w, _ = arr.shape
    out_img = bpy.data.images.new(name, width=w, height=h, alpha=True, float_buffer=False, is_data=non_color)
    if non_color:
        out_img.colorspace_settings.name = 'Non-Color'
    out_img.pixels.foreach_set(np.clip(arr, 0.0, 1.0).astype(np.float32).ravel())
    out_img.filepath_raw = dst_path
    out_img.file_format = 'PNG'
    out_img.save()
    bpy.data.images.remove(out_img)

for job in jobs:
    diff = load_rgba_np(job['diff'], 1024, non_color=False)
    disp = load_rgba_np(job['disp'], 1024, non_color=True)
    nor = load_rgba_np(job['nor'], 1024, non_color=True)
    rgh = load_rgba_np(job['rgh'], 1024, non_color=True)

    tint = np.array(job['tint'], dtype=np.float32).reshape((1, 1, 3))
    gamma_lift = float(job.get('gamma_lift', 1.0))
    rgb = np.power(np.clip(diff[:, :, :3], 0.0, 1.0), gamma_lift)
    alb_ht = np.empty_like(diff)
    alb_ht[:, :, :3] = np.clip(rgb * tint, 0.0, 1.0)
    ht = 0.299 * disp[:, :, 0] + 0.587 * disp[:, :, 1] + 0.114 * disp[:, :, 2]
    alb_ht[:, :, 3] = np.clip(ht, 0.0, 1.0)
    save_rgba_np(job['name'] + '_alb_ht', alb_ht, job['out_alb'], non_color=False)

    nrm_rgh = np.empty_like(nor)
    nrm_rgh[:, :, :3] = np.clip(nor[:, :, :3], 0.0, 1.0)
    r_lum = 0.299 * rgh[:, :, 0] + 0.587 * rgh[:, :, 1] + 0.114 * rgh[:, :, 2]
    r_adj = np.clip(r_lum + float(job['rough_bias']), float(job['rough_min']), float(job['rough_max']))
    nrm_rgh[:, :, 3] = r_adj
    save_rgba_np(job['name'] + '_nrm_rgh', nrm_rgh, job['out_nrm'], non_color=True)
    print('PACKED', job['name'])
"""
    env = os.environ.copy()
    tmp_dir = r"G:\反重力\ai软件\tmp"
    os.makedirs(tmp_dir, exist_ok=True)
    env["TEMP"] = tmp_dir
    env["TMP"] = tmp_dir
    subprocess.run([BLENDER_EXE, "-b", "--python-expr", pack_expr, "--", json.dumps(jobs)], env=env, check=True)
    for job in jobs:
        for k in ("out_alb", "out_nrm"):
            p = job[k]
            assert os.path.exists(p) and os.path.getsize(p) > 4096, f"Missing {p}"
            print(f"TERRAIN_TEX {os.path.basename(p)} -> {os.path.getsize(p)//1024} KB")
    print("TERRAIN_PBR_PACKED_OK")


if __name__ == "__main__":
    main()
