# -*- coding: utf-8 -*-
"""
《山河剑行》 UE 5.9 C++ 模块一键启用脚本 (enable_cpp_module.py)

注意：仅在已安装 Visual Studio 2022/2026 + MSVC 的 Windows 开发机上执行！
执行后会将 ue5_mmoarpg/Source_MMO_Ref/ 中的 C++ 源码、Build.cs 与 Target.cs 装配到
ue5_mmoarpg/Source/，并在 ShanheMMO.uproject 中注册 ShanheMMO 运行时模块。

用法:
  python ue5_mmoarpg/Scripts/enable_cpp_module.py --apply
  (不带 --apply 时仅演练打印将要复制的文件列表，不修改工程)
"""

from __future__ import annotations

import argparse
import json
import shutil
from pathlib import Path


SCRIPT_DIR = Path(__file__).resolve().parent
UE_PROJECT_DIR = SCRIPT_DIR.parent
REF_DIR = UE_PROJECT_DIR / "Source_MMO_Ref"
SRC_ROOT = UE_PROJECT_DIR / "Source"
MOD_DIR = SRC_ROOT / "ShanheMMO"
UPROJECT_PATH = UE_PROJECT_DIR / "ShanheMMO.uproject"

TARGET_FILES = ("ShanheMMO.Target.cs", "ShanheMMOEditor.Target.cs")


def plan_files():
    if not REF_DIR.is_dir():
        raise FileNotFoundError(f"Missing Source_MMO_Ref directory: {REF_DIR}")
    copies = []
    for p in sorted(REF_DIR.iterdir()):
        if not p.is_file():
            continue
        if p.name in TARGET_FILES:
            copies.append((p, SRC_ROOT / p.name))
        else:
            copies.append((p, MOD_DIR / p.name))
    return copies


def main() -> None:
    parser = argparse.ArgumentParser(description="将 Source_MMO_Ref 装配为 UE 5.9 C++ 模块")
    parser.add_argument("--apply", action="store_true", help="真正写入 Source/ 并更新 ShanheMMO.uproject")
    args = parser.parse_args()

    copies = plan_files()
    for src, dst in copies:
        action = "COPY" if args.apply else "DRY-RUN"
        print(f"[{action}] {src.relative_to(UE_PROJECT_DIR)} -> {dst.relative_to(UE_PROJECT_DIR)}")
        if args.apply:
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)

    uproj = json.loads(UPROJECT_PATH.read_text(encoding="utf-8"))
    modules = uproj.setdefault("Modules", [])
    has_mod = any(m.get("Name") == "ShanheMMO" for m in modules)
    if not has_mod:
        modules.append(
            {
                "Name": "ShanheMMO",
                "Type": "Runtime",
                "LoadingPhase": "Default",
            }
        )

    if args.apply:
        UPROJECT_PATH.write_text(json.dumps(uproj, ensure_ascii=False, indent="\t") + "\n", encoding="utf-8")
        print("[OK] 已更新 ShanheMMO.uproject 并装配 Source/ShanheMMO/。")
        print("下一步请关闭 UE 编辑器并执行编译：")
        print(
            '  "& \'<UE_5.9>\\Engine\\Build\\BatchFiles\\Build.bat\' ShanheMMOEditor Win64 Development '
            f'-Project=\\"{UPROJECT_PATH}\\" -WaitMutex"'
        )
    else:
        print("[DRY-RUN] 未改动任何文件。确认已安装 Visual Studio/MSVC 后追加 --apply 执行。")


if __name__ == "__main__":
    main()
