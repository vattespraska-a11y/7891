# -*- coding: utf-8 -*-
"""
《山河剑行》 UE 5.9 DataTable 数据导出脚本 (export_ue_datatables.py)

纯 Python 3 实现（无 UE 运行时依赖），将仓库根目录 data/*.json 清洗、合并并转换为
Unreal Engine 5.9 UDataTable 原生 JSON 数组格式，输出至 ue5_mmoarpg/DataTables/。

所有字段名严格对齐 ue5_mmoarpg/Source_MMO_Ref/ShanheDataTables.h 中的 FTableRowBase 结构体，
并自动完成：
  1. 三章剧情（dialogue-v1 + chapter2-dialogue + chapter3-dialogue）按规则合并与交互点覆盖。
  2. 区域坐标由米制 (X, Z) 转换为 Unreal 厘米制 (X*100, Y=Z*100)。
  3. 角色立绘统一映射到 UE 内容路径 /Game/Shanhe/UI/Portraits/<Asset>.<Asset>。

运行方式:
  python ue5_mmoarpg/Scripts/export_ue_datatables.py
"""

from __future__ import annotations

import json
import os
import re
from pathlib import Path
from typing import Any, Dict, List


SCRIPT_DIR = Path(__file__).resolve().parent
UE_PROJECT_DIR = SCRIPT_DIR.parent
REPO_ROOT = UE_PROJECT_DIR.parent
DATA_DIR = REPO_ROOT / "data"
ASSETS_PORTRAITS_DIR = REPO_ROOT / "assets" / "portraits"
OUT_DIR = UE_PROJECT_DIR / "DataTables"

PORTRAIT_GAME_DIR = "/Game/Shanhe/UI/Portraits"
UNKNOWN_PORTRAIT_OBJ = f"{PORTRAIT_GAME_DIR}/unknown_portrait.unknown_portrait"


def _load_json(path: Path) -> Dict[str, Any]:
    with path.open("r", encoding="utf-8") as f:
        return json.load(f)


def _write_datatable_json(filename: str, rows: List[Dict[str, Any]]) -> Path:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    out_path = OUT_DIR / filename
    with out_path.open("w", encoding="utf-8") as f:
        json.dump(rows, f, ensure_ascii=False, indent=2)
        f.write("\n")
    return out_path


def _compact_json(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def _available_portraits() -> set[str]:
    if not ASSETS_PORTRAITS_DIR.is_dir():
        return set()
    return {p.stem for p in ASSETS_PORTRAITS_DIR.glob("*.png")}


def _portrait_ue_object_path(raw: str, available: set[str]) -> str:
    """将 /Game/Shanhe/UI/Portraits/xxx 或名称规范化为 UE SoftObjectPath。"""
    if not raw:
        return ""
    m = re.search(r"([A-Za-z0-9_]+)(?:\.png)?$", raw)
    if not m:
        return UNKNOWN_PORTRAIT_OBJ
    stem = m.group(1)
    if stem in available:
        return f"{PORTRAIT_GAME_DIR}/{stem}.{stem}"
    return UNKNOWN_PORTRAIT_OBJ


def _hex_to_linear_color(hex_str: str) -> Dict[str, float]:
    """将 #RRGGBB 转为 UE FLinearColor (近似 sRGB->Linear 转换)。"""
    s = hex_str.lstrip("#")
    if len(s) != 6:
        return {"R": 1.0, "G": 1.0, "B": 1.0, "A": 1.0}
    r, g, b = (int(s[i : i + 2], 16) / 255.0 for i in (0, 2, 4))

    def to_lin(c: float) -> float:
        return round(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4, 5)

    return {"R": to_lin(r), "G": to_lin(g), "B": to_lin(b), "A": 1.0}


def export_growth() -> int:
    src = _load_json(DATA_DIR / "growth.json")
    bands = src.get("levelBands", [])

    def find_band(lvl: int) -> tuple[str, str]:
        for b in bands:
            if b["min"] <= lvl <= b["max"]:
                return b["id"], b["label"]
        return "21-30", "山海深处"

    rows: List[Dict[str, Any]] = []
    for item in src.get("levels", []):
        lvl = int(item["level"])
        band_id, band_label = find_band(lvl)
        rows.append(
            {
                "Name": f"Lv_{lvl:02d}",
                "Level": lvl,
                "Realm": str(item["realm"]),
                "XpToNext": int(item["xpToNext"]),
                "LevelBandId": band_id,
                "LevelBandLabel": band_label,
            }
        )
    _write_datatable_json("DT_ShanheGrowth.json", rows)
    return len(rows)


def export_encounters() -> int:
    src = _load_json(DATA_DIR / "encounters.json")
    rows: List[Dict[str, Any]] = []
    for enc in src.get("encounters", []):
        payload = enc.get("payload", {})
        rows.append(
            {
                "Name": str(enc["id"]),
                "Kind": str(enc.get("kind", "event")),
                "Rarity": str(enc.get("rarity", "common")),
                "Weight": int(enc.get("weight", 1)),
                "RegionTags": [str(t) for t in enc.get("region_tags", [])],
                "LevelBand": str(enc.get("level_band", "1-10")),
                "TriggerType": str(enc.get("trigger", "interact")),
                "TriggerValue": str(enc.get("trigger_value", "")),
                "CooldownMinutes": int(enc.get("cooldown_minutes", 24)),
                "Title": str(payload.get("title", "")),
                "Prompt": str(payload.get("prompt", "")),
                "CultivationReward": int(payload.get("cultivation", 0)),
                "HpDelta": int(payload.get("hp_delta", 0)),
                "RewardItemId": str(payload.get("item", "")),
                "RewardItemCount": int(payload.get("item_count", 0)),
                "LoreId": str(payload.get("lore_id", "")),
                "NarrativeText": str(payload.get("text", "")),
            }
        )
    _write_datatable_json("DT_ShanheEncounters.json", rows)
    return len(rows)


def export_npcs(available_portraits: set[str]) -> Dict[str, int]:
    src = _load_json(DATA_DIR / "npcs.json")

    id_rows: List[Dict[str, Any]] = []
    for ident in src.get("identities", []):
        id_rows.append(
            {
                "Name": str(ident["id"]),
                "Label": str(ident["label"]),
                "CharacterTemplateId": str(ident["sprite"]),
                "TintColor": _hex_to_linear_color(str(ident.get("tint", "#ffffff"))),
                "HeightCm": round(float(ident.get("height_m", 1.7)) * 100.0, 2),
                "PortraitTexture": _portrait_ue_object_path(str(ident.get("portrait", "")), available_portraits),
                "VoicePersonality": str(ident.get("voice", "plain")),
            }
        )
    _write_datatable_json("DT_ShanheNpcIdentities.json", id_rows)

    pers_rows: List[Dict[str, Any]] = []
    for pers in src.get("personalities", []):
        pers_rows.append(
            {
                "Name": str(pers["id"]),
                "Label": str(pers["label"]),
                "Greetings": [str(g) for g in pers.get("greetings", [])],
                "IdleLines": [str(line) for line in pers.get("idle", [])],
            }
        )
    _write_datatable_json("DT_ShanheNpcPersonalities.json", pers_rows)

    place_rows: List[Dict[str, Any]] = []
    for pl in src.get("placement", []):
        region_id = str(pl["region"])
        place_rows.append(
            {
                "Name": region_id,
                "RegionId": region_id,
                "NpcCount": int(pl["count"]),
            }
        )
    _write_datatable_json("DT_ShanheNpcPlacements.json", place_rows)

    return {
        "DT_ShanheNpcIdentities": len(id_rows),
        "DT_ShanheNpcPersonalities": len(pers_rows),
        "DT_ShanheNpcPlacements": len(place_rows),
    }


def export_regions() -> int:
    src = _load_json(DATA_DIR / "regions.json")
    rows: List[Dict[str, Any]] = []
    for reg in src.get("regions", []):
        chunk = reg.get("chunk", [0, 0])
        palette = reg.get("palette", {})
        pois_cm = [
            {"X": round(float(pt[0]) * 100.0, 1), "Y": round(float(pt[1]) * 100.0, 1)}
            for pt in reg.get("pois", [])
        ]
        tint_raw = palette.get("tint", [1.0, 1.0, 1.0])
        rows.append(
            {
                "Name": str(reg["id"]),
                "DisplayName": str(reg["name"]),
                "ChunkX": int(chunk[0]),
                "ChunkY": int(chunk[1]),
                "FeatureType": str(reg.get("feature", "")),
                "Tags": [str(t) for t in reg.get("tags", [])],
                "GrassPrimaryColor": _hex_to_linear_color(str(palette.get("grassA", "#66723d"))),
                "DirtPrimaryColor": _hex_to_linear_color(str(palette.get("dirtA", "#a98d65"))),
                "StoneColor": _hex_to_linear_color(str(palette.get("stone", "#948978"))),
                "RegionTint": {
                    "R": float(tint_raw[0]),
                    "G": float(tint_raw[1]),
                    "B": float(tint_raw[2]),
                    "A": 1.0,
                },
                "PoiLocationsCm": pois_cm,
            }
        )
    _write_datatable_json("DT_ShanheRegions.json", rows)
    return len(rows)


def export_hidden_dialogues() -> int:
    src = _load_json(DATA_DIR / "hidden-dialogues.json")
    rows: List[Dict[str, Any]] = []
    for rec in src.get("records", []):
        rows.append(
            {
                "Name": str(rec["id"]),
                "IdentityId": str(rec["identity"]),
                "RegionId": str(rec["region"]),
                "Priority": int(rec.get("priority", 0)),
                "ConditionsJson": _compact_json(rec.get("conditions", {})),
                "Lines": [str(line) for line in rec.get("lines", [])],
                "SetFlagsJson": _compact_json(rec.get("setFlags", {})),
            }
        )
    _write_datatable_json("DT_ShanheHiddenDialogues.json", rows)
    return len(rows)


def export_dialogues(available_portraits: set[str]) -> Dict[str, int]:
    chapter_files = [
        ("ch1", DATA_DIR / "dialogue-v1.json"),
        ("ch2", DATA_DIR / "chapter2-dialogue.json"),
        ("ch3", DATA_DIR / "chapter3-dialogue.json"),
    ]

    merged_speakers: Dict[str, Dict[str, Any]] = {}
    merged_points: Dict[str, List[str]] = {}
    merged_dialogues: Dict[str, Dict[str, Any]] = {}
    merged_nodes: Dict[str, Dict[str, Any]] = {}

    for chapter_tag, fpath in chapter_files:
        doc = _load_json(fpath)

        for sp_id, sp_info in doc.get("speakers", {}).items():
            merged_speakers[sp_id] = sp_info

        for pt_id, pt_val in doc.get("interactionPoints", {}).items():
            ids = pt_val.get("dialogues", []) if isinstance(pt_val, dict) else pt_val
            merged_points[pt_id] = [str(x) for x in ids]

        for dlg in doc.get("dialogues", []):
            entry = dict(dlg)
            entry["_chapter"] = chapter_tag
            merged_dialogues[str(dlg["id"])] = entry

        for node in doc.get("nodes", []):
            entry = dict(node)
            entry["_chapter"] = chapter_tag
            merged_nodes[str(node["id"])] = entry

    # 1) Speakers DataTable
    speaker_rows: List[Dict[str, Any]] = []
    for sp_id, info in merged_speakers.items():
        if sp_id == "narrator":
            portrait_obj = ""
        else:
            candidate = f"{sp_id}_portrait"
            portrait_obj = (
                f"{PORTRAIT_GAME_DIR}/{candidate}.{candidate}"
                if candidate in available_portraits
                else UNKNOWN_PORTRAIT_OBJ
            )
        expressions = list(info.get("portraits", {}).keys()) if isinstance(info.get("portraits"), dict) else ["default"]
        speaker_rows.append(
            {
                "Name": sp_id,
                "DisplayName": str(info.get("displayName", sp_id)),
                "AppearanceDesc": str(info.get("appearance", "")),
                "PanelSide": str(info.get("panelSide", "right")),
                "DefaultPortrait": portrait_obj,
                "Expressions": [str(e) for e in expressions],
            }
        )
    _write_datatable_json("DT_ShanheDialogueSpeakers.json", speaker_rows)

    # 2) InteractionPoints DataTable
    point_rows: List[Dict[str, Any]] = []
    for pt_id, dlg_ids in merged_points.items():
        scene_id = pt_id.split(".", 1)[0] if "." in pt_id else ""
        point_rows.append(
            {
                "Name": pt_id,
                "SceneId": scene_id,
                "DialogueIds": dlg_ids,
            }
        )
    _write_datatable_json("DT_ShanheDialoguePoints.json", point_rows)

    # 3) Dialogues DataTable
    dialogue_rows: List[Dict[str, Any]] = []
    for dlg_id, dlg in merged_dialogues.items():
        trig = dlg.get("trigger", {})
        dialogue_rows.append(
            {
                "Name": dlg_id,
                "Chapter": str(dlg["_chapter"]),
                "TriggerScene": str(trig.get("scene", "")),
                "TriggerPoint": str(trig.get("point", "")),
                "EntryNodeId": str(dlg["entry"]),
                "bReplayable": bool(dlg.get("replayable", False)),
                "ConditionsJson": _compact_json(dlg.get("conditions", [])),
                "DesignNote": str(dlg.get("note", "")),
            }
        )
    _write_datatable_json("DT_ShanheDialogues.json", dialogue_rows)

    # 4) DialogueNodes DataTable
    node_rows: List[Dict[str, Any]] = []
    for node_id, node in merged_nodes.items():
        node_rows.append(
            {
                "Name": node_id,
                "Chapter": str(node["_chapter"]),
                "DialogueId": str(node.get("dialogue", "")),
                "SpeakerId": str(node.get("speaker", "")),
                "NameOverride": str(node.get("nameOverride") or ""),
                "Expression": str(node.get("expression") or "default"),
                "LocKey": str(node.get("locKey", "")),
                "Text": str(node.get("text", "")),
                "NextNodeId": str(node.get("next") or ""),
                "bIsEnd": bool(node.get("end", False)),
                "ConditionsJson": _compact_json(node.get("conditions", [])),
                "ChoicesJson": _compact_json(node.get("choices", [])),
                "SetFlagsJson": _compact_json(node.get("setFlags", {})),
                "EffectsJson": _compact_json(node.get("effects", [])),
            }
        )
    _write_datatable_json("DT_ShanheDialogueNodes.json", node_rows)

    return {
        "DT_ShanheDialogueSpeakers": len(speaker_rows),
        "DT_ShanheDialoguePoints": len(point_rows),
        "DT_ShanheDialogues": len(dialogue_rows),
        "DT_ShanheDialogueNodes": len(node_rows),
    }


def export_all() -> Dict[str, int]:
    available_portraits = _available_portraits()
    counts: Dict[str, int] = {}
    counts["DT_ShanheGrowth"] = export_growth()
    counts["DT_ShanheEncounters"] = export_encounters()
    counts.update(export_npcs(available_portraits))
    counts["DT_ShanheRegions"] = export_regions()
    counts["DT_ShanheHiddenDialogues"] = export_hidden_dialogues()
    counts.update(export_dialogues(available_portraits))

    # 生成清单方便 UE 导入脚本与 CI 核对
    manifest = {
        "schemaVersion": 1,
        "engine": "UnrealEngine 5.9",
        "sourceDir": "data/",
        "tables": counts,
    }
    with (OUT_DIR / "manifest.json").open("w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
        f.write("\n")
    return counts


def main() -> None:
    counts = export_all()
    total = sum(counts.values())
    summary = " ".join(f"{k}={v}" for k, v in counts.items())
    print(f"UE5_EXPORT_DATATABLES_OK tables={len(counts)} total_rows={total} {summary}")


if __name__ == "__main__":
    main()
