#!/usr/bin/env python3
"""Download Blender 4.2 portable + open-source CC0/MIT 3D GLB assets to G:\\反重力\\ai软件\\"""

import concurrent.futures
import os
import shutil
import urllib.request
import zipfile

BASE = r"G:\反重力\ai软件"
BLENDER_DIR = os.path.join(BASE, "blender")
RAW_DIR = os.path.join(BASE, "3d_raw")
TMP_DIR = os.path.join(BASE, "tmp")

BLENDER_URLS = [
    "https://mirrors.tuna.tsinghua.edu.cn/blender/release/Blender4.2/blender-4.2.0-windows-x64.zip",
    "https://download.blender.org/release/Blender4.2/blender-4.2.0-windows-x64.zip",
]

M2M = "https://raw.githubusercontent.com/Mesh2Motion/mesh2motion-app/main/static/assets/"
QSHOW = "https://raw.githubusercontent.com/trebeljahr/quaternius-showcase/main/public/glb/"
CHER = "https://raw.githubusercontent.com/xyiqq/china-heritage-3d/main/public/models/"

ASSETS = {
    # Characters (66-bone rigged humanoids)
    "chars/jay.glb": M2M + "human/variations/jay.glb",
    "chars/sintel.glb": M2M + "human/variations/sintel.glb",
    "chars/sophia.glb": M2M + "human/variations/sophia.glb",
    "chars/base.glb": M2M + "human/variations/base.glb",
    # Mocap Animations (66-bone human)
    "anims/idle-sword.glb": M2M + "human/animations/idle-sword.glb",
    "anims/idle-a.glb": M2M + "human/animations/idle-a.glb",
    "anims/fighting-idle.glb": M2M + "human/animations/fighting-idle.glb",
    "anims/idle-lantern.glb": M2M + "human/animations/idle-lantern.glb",
    "anims/one-hand-weapon-idle.glb": M2M + "human/animations/one-hand-weapon-idle.glb",
    "anims/walk.glb": M2M + "human/animations/walk.glb",
    "anims/walk-female.glb": M2M + "human/animations/walk-female.glb",
    "anims/walk-relaxed.glb": M2M + "human/animations/walk-relaxed.glb",
    "anims/walk-large.glb": M2M + "human/animations/walk-large.glb",
    "anims/walk-cautious.glb": M2M + "human/animations/walk-cautious.glb",
    "anims/jog.glb": M2M + "human/animations/jog.glb",
    "anims/run-female.glb": M2M + "human/animations/run-female.glb",
    "anims/sprint.glb": M2M + "human/animations/sprint.glb",
    "anims/sword-regular-combo.glb": M2M + "human/animations/sword-regular-combo.glb",
    "anims/one-hand-slash-combo.glb": M2M + "human/animations/one-hand-slash-combo.glb",
    "anims/two-handed-horizontal-swing.glb": M2M + "human/animations/two-handed-horizontal-swing.glb",
    "anims/staff-combo.glb": M2M + "human/animations/staff-combo.glb",
    "anims/sword-attack.glb": M2M + "human/animations/sword-attack.glb",
    "anims/sword-block.glb": M2M + "human/animations/sword-block.glb",
    "anims/hit-chest.glb": M2M + "human/animations/hit-chest.glb",
    "anims/hit-head.glb": M2M + "human/animations/hit-head.glb",
    "anims/hit-knockback.glb": M2M + "human/animations/hit-knockback.glb",
    "anims/death-a.glb": M2M + "human/animations/death-a.glb",
    "anims/death-b.glb": M2M + "human/animations/death-b.glb",
    "anims/death-c.glb": M2M + "human/animations/death-c.glb",
    "anims/death-d.glb": M2M + "human/animations/death-d.glb",
    # Weapons
    "weapons/sword_E.glb": M2M + "props/sword_E.glb",
    "weapons/odache.glb": M2M + "props/odache.glb",
    "weapons/staff_B.glb": M2M + "props/staff_B.glb",
    "weapons/Katana.glb": QSHOW + "single_knight_pack/Katana.glb",
    "weapons/Club.glb": QSHOW + "single_knight_pack/Club.glb",
    # Ancient Chinese Architecture
    "arch/huanghelou.glb": CHER + "huanghelou.glb",
    "arch/gugong.glb": CHER + "gugong.glb",
    "arch/tiantan.glb": CHER + "tiantan.glb",
    "arch/tulou.glb": CHER + "tulou.glb",
    "arch/changcheng.glb": CHER + "changcheng.glb",
    # Nature & Village Props
    "nature/PineTree_1.glb": QSHOW + "nature_pack/PineTree_1.glb",
    "nature/PineTree_3.glb": QSHOW + "nature_pack/PineTree_3.glb",
    "nature/Willow_1.glb": QSHOW + "nature_pack/Willow_1.glb",
    "nature/Willow_3.glb": QSHOW + "nature_pack/Willow_3.glb",
    "nature/CommonTree_1.glb": QSHOW + "nature_pack/CommonTree_1.glb",
    "nature/Rock_Moss_1.glb": QSHOW + "nature_pack/Rock_Moss_1.glb",
    "nature/Rock_Moss_3.glb": QSHOW + "nature_pack/Rock_Moss_3.glb",
    "nature/Rock_Moss_5.glb": QSHOW + "nature_pack/Rock_Moss_5.glb",
    "nature/Bush_1.glb": QSHOW + "nature_pack/Bush_1.glb",
    "nature/Bamboo_3.glb": QSHOW + "crops_pack/Bamboo_3.glb",
    "nature/Bamboo_4.glb": QSHOW + "crops_pack/Bamboo_4.glb",
    "nature/Well.glb": QSHOW + "medieval_village_pack/Well.glb",
    "nature/MarketStand_1.glb": QSHOW + "medieval_village_pack/MarketStand_1.glb",
    "nature/Cart.glb": QSHOW + "medieval_village_pack/Cart.glb",
    "nature/Barrel.glb": QSHOW + "medieval_village_pack/Barrel.glb",
}


def download_file(url, dest):
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    if os.path.exists(dest) and os.path.getsize(dest) > 1024:
        return f"SKIP {os.path.basename(dest)} ({os.path.getsize(dest)//1024} KB)"
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    tmp = dest + ".part"
    with urllib.request.urlopen(req, timeout=120) as r, open(tmp, "wb") as f:
        shutil.copyfileobj(r, f, 256 * 1024)
    os.replace(tmp, dest)
    return f"OK   {os.path.basename(dest)} ({os.path.getsize(dest)//1024} KB)"


def find_blender_exe():
    for root, _dirs, files in os.walk(BLENDER_DIR):
        if "blender.exe" in files:
            return os.path.join(root, "blender.exe")
    return None


def ensure_blender():
    exe = find_blender_exe()
    if exe:
        print("Blender already installed:", exe)
        return exe
    os.makedirs(BLENDER_DIR, exist_ok=True)
    zip_path = os.path.join(BASE, "blender-4.2.0-windows-x64.zip")
    for url in BLENDER_URLS:
        try:
            print("Downloading Blender from:", url)
            download_file(url, zip_path)
            break
        except Exception as e:
            print("Mirror failed:", url, e)
            if os.path.exists(zip_path + ".part"):
                os.remove(zip_path + ".part")
    if not os.path.exists(zip_path):
        raise RuntimeError("Could not download Blender zip")
    print("Extracting Blender to:", BLENDER_DIR)
    with zipfile.ZipFile(zip_path, "r") as zf:
        zf.extractall(BLENDER_DIR)
    os.remove(zip_path)
    exe = find_blender_exe()
    print("Blender extracted:", exe)
    return exe


def main():
    os.makedirs(RAW_DIR, exist_ok=True)
    os.makedirs(TMP_DIR, exist_ok=True)
    usage = shutil.disk_usage(BASE)
    print(f"G: free space = {usage.free / (1024**3):.2f} GB")

    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        blender_fut = ex.submit(ensure_blender)
        asset_futs = {
            ex.submit(download_file, url, os.path.join(RAW_DIR, rel)): rel
            for rel, url in ASSETS.items()
        }
        for fut in concurrent.futures.as_completed(asset_futs):
            rel = asset_futs[fut]
            try:
                print(fut.result())
            except Exception as e:
                print("FAIL", rel, e)
        exe = blender_fut.result()
        print("Ready Blender:", exe)


if __name__ == "__main__":
    main()
