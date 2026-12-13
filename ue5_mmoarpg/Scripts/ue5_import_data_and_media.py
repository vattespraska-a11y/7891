# -*- coding: utf-8 -*-
"""
《山河剑行》 UE 5.9 数据表与 2D/音频/字体素材自动化导入脚本 (ue5_import_data_and_media.py)

运行方式 (Windows Headless):
  UnrealEditor-Cmd.exe "<path>/ShanheMMO.uproject" ^
    -run=pythonscript ^
    -script="<path>/Scripts/ue5_import_data_and_media.py" ^
    -unattended -nop4 -nosplash -NullRHI

功能（幂等，按时间戳增量重导；设置环境变量 SHANHE_FORCE_REIMPORT=1 可强制全量重导）:
  1. 先调用 export_ue_datatables.export_all() 确保 ue5_mmoarpg/DataTables/DT_*.json 与 data/*.json 同步。
  2. 将仓库根目录 assets/ 中的 2D/音频/字体导入 UE 内容目录：
     - assets/portraits/*.png -> /Game/Shanhe/UI/Portraits/ (UI 贴图设置：无 Mipmap、sRGB)
     - assets/icons/*.png     -> /Game/Shanhe/UI/Icons/     (UI 贴图设置：无 Mipmap、sRGB)
     - assets/audio/*.wav     -> /Game/Shanhe/Audio/        (SoundWave)
     - assets/fonts/*.otf     -> /Game/Shanhe/UI/Fonts/     (FontFace)
  3. 若项目已启用 ShanheMMO C++ 模块（可加载 FShanhe*Row 结构体），自动将
     ue5_mmoarpg/DataTables/DT_*.json 导入为 /Game/Shanhe/Data/DT_* UDataTable 资产；
     若当前处于纯蓝图零编译模式，则安全跳过 UDataTable 生成并打印明确提示，不报错阻塞。
  4. 输出机器可读验收行:
     UE5_IMPORT_DATA_OK textures=<N> audio=<M> fonts=<F> datatables=<K> dt_skipped=<S>
"""

from __future__ import annotations

import os
import sys
from pathlib import Path
from typing import Dict, List, Tuple

import unreal  # type: ignore

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import export_ue_datatables  # noqa: E402


PROJECT_DIR = Path(os.path.normpath(unreal.Paths.project_dir()))
REPO_ROOT = PROJECT_DIR.parent
ASSETS_DIR = REPO_ROOT / "assets"
DATATABLES_DIR = PROJECT_DIR / "DataTables"

GAME_UI_PORTRAITS = "/Game/Shanhe/UI/Portraits"
GAME_UI_ICONS = "/Game/Shanhe/UI/Icons"
GAME_UI_FONTS = "/Game/Shanhe/UI/Fonts"
GAME_AUDIO = "/Game/Shanhe/Audio"
GAME_DATA = "/Game/Shanhe/Data"

# DataTable JSON 文件名 -> 对应 C++ USTRUCT 名（位于 /Script/ShanheMMO.<StructName>）
DATATABLE_STRUCT_MAP: Dict[str, str] = {
    "DT_ShanheGrowth": "ShanheGrowthRow",
    "DT_ShanheEncounters": "ShanheEncounterRow",
    "DT_ShanheNpcIdentities": "ShanheNpcIdentityRow",
    "DT_ShanheNpcPersonalities": "ShanheNpcPersonalityRow",
    "DT_ShanheNpcPlacements": "ShanheNpcPlacementRow",
    "DT_ShanheRegions": "ShanheRegionRow",
    "DT_ShanheHiddenDialogues": "ShanheHiddenDialogueRow",
    "DT_ShanheDialogueSpeakers": "ShanheDialogueSpeakerRow",
    "DT_ShanheDialoguePoints": "ShanheDialoguePointRow",
    "DT_ShanheDialogues": "ShanheDialogueEntryRow",
    "DT_ShanheDialogueNodes": "ShanheDialogueNodeRow",
}


def log_info(msg: str) -> None:
    unreal.log(f"[ShanheDataImport] {msg}")


def log_warn(msg: str) -> None:
    unreal.log_warning(f"[ShanheDataImport] {msg}")


def ensure_dirs() -> None:
    for d in (
        "/Game/Shanhe",
        "/Game/Shanhe/UI",
        GAME_UI_PORTRAITS,
        GAME_UI_ICONS,
        GAME_UI_FONTS,
        GAME_AUDIO,
        GAME_DATA,
    ):
        if not unreal.EditorAssetLibrary.does_directory_exist(d):
            unreal.EditorAssetLibrary.make_directory(d)


def _disk_uasset(game_asset_path: str) -> Path:
    rel = game_asset_path.replace("/Game/", "", 1).replace("/", os.sep)
    return PROJECT_DIR / "Content" / f"{rel}.uasset"


def _needs_import(src_file: Path, target_asset: str, force: bool) -> bool:
    if force or not unreal.EditorAssetLibrary.does_asset_exist(target_asset):
        return True
    disk_path = _disk_uasset(target_asset)
    if disk_path.is_file() and src_file.stat().st_mtime > (disk_path.stat().st_mtime + 1.0):
        return True
    return False


def _configure_ui_texture(asset_path: str) -> None:
    tex = unreal.EditorAssetLibrary.load_asset(asset_path)
    if not isinstance(tex, unreal.Texture2D):
        return
    try:
        tex.set_editor_property("compression_settings", unreal.TextureCompressionSettings.TC_EDITOR_ICON)
    except Exception:
        pass
    try:
        tex.set_editor_property("lod_group", unreal.TextureGroup.TEXTUREGROUP_UI)
    except Exception:
        pass
    try:
        tex.set_editor_property("mip_gen_settings", unreal.TextureMipGenSettings.TMGS_NO_MIPMAPS)
    except Exception:
        pass
    try:
        tex.set_editor_property("srgb", True)
    except Exception:
        pass
    unreal.EditorAssetLibrary.save_loaded_asset(tex, only_if_is_dirty=False)


def import_media_folder(
    src_folder: Path,
    dest_game_path: str,
    exts: Tuple[str, ...],
    is_ui_texture: bool = False,
) -> int:
    if not src_folder.is_dir():
        log_info(f"Folder missing (skipped): {src_folder}")
        return 0

    force = os.environ.get("SHANHE_FORCE_REIMPORT", "0") == "1"
    asset_tools = unreal.AssetToolsHelpers.get_asset_tools()
    tasks: List[unreal.AssetImportTask] = []

    for fpath in sorted(src_folder.iterdir()):
        if not fpath.is_file() or fpath.suffix.lower() not in exts:
            continue
        clean_name = "".join(ch if (ch.isalnum() or ch == "_") else "_" for ch in fpath.stem)
        target_asset = f"{dest_game_path}/{clean_name}"
        if not _needs_import(fpath, target_asset, force):
            log_info(f"Up-to-date: {target_asset}")
            continue
        task = unreal.AssetImportTask()
        task.set_editor_property("filename", str(fpath))
        task.set_editor_property("destination_path", dest_game_path)
        task.set_editor_property("destination_name", clean_name)
        task.set_editor_property("automated", True)
        task.set_editor_property("replace_existing", True)
        task.set_editor_property("replace_existing_settings", True)
        task.set_editor_property("save", True)
        tasks.append(task)
        log_info(f"Queued media import: {fpath.name} -> {target_asset}")

    if tasks:
        asset_tools.import_asset_tasks(tasks)
        if is_ui_texture:
            for task in tasks:
                for p in list(task.get_editor_property("imported_object_paths") or []):
                    _configure_ui_texture(p)

    existing = unreal.EditorAssetLibrary.list_assets(dest_game_path, recursive=False, include_folder=False)
    return len(existing)


def _find_row_struct(struct_name: str):
    """查找 C++ 编译的 FShanhe*Row UScriptStruct（无 C++ 模块时返回 None）。"""
    candidates = [
        f"/Script/ShanheMMO.{struct_name}",
        f"/Game/Shanhe/Data/S_{struct_name}.S_{struct_name}",
    ]
    for path in candidates:
        obj = unreal.load_object(None, path)
        if obj is not None:
            return obj
    return None


def import_datatables() -> Tuple[int, int]:
    """将 DataTables/DT_*.json 导入为 /Game/Shanhe/Data/DT_* UDataTable。"""
    imported = 0
    skipped = 0
    force = os.environ.get("SHANHE_FORCE_REIMPORT", "0") == "1"
    asset_tools = unreal.AssetToolsHelpers.get_asset_tools()

    for dt_name, struct_name in DATATABLE_STRUCT_MAP.items():
        json_path = DATATABLES_DIR / f"{dt_name}.json"
        if not json_path.is_file():
            log_warn(f"Missing exported DataTable JSON: {json_path}")
            skipped += 1
            continue

        row_struct = _find_row_struct(struct_name)
        if row_struct is None:
            log_info(
                f"Struct '{struct_name}' not loaded (Blueprint-only mode); "
                f"skipping UDataTable asset for {dt_name} (JSON ready at {json_path})."
            )
            skipped += 1
            continue

        target_asset = f"{GAME_DATA}/{dt_name}"
        if not _needs_import(json_path, target_asset, force):
            log_info(f"DataTable up-to-date: {target_asset}")
            imported += 1
            continue

        factory = unreal.CSVImportFactory()
        import_settings = factory.automated_import_settings
        import_settings.import_row_struct = row_struct
        import_settings.import_type = unreal.CSVImportType.ECSV_DATA_TABLE

        task = unreal.AssetImportTask()
        task.set_editor_property("filename", str(json_path))
        task.set_editor_property("destination_path", GAME_DATA)
        task.set_editor_property("destination_name", dt_name)
        task.set_editor_property("automated", True)
        task.set_editor_property("replace_existing", True)
        task.set_editor_property("replace_existing_settings", True)
        task.set_editor_property("save", True)
        task.set_editor_property("factory", factory)

        asset_tools.import_asset_tasks([task])
        if unreal.EditorAssetLibrary.does_asset_exist(target_asset):
            imported += 1
            log_info(f"Imported DataTable: {target_asset} (struct={struct_name})")
        else:
            log_warn(f"Failed to import DataTable: {target_asset}")
            skipped += 1

    return imported, skipped


def main() -> None:
    ensure_dirs()

    # 1. 先刷新 DataTable JSON
    counts = export_ue_datatables.export_all()
    log_info(f"Refreshed {len(counts)} DataTable JSON files ({sum(counts.values())} rows).")

    # 2. 导入 2D / 音频 / 字体
    portrait_cnt = import_media_folder(ASSETS_DIR / "portraits", GAME_UI_PORTRAITS, (".png", ".jpg"), is_ui_texture=True)
    icon_cnt = import_media_folder(ASSETS_DIR / "icons", GAME_UI_ICONS, (".png", ".jpg"), is_ui_texture=True)
    audio_cnt = import_media_folder(ASSETS_DIR / "audio", GAME_AUDIO, (".wav", ".ogg"), is_ui_texture=False)
    font_cnt = import_media_folder(ASSETS_DIR / "fonts", GAME_UI_FONTS, (".otf", ".ttf"), is_ui_texture=False)

    # 3. 导入 DataTables（若 C++ 模块已启用）
    dt_ok, dt_skipped = import_datatables()

    log_info(
        f"UE5_IMPORT_DATA_OK textures={portrait_cnt + icon_cnt} "
        f"(portraits={portrait_cnt},icons={icon_cnt}) audio={audio_cnt} "
        f"fonts={font_cnt} datatables={dt_ok} dt_skipped={dt_skipped}"
    )


if __name__ == "__main__":
    main()
