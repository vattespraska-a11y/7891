# -*- coding: utf-8 -*-
"""
《山河剑行》 UE 5.9 数据迁移与 C++ 结构体契约离线验证脚本 (test_data_migration.py)

可在任意装有 Python 3 的环境（含 Termux / Linux / Windows CI）直接运行，无需 UE 编辑器：
  python ue5_mmoarpg/Scripts/test_data_migration.py

校验项：
  1. 重新运行 export_ue_datatables 确认幂等导出无异常。
  2. 所有 data/*.json 与 ue5_mmoarpg/DataTables/DT_*.json 语法合法且零 res:// 残留。
  3. 每一张 DataTable 的 Row Name 非空且全局唯一。
  4. 跨表引用完整性：
     - NPC 身份立绘 & 剧情说话人立绘引用的贴图在 assets/portraits/ 中真实存在；
     - NPC 性格 ID 存在于 DT_ShanheNpcPersonalities；
     - NPC 区域配额 & 隐藏对话引用的 RegionId 存在于 DT_ShanheRegions；
     - 隐藏对话的 setFlags 全部位于 dlg.hidden.* 命名空间；
     - 交互点引用的全部 DialogueId 存在于 DT_ShanheDialogues；
     - 所有对话的 EntryNodeId、节点的 NextNodeId 与 Choices[].next 均指向真实节点；
     - 所有节点的 SpeakerId 存在于 DT_ShanheDialogueSpeakers。
  5. 静态 C++ ↔ JSON 1:1 字段对齐检查：解析 ShanheDataTables.h 中所有 FShanhe*Row
     结构体字段，确认每张 DT_*.json 的字段集合与对应 C++ USTRUCT 完全一致。
  6. Python 语法编译检查：py_compile 校验 ue5_mmoarpg/Scripts/*.py。
"""

from __future__ import annotations

import json
import py_compile
import re
import sys
from pathlib import Path
from typing import Dict, List, Set

SCRIPT_DIR = Path(__file__).resolve().parent
UE_PROJECT_DIR = SCRIPT_DIR.parent
REPO_ROOT = UE_PROJECT_DIR.parent
DATA_DIR = REPO_ROOT / "data"
DT_DIR = UE_PROJECT_DIR / "DataTables"
PORTRAITS_DIR = REPO_ROOT / "assets" / "portraits"
CPP_DT_HEADER = UE_PROJECT_DIR / "Source_MMO_Ref" / "ShanheDataTables.h"

sys.path.insert(0, str(SCRIPT_DIR))
import export_ue_datatables  # noqa: E402

TABLE_TO_STRUCT: Dict[str, str] = {
    "DT_ShanheGrowth": "FShanheGrowthRow",
    "DT_ShanheEncounters": "FShanheEncounterRow",
    "DT_ShanheNpcIdentities": "FShanheNpcIdentityRow",
    "DT_ShanheNpcPersonalities": "FShanheNpcPersonalityRow",
    "DT_ShanheNpcPlacements": "FShanheNpcPlacementRow",
    "DT_ShanheRegions": "FShanheRegionRow",
    "DT_ShanheHiddenDialogues": "FShanheHiddenDialogueRow",
    "DT_ShanheDialogueSpeakers": "FShanheDialogueSpeakerRow",
    "DT_ShanheDialoguePoints": "FShanheDialoguePointRow",
    "DT_ShanheDialogues": "FShanheDialogueEntryRow",
    "DT_ShanheDialogueNodes": "FShanheDialogueNodeRow",
}


def _load_dt(name: str) -> List[dict]:
    path = DT_DIR / f"{name}.json"
    assert path.is_file(), f"Missing DataTable JSON: {path}"
    rows = json.loads(path.read_text(encoding="utf-8"))
    assert isinstance(rows, list) and len(rows) > 0, f"{name} must be non-empty JSON array"
    seen: Set[str] = set()
    for i, row in enumerate(rows):
        key = row.get("Name")
        assert isinstance(key, str) and key.strip(), f"{name}[{i}] missing Name"
        assert key not in seen, f"{name} duplicate row Name: {key}"
        seen.add(key)
    return rows


def _parse_cpp_struct_fields(header_path: Path) -> Dict[str, Set[str]]:
    text = header_path.read_text(encoding="utf-8")
    struct_re = re.compile(
        r"struct\s+(?:SHANHEMMO_API\s+)?(FShanhe\w+Row)\s*:\s*public\s+FTableRowBase\s*\{(.*?)\};",
        re.S,
    )
    field_re = re.compile(
        r"UPROPERTY\([^\)]*\)\s*[A-Za-z0-9_<>:\s]+?\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?:=[^;]+)?;"
    )
    result: Dict[str, Set[str]] = {}
    for m in struct_re.finditer(text):
        sname, body = m.group(1), m.group(2)
        fields = set(field_re.findall(body))
        result[sname] = fields
    return result


def run_all_checks() -> None:
    passed = 0

    # 1. 幂等导出
    counts = export_ue_datatables.export_all()
    assert len(counts) == len(TABLE_TO_STRUCT), f"Expected {len(TABLE_TO_STRUCT)} tables, got {len(counts)}"
    passed += 1

    # 2. 零 res:// 残留检查（data/ 与 ue5_mmoarpg/DataTables/）
    for folder in (DATA_DIR, DT_DIR):
        for p in sorted(folder.glob("*.json")):
            raw = p.read_text(encoding="utf-8")
            assert "res://" not in raw, f"Found Godot res:// leftover in {p}"
            json.loads(raw)
    assert not (UE_PROJECT_DIR / ".gdignore").exists(), "Leftover ue5_mmoarpg/.gdignore still exists"
    passed += 1

    # 3. 读取并校验所有表 Row Name 唯一性
    tables = {name: _load_dt(name) for name in TABLE_TO_STRUCT}
    passed += 1

    # 4. 立绘资产磁盘存在性检查
    portrait_stems = {p.stem for p in PORTRAITS_DIR.glob("*.png")}
    for table_name, field in (
        ("DT_ShanheNpcIdentities", "PortraitTexture"),
        ("DT_ShanheDialogueSpeakers", "DefaultPortrait"),
    ):
        for row in tables[table_name]:
            val = row[field]
            if not val:
                continue
            m = re.match(r"^/Game/Shanhe/UI/Portraits/([A-Za-z0-9_]+)\.\1$", val)
            assert m, f"{table_name}.{row['Name']}.{field} invalid UE SoftObjectPath: {val}"
            assert m.group(1) in portrait_stems, f"Portrait PNG missing on disk for {val}"
    passed += 1

    # 5. NPC 与区域跨表引用
    personalities = {r["Name"] for r in tables["DT_ShanheNpcPersonalities"]}
    identities = {r["Name"] for r in tables["DT_ShanheNpcIdentities"]}
    regions = {r["Name"] for r in tables["DT_ShanheRegions"]}

    for row in tables["DT_ShanheNpcIdentities"]:
        assert row["VoicePersonality"] in personalities, f"Unknown personality: {row['VoicePersonality']}"
        assert 120.0 <= row["HeightCm"] <= 220.0, f"Abnormal NPC height cm: {row['HeightCm']}"

    for row in tables["DT_ShanheNpcPlacements"]:
        assert row["RegionId"] in regions, f"Unknown placement region: {row['RegionId']}"
    passed += 1

    # 6. 隐藏对话契约（dlg.hidden.* 命名空间 + 身份/区域存在）
    for row in tables["DT_ShanheHiddenDialogues"]:
        assert row["IdentityId"] in identities, f"Hidden dialogue unknown identity: {row['IdentityId']}"
        assert row["RegionId"] in regions, f"Hidden dialogue unknown region: {row['RegionId']}"
        flags = json.loads(row["SetFlagsJson"])
        for k in flags:
            assert k.startswith("dlg.hidden."), f"Hidden dialogue flag outside dlg.hidden.*: {k}"
        json.loads(row["ConditionsJson"])
    passed += 1

    # 7. 剧情图引用完整性（交互点 -> 对话 -> 入口/跳转/选项节点 -> 说话人）
    speakers = {r["Name"] for r in tables["DT_ShanheDialogueSpeakers"]}
    dialogues = {r["Name"]: r for r in tables["DT_ShanheDialogues"]}
    nodes = {r["Name"]: r for r in tables["DT_ShanheDialogueNodes"]}

    for pt in tables["DT_ShanheDialoguePoints"]:
        for did in pt["DialogueIds"]:
            assert did in dialogues, f"Point {pt['Name']} references missing dialogue: {did}"

    for did, dlg in dialogues.items():
        assert dlg["EntryNodeId"] in nodes, f"Dialogue {did} entry node missing: {dlg['EntryNodeId']}"
        json.loads(dlg["ConditionsJson"])

    for nid, node in nodes.items():
        assert node["SpeakerId"] in speakers, f"Node {nid} unknown speaker: {node['SpeakerId']}"
        if node["NextNodeId"]:
            assert node["NextNodeId"] in nodes, f"Node {nid} broken next: {node['NextNodeId']}"
        choices = json.loads(node["ChoicesJson"])
        for ch in choices:
            nxt = ch.get("next")
            if nxt:
                assert nxt in nodes, f"Node {nid} choice broken next: {nxt}"
        json.loads(node["ConditionsJson"])
        json.loads(node["SetFlagsJson"])
        json.loads(node["EffectsJson"])
    passed += 1

    # 8. 静态 C++ USTRUCT ↔ JSON 字段 1:1 对齐校验
    cpp_structs = _parse_cpp_struct_fields(CPP_DT_HEADER)
    for dt_name, struct_name in TABLE_TO_STRUCT.items():
        assert struct_name in cpp_structs, f"Missing C++ struct {struct_name} in {CPP_DT_HEADER}"
        expected_fields = cpp_structs[struct_name]
        for row in tables[dt_name]:
            actual_fields = set(row.keys()) - {"Name"}
            assert actual_fields == expected_fields, (
                f"Schema mismatch {dt_name} vs {struct_name}: "
                f"only_in_json={sorted(actual_fields - expected_fields)}, "
                f"only_in_cpp={sorted(expected_fields - actual_fields)}"
            )
    passed += 1

    # 9. C++ 头文件反射规范静态自检（generated.h 末位、GENERATED_BODY、SHANHEMMO_API）
    cpp_ref_dir = UE_PROJECT_DIR / "Source_MMO_Ref"
    cpp_headers = sorted(cpp_ref_dir.glob("*.h"))
    assert len(cpp_headers) >= 6, f"Expected >= 6 C++ headers in {cpp_ref_dir}"
    for hdr in cpp_headers:
        src = hdr.read_text(encoding="utf-8")
        assert "res://" not in src, f"Found Godot res:// in {hdr}"
        if re.search(r"\b(UCLASS|USTRUCT|UENUM)\s*\(", src):
            includes = re.findall(r'^\s*#include\s+"([^"]+)"', src, re.M)
            expected_gen = f"{hdr.stem}.generated.h"
            assert includes and includes[-1] == expected_gen, (
                f"{hdr.name}: last #include must be {expected_gen}, got {includes[-1] if includes else 'none'}"
            )
        if re.search(r"\b(UCLASS|USTRUCT)\s*\(", src):
            assert "GENERATED_BODY()" in src, f"{hdr.name}: missing GENERATED_BODY()"
        for cls_m in re.finditer(r"UCLASS\([^\)]*\)\s*class\s+([^\s{]+)", src):
            assert cls_m.group(1) == "SHANHEMMO_API", f"{hdr.name}: UCLASS missing SHANHEMMO_API"
    passed += 1

    # 10. Python 脚本语法编译检查
    py_files = sorted(SCRIPT_DIR.glob("*.py"))
    for pf in py_files:
        py_compile.compile(str(pf), doraise=True)
    passed += 1

    print(
        f"UE5_DATA_MIGRATION_TESTS_OK checks={passed}/{passed} "
        f"tables={len(tables)} dialogues={len(dialogues)} nodes={len(nodes)} "
        f"cpp_headers={len(cpp_headers)} py_scripts={len(py_files)}"
    )


if __name__ == "__main__":
    run_all_checks()
