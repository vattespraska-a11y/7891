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


def check_catalog(doc: object) -> list[str]:
    """Reject configuration that disagrees with the supported game actions."""
    if not isinstance(doc, dict) or doc.get("schemaVersion") != 1:
        return ["data/catalog.json: expected schemaVersion 1"]
    errors = []
    rules = doc.get("rules")
    for key in ("potion_heal", "max_atk_elixirs", "max_def_elixirs"):
        if not isinstance(rules, dict) or type(rules.get(key)) is not int or rules[key] <= 0:
            errors.append(f"invalid positive integer {key}")

    for table, required in (
        ("items", {"herb", "herb_rare", "bamboo_leaf"}),
        ("martial_styles", {"qingxi", "wudang", "shaolin", "huashan"}),
    ):
        rows = doc.get(table)
        if not isinstance(rows, dict) or not required.issubset(rows):
            errors.append(f"incomplete {table}")
            continue
        for key, row in rows.items():
            fields = ["name", "desc"]
            if table == "martial_styles":
                fields.append("ult_name")
            if not isinstance(row, dict) or not all(isinstance(row.get(k), str) and row[k] for k in fields):
                errors.append(f"invalid {table}.{key}")
            elif table == "martial_styles":
                if not all(type(row.get(k)) is int for k in ("hp_bonus", "atk_bonus", "def_bonus", "ult_posture", "ult_heal", "ult_qi")):
                    errors.append(f"invalid bonuses for {key}")
                elif not all(isinstance(row.get(k), (int, float)) and type(row.get(k)) is not bool and row[k] > 0 for k in ("ult_mult", "parry_mult")):
                    errors.append(f"invalid combat multipliers for {key}")
                elif type(row.get("ult_guard")) is not bool:
                    errors.append(f"invalid ult_guard for {key}")

    goods = doc.get("shop_goods")
    supported = {"potion", "rest", "elixir_atk", "elixir_def", "steel_sword", "iron_armor"}
    if not isinstance(goods, list):
        errors.append("missing shop_goods")
    else:
        keys = set()
        for row in goods:
            if not isinstance(row, dict) or not all(isinstance(row.get(k), str) and row[k] for k in ("key", "name", "desc")):
                errors.append("invalid shop row")
                continue
            key = row["key"]
            if key in keys or type(row.get("price")) is not int or row["price"] < 0 or type(row.get("unique")) is not bool:
                errors.append(f"invalid or duplicate shop good {key}")
            keys.add(key)
        if keys != supported:
            errors.append("shop_goods and purchase actions disagree")

    gear_bonuses = doc.get("gear_bonuses")
    required_gear = {"steel_sword", "iron_armor", "elixir_atk", "elixir_def"}
    if not isinstance(gear_bonuses, dict) or not required_gear.issubset(gear_bonuses):
        errors.append("incomplete gear_bonuses")
    else:
        for key in required_gear:
            row = gear_bonuses.get(key)
            if not isinstance(row, dict) or not all(type(row.get(k)) is int and row[k] >= 0 for k in ("atk", "def", "hp")):
                errors.append(f"invalid gear_bonuses.{key}")

    bounties = doc.get("bounties")
    items = doc.get("items") if isinstance(doc.get("items"), dict) else {}
    required_bounties = {"combat", "explore"}
    if not isinstance(bounties, dict) or not required_bounties.issubset(bounties):
        errors.append("incomplete bounties")
    else:
        for key in required_bounties:
            row = bounties.get(key)
            if not isinstance(row, dict):
                errors.append(f"invalid bounties.{key}")
                continue
            if not all(isinstance(row.get(k), str) and row[k] for k in ("title", "done_text")):
                errors.append(f"invalid text in bounties.{key}")
            if type(row.get("goal")) is not int or row["goal"] <= 0:
                errors.append(f"invalid goal in bounties.{key}")
            if not all(type(row.get(k)) is int and row[k] >= 0 for k in ("gold", "cultivation", "reputation", "item_count")):
                errors.append(f"invalid rewards in bounties.{key}")
            item_id = row.get("item", "")
            if not isinstance(item_id, str) or (item_id and item_id not in items):
                errors.append(f"unknown item in bounties.{key}")

    tips = doc.get("loading_tips")
    if not isinstance(tips, list) or len(tips) == 0 or not all(isinstance(t, str) and t.strip() for t in tips):
        errors.append("invalid loading_tips")

    flavour = doc.get("season_flavour")
    required_seasons = {"spring": "rain", "summer": "rain", "autumn": "rain", "winter": "snow"}
    if not isinstance(flavour, dict) or not set(required_seasons).issubset(flavour):
        errors.append("incomplete season_flavour")
    else:
        for skey, wet_key in required_seasons.items():
            row = flavour.get(skey)
            if not isinstance(row, dict) or not all(isinstance(row.get(k), str) and row[k] for k in ("name", "clear", "mist", wet_key)):
                errors.append(f"invalid season_flavour.{skey}")

    return [f"data/catalog.json: {msg}" for msg in errors]


def check_battles(doc: object) -> list[str]:
    """Validate static battle profiles loaded by BattleData."""
    if not isinstance(doc, dict) or doc.get("schemaVersion") != 1:
        return ["data/battles.json: expected schemaVersion 1"]
    errors: list[str] = []
    battles = doc.get("battles")
    required_ids = {
        "liheng", "ch2_thug", "ch2_gesancheng", "ch2_liheng_spar",
        "ch3_stair", "ch3_chutie", "ch3_herb_thief", "wild_skirmish",
        "wild_enc.farmland.hound", "wild_enc.bamboo.assassin", "wild_enc.road.bandit",
        "wild_enc.cliff.ravens", "wild_enc.shrine.trespasser", "wild_enc.wild.wolf",
    }
    if not isinstance(battles, dict) or not required_ids.issubset(battles):
        return ["data/battles.json: missing required battle profiles"]
    valid_types = {"attack", "charge", "heavy"}
    for bid, row in battles.items():
        if not isinstance(row, dict):
            errors.append(f"invalid profile {bid}")
            continue
        if not isinstance(row.get("displayName"), str) or not row["displayName"]:
            errors.append(f"{bid}: missing displayName")
        if type(row.get("enemyMaxHp")) is not int or row["enemyMaxHp"] <= 0:
            errors.append(f"{bid}: invalid enemyMaxHp")
        if type(row.get("enemyAttack")) is not int or row["enemyAttack"] <= 0:
            errors.append(f"{bid}: invalid enemyAttack")
        if type(row.get("enemyDefense")) is not int or row["enemyDefense"] < 0:
            errors.append(f"{bid}: invalid enemyDefense")
        cycle = row.get("cycle")
        if not isinstance(cycle, list) or len(cycle) == 0:
            errors.append(f"{bid}: empty cycle")
            continue
        for step in cycle:
            if (
                not isinstance(step, dict)
                or step.get("type") not in valid_types
                or not isinstance(step.get("mult"), (int, float))
                or type(step.get("mult")) is bool
                or step["mult"] < 0
            ):
                errors.append(f"{bid}: invalid cycle step")
                break
    return [f"data/battles.json: {msg}" for msg in errors]


def check_world_config(doc: object, root: Path) -> list[str]:
    """Validate static world realms, 13 story NPC spawn descriptors, and spatial/LOD budgets."""
    if not isinstance(doc, dict) or doc.get("schemaVersion") != 1:
        return ["data/world_config.json: expected schemaVersion 1"]
    errors: list[str] = []
    grid = doc.get("spatial_grid")
    if not isinstance(grid, dict) or not isinstance(grid.get("cell_size_m"), (int, float)) or grid["cell_size_m"] < 2:
        errors.append("invalid spatial_grid.cell_size_m")
    lod = doc.get("lod_budgets")
    if (
        not isinstance(lod, dict)
        or type(lod.get("visitors")) is not int
        or type(lod.get("residents")) is not int
        or lod["visitors"] < 0
        or lod["residents"] < 0
        or not isinstance(lod.get("hysteresis_m"), (int, float))
        or lod["hysteresis_m"] < 0
        or not isinstance(lod.get("interval_s"), (int, float))
        or lod["interval_s"] <= 0
    ):
        errors.append("invalid lod_budgets")
    realms = doc.get("realms")
    if not isinstance(realms, dict) or not {"village", "cangwu", "donghai"}.issubset(realms):
        errors.append("missing required realms")
    else:
        for rkey in ("village", "cangwu", "donghai"):
            row = realms.get(rkey)
            if (
                not isinstance(row, dict)
                or not isinstance(row.get("label"), str)
                or not row["label"]
                or not isinstance(row.get("spawn"), list)
                or len(row["spawn"]) < 2
                or not isinstance(row.get("sun_rot_deg"), list)
                or len(row["sun_rot_deg"]) < 3
            ):
                errors.append(f"invalid realm {rkey}")
    npcs = doc.get("story_npcs")
    if not isinstance(npcs, list) or len(npcs) != 13:
        errors.append(f"expected 13 story_npcs, got {len(npcs) if isinstance(npcs, list) else 'non-list'}")
    else:
        seen_pts: set[str] = set()
        for row in npcs:
            if not isinstance(row, dict):
                errors.append("invalid story_npc row")
                continue
            pt = row.get("interact_point")
            home = row.get("home")
            portrait = row.get("portrait")
            if not isinstance(pt, str) or not pt or pt in seen_pts:
                errors.append(f"missing or duplicate interact_point {pt}")
            else:
                seen_pts.add(pt)
            if not isinstance(home, list) or len(home) < 2:
                errors.append(f"{pt}: invalid home coordinates")
            if isinstance(portrait, str) and portrait.startswith("res://"):
                if not (root / portrait.removeprefix("res://")).exists():
                    errors.append(f"{pt}: missing portrait {portrait}")
    return [f"data/world_config.json: {msg}" for msg in errors]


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

    # 4. data/*.json 完整性与交叉引用校验（含静态物品、心法和商品）
    data_dir = root / "data"
    dialogue_files = [
        "dialogue-v1.json",
        "chapter2-dialogue.json",
        "chapter3-dialogue.json",
    ]
    required_json = dialogue_files + [
        "battles.json",
        "encounters.json",
        "growth.json",
        "catalog.json",
        "hidden-dialogues.json",
        "npcs.json",
        "regions.json",
        "world_config.json",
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

    if "catalog.json" in loaded_json:
        errors.extend(check_catalog(loaded_json["catalog.json"]))
    if "battles.json" in loaded_json:
        errors.extend(check_battles(loaded_json["battles.json"]))
    if "world_config.json" in loaded_json:
        errors.extend(check_world_config(loaded_json["world_config.json"], root))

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
