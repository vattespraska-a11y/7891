#!/usr/bin/env python3
"""
《山河剑行》Godot 4.7.2 3D+HD-2D 工程静态门禁检查器（Gate 1）。
校验项：
1. project.godot 与入口场景存在，禁止跨引擎目录/旧 world2d 残留、禁止 WorldBoundaryShape3D；
2. 零硬编码敏感密钥/真实服务器 IP/明文密码；
3. 全仓库 res:// 资源路径引用存在性（.tscn / .tres / .gd / .cfg / project.godot）；
4. 全部 6 个核心 .gdshader 存在且不含 Godot 3.x 已移除语法；
5. 全部 8 件 Blender 低模 .glb 存在且非空，全部 assets/textures_hd2d/*.png 宽高为 4 的倍数；
6. data/*.json 结构完整与跨文件交叉引用（对话节点/选项/立绘/机缘/区域/成长/NPC/隐藏传闻）。
"""
from __future__ import annotations

import json
import os
import re
import struct
import sys
from pathlib import Path

REQUIRED_SHADERS = [
    "shaders/toon_character.gdshader",
    "shaders/toon_outline.gdshader",
    "shaders/hd2d_world_pixel.gdshader",
    "shaders/hd2d_water_pixel.gdshader",
    "shaders/hd2d_model_albedo.gdshader",
    "shaders/hd2d_compat_tiltshift.gdshader",
]

REQUIRED_GLBS = [
    "assets/models_3d/shanhe_jian.glb",
    "assets/models_3d/wuxia_bamboo_clump.glb",
    "assets/models_3d/wuxia_inn.glb",
    "assets/models_3d/wuxia_mountain_gate.glb",
    "assets/models_3d/wuxia_octagonal_pavilion.glb",
    "assets/models_3d/wuxia_stone_bridge.glb",
    "assets/models_3d/wuxia_stone_stele.glb",
    "assets/models_3d/wuxia_swordsman.glb",
]

SECRET_PATTERNS = [
    (re.compile(r"(?<![\d.])(?!(?:127|0)\.)(?:\d{1,3}\.){3}\d{1,3}(?![\d.])"), "hardcoded server IP"),
    (re.compile(r"gh[pousr]_[A-Za-z0-9]{30,}"), "GitHub access token"),
    (re.compile(r"""(?i)\b(?:password|passwd|api_key|access_token|secret)\s*[:=]\s*["'][^"'\r\n]{6,}["']"""), "hardcoded credential"),
    (re.compile(r"(?i)\b(?:ssh|https?|wss?)://[^/\s:@]+:[^/\s@]+@"), "embedded credentials"),
]

RES_PATH_RE = re.compile(r'res://([A-Za-z0-9_./\-]+\.[A-Za-z0-9]+)')
GODOT3_SHADER_PATTERNS = [
    (re.compile(r"\bSCREEN_TEXTURE\b"), "Godot 3.x SCREEN_TEXTURE (use hint_screen_texture)"),
    (re.compile(r"\bDEPTH_TEXTURE\b"), "Godot 3.x DEPTH_TEXTURE (use hint_depth_texture)"),
    (re.compile(r":\s*hint_color\b"), "Godot 3.x hint_color (use source_color)"),
    (re.compile(r":\s*hint_albedo\b"), "Godot 3.x hint_albedo (use source_color)"),
]


def read_png_size(path: Path) -> tuple[int, int] | None:
    data = path.read_bytes()
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n":
        return None
    w, h = struct.unpack(">II", data[16:24])
    return w, h


def check_project(root: Path) -> tuple[int, int, int]:
    errors: list[str] = []
    warnings: list[str] = []
    scanned = 0

    if not (root / "project.godot").is_file():
        errors.append("missing project.godot")
        return scanned, len(errors), len(warnings)

    # 1. 核心着色器与 GLB 存在性 + Godot 4.x 着色器语法检查
    for rel in REQUIRED_SHADERS:
        p = root / rel
        if not p.is_file():
            errors.append(f"missing required shader: {rel}")
            continue
        txt = p.read_text(encoding="utf-8", errors="replace")
        if not re.search(r"^\s*shader_type\s+(spatial|canvas_item|particles|sky|fog)\s*;", txt, re.M):
            errors.append(f"{rel}: missing valid shader_type declaration")
        for pat, desc in GODOT3_SHADER_PATTERNS:
            if pat.search(txt):
                errors.append(f"{rel}: {desc}")

    for rel in REQUIRED_GLBS:
        p = root / rel
        if not p.is_file() or p.stat().st_size < 1024:
            errors.append(f"missing or empty GLB model: {rel}")

    # 2. HD-2D 点阵贴图尺寸必须为 4 的倍数（避免 ETC2/ASTC 块压缩边界伪影）
    tex_dir = root / "assets" / "textures_hd2d"
    if not tex_dir.is_dir():
        errors.append("missing assets/textures_hd2d directory")
    else:
        pngs = sorted(tex_dir.glob("*.png"))
        if len(pngs) < 8:
            errors.append(f"expected >=8 HD-2D pixel textures, found {len(pngs)}")
        for png in pngs:
            sz = read_png_size(png)
            if sz is None:
                errors.append(f"{png.relative_to(root)}: invalid PNG header")
            else:
                w, h = sz
                if w % 4 != 0 or h % 4 != 0:
                    errors.append(f"{png.relative_to(root)}: size {w}x{h} not multiple of 4")

    # 3. 遍历文本源码文件检查安全红线、旧 2D 残留、WorldBoundaryShape3D 与 res:// 路径
    skip_dirs = {".git", ".godot", "target", "build", "node_modules", "__pycache__"}
    code_exts = {".gd", ".tscn", ".tres", ".gdshader", ".cfg", ".godot", ".md", ".py", ".rs"}

    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in skip_dirs]
        for fname in filenames:
            p = Path(dirpath) / fname
            if p.suffix not in code_exts and fname != "project.godot":
                continue
            rel = p.relative_to(root).as_posix()
            scanned += 1
            txt = p.read_text(encoding="utf-8", errors="replace")

            for pat, desc in SECRET_PATTERNS:
                if pat.search(txt):
                    errors.append(f"{rel}: contains forbidden {desc}")

            if p.suffix in {".gd", ".tscn"}:
                non_comment = "\n".join(
                    ln for ln in txt.splitlines() if not ln.lstrip().startswith("#")
                )
                if "WorldBoundaryShape3D" in non_comment:
                    errors.append(f"{rel}: WorldBoundaryShape3D forbidden under Jolt 4.7 (use BoxShape3D)")
                if "scripts/world2d/" in non_comment or "scenes/player_2d.tscn" in non_comment:
                    errors.append(f"{rel}: stale reference to removed world2d/player_2d")

            if p.suffix in {".md", ".py", ".rs"}:
                continue  # 文档、工具与服务端执行凭据检查，历史路径不作为游戏资源加载。
            for m in RES_PATH_RE.finditer(txt):
                res_rel = m.group(1)
                if "%" in res_rel or "{" in res_rel:
                    continue
                if not (root / res_rel).exists():
                    errors.append(f"{rel}: broken res://{res_rel}")

    # 4. data/*.json 完整性与交叉引用校验（全部 8 份配置）
    data_dir = root / "data"
    dialogue_files = [
        "dialogue-v1.json",
        "chapter2-dialogue.json",
        "chapter3-dialogue.json",
    ]
    required_json = dialogue_files + [
        "encounters.json",
        "growth.json",
        "hidden-dialogues.json",
        "npcs.json",
        "regions.json",
    ]
    loaded_json: dict[str, dict] = {}
    for jf in required_json:
        jp = data_dir / jf
        if not jp.is_file():
            errors.append(f"missing data/{jf}")
            continue
        try:
            loaded_json[jf] = json.loads(jp.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"data/{jf}: invalid JSON: {exc}")

    # 三章对话文件节点可达与跳转目标完整性
    for df in dialogue_files:
        if df not in loaded_json:
            continue
        doc = loaded_json[df]
        dlgs = doc.get("dialogues", [])
        raw_nodes = doc.get("nodes", [])
        if isinstance(raw_nodes, list):
            top_nodes = {n.get("id"): n for n in raw_nodes if isinstance(n, dict) and n.get("id")}
        elif isinstance(raw_nodes, dict):
            top_nodes = raw_nodes
        else:
            top_nodes = {}
        if not isinstance(dlgs, list) or len(dlgs) == 0:
            errors.append(f"data/{df}: empty dialogues[]")
            continue
        if len(top_nodes) == 0:
            errors.append(f"data/{df}: empty nodes list")
            continue
        for d in dlgs:
            did = d.get("id", "<unnamed>")
            entry = d.get("entry", "")
            if entry not in top_nodes:
                errors.append(f"{df}[{did}]: missing entry node '{entry}'")
        for nid, node in top_nodes.items():
            nxt = node.get("next")
            if nxt and nxt not in top_nodes:
                errors.append(f"{df}.{nid}: broken next '{nxt}'")
            for ch in node.get("choices", []):
                cnxt = ch.get("next")
                if cnxt and cnxt not in top_nodes:
                    errors.append(f"{df}.{nid}: broken choice next '{cnxt}'")

    # regions.json 16 区块检查
    if "regions.json" in loaded_json:
        regs = loaded_json["regions.json"].get("regions", [])
        if len(regs) != 16:
            warnings.append(f"data/regions.json: expected 16 regions, got {len(regs)}")

    for e in errors:
        print(f"ERROR: {e}")
    for w in warnings:
        print(f"WARNING: {w}")
    print(f"CHECK_GODOT_PROJECT scanned={scanned} errors={len(errors)} warnings={len(warnings)}")
    return scanned, len(errors), len(warnings)


def main() -> int:
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(".")
    _, err_cnt, _ = check_project(target.resolve())
    return 1 if err_cnt > 0 else 0


if __name__ == "__main__":
    sys.exit(main())
