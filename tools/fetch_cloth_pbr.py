#!/usr/bin/env python3
"""Download CC0 1K cloth, silk, and leather PBR textures from Poly Haven into G:/反重力/ai软件/3d_raw/pbr_textures/cloth/."""
import json
import os
import urllib.request

OUT_ROOT = r"G:\反重力\ai软件\3d_raw\pbr_textures\cloth"
ASSETS = [
    "caban",
    "denim_fabric_06",
    "crepe_satin",
    "fabric_pattern_05",
    "brown_leather",
    "fabric_leather_02",
]
MAP_KEYS = {
    "diff": ("Diffuse", "diff.jpg"),
    "nor_gl": ("nor_gl", "nor_gl.jpg"),
    "rough": ("Rough", "rough.jpg"),
}
HEADERS = {"User-Agent": "ShanHeJianXing/1.0"}


def fetch_json(url: str) -> dict:
    req = urllib.request.Request(url, headers=HEADERS)
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))


def download_file(url: str, dst: str) -> None:
    if os.path.exists(dst) and os.path.getsize(dst) > 4096:
        print(f"SKIP cached {dst}")
        return
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    req = urllib.request.Request(url, headers=HEADERS)
    with urllib.request.urlopen(req, timeout=60) as resp:
        data = resp.read()
    with open(dst, "wb") as f:
        f.write(data)
    print(f"SAVED {dst} ({len(data)//1024} KB)")


def find_map_url(files_data: dict, api_key: str) -> str:
    node = files_data.get(api_key)
    if not isinstance(node, dict):
        return ""
    res_node = node.get("1k") or node.get("2k")
    if not isinstance(res_node, dict):
        return ""
    fmt_node = res_node.get("jpg") or res_node.get("png")
    if isinstance(fmt_node, dict):
        return str(fmt_node.get("url", ""))
    return ""


def main() -> None:
    for aid in ASSETS:
        api_url = f"https://api.polyhaven.com/files/{aid}"
        try:
            data = fetch_json(api_url)
        except Exception as exc:
            print(f"FAIL API {aid}: {exc}")
            raise
        out_dir = os.path.join(OUT_ROOT, aid)
        os.makedirs(out_dir, exist_ok=True)
        for _tag, (api_key, fname) in MAP_KEYS.items():
            url = find_map_url(data, api_key)
            if not url:
                alts = {
                    "Diffuse": ("Diffuse", "col_01", "col_02", "col_03", "albedo", "Color", "diff"),
                    "nor_gl": ("nor_gl", "nor_dx", "Normal", "normal"),
                    "Rough": ("Rough", "rough", "Roughness", "arm"),
                }.get(api_key, (api_key,))
                for alt in alts:
                    url = find_map_url(data, alt)
                    if url:
                        break
            assert url, f"Missing {api_key} URL for {aid}: keys={list(data.keys())}"
            download_file(url, os.path.join(out_dir, fname))
    print("CLOTH_PBR_ALL_DOWNLOADED")


if __name__ == "__main__":
    main()
