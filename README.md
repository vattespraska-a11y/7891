# 山河剑行 · Unreal Engine 5.9 国风武侠 MMOARPG

> **唯一开发线**：**Unreal Engine 5.9（`ue5_mmoarpg/`）** + **Rust 20Hz 权威 MMO 服务器（`server_rust/`）** + **Blender 5.3 / UE MCP 资产管线**。
> Godot 与 Unity 版本已于 v0.7.2 **正式弃用并移出主分支**，源码完整保留在 Git 标签中，可随时 `git checkout <tag>` 回溯。

## 目录结构

| 路径 | 说明 |
| --- | --- |
| `ue5_mmoarpg/` | UE 5.9 客户端工程（`ShanheMMO.uproject`、关卡、蓝图、Python 构建脚本、C++ 网络参考源码），详见 [ue5_mmoarpg/README.md](ue5_mmoarpg/README.md) |
| `server_rust/` | Rust 20Hz 权威 MMO 服务器（纯 std、零外部依赖，监听 `0.0.0.0:7891`，二进制协议 `0x0001..0x0108`） |
| `docs/` | 引擎无关的设计规格：剧情 `story-data.md`、玩法 `gameplay-spec.md`、UI `ui-spec.md`、对话 `dialogue-v1.md`、存档契约等 |
| `data/` | 剧情/NPC/遭遇/成长等 JSON 数据（待导入为 UE DataTable） |
| `assets/` | 历史美术与音频源素材（GLB 模型、立绘、图标、字体、音频），作为 UE 导入素材来源；许可见 `CREDITS-AUDIO.md` |
| `handover/` | 交接记录与改动日志 |

## 快速开始

1. **编辑器**：双击 `ue5_mmoarpg/启动_UE5编辑器.bat`，默认打开主城 `/Game/Shanhe/Maps/L_QingxiVillage`，按 `Alt + P` 实机游玩（WASD 移动、鼠标 360° 视角、Space 跳跃）。
2. **服务器**：
   ```bash
   cd server_rust && cargo build --release
   ```
   然后运行 `ue5_mmoarpg/启动_MMO服务器.bat`（Windows），或直接执行 `server_rust/target/release/shanhe_mmo_server --bind 0.0.0.0:7891`。
3. **联调**：`python ue5_mmoarpg/Scripts/ue5_mmo_live_test.py --host 127.0.0.1 --port 7891`。

## 版本标签

| Git Tag | 引擎 | 说明 |
| --- | --- | --- |
| `v0.5.0-godot` | Godot 4.7.2 + Rust GDExtension | **已弃用**。高模仙侠、Mobile 渲染、10/10 门禁 |
| `v0.6.0-unity-mmo` | Unity 6.7 URP + Rust 服务器 | **已弃用**。MMOARPG 垂直切片、C#↔Rust 联调 |
| `v0.7.0-ue5-mmo` | UE 5.9 | UE 迁移首版：73k 沈砚、Nanite 苍梧剑坛模块、双关卡、UE MCP |
| `v0.7.1-ue5-playable` | UE 5.9 | 可玩版本：`BP_ShanhePlayer`、`BP_ShanheGameMode`、八卦剑坛碰撞 |
| `v0.7.1-archive-all` | 全部 | 弃用前完整快照（含 Godot 与 Unity 全部文件） |
| `v0.7.2-ue-only` | UE 5.9 only | 移除 Godot 工程与 Unity 客户端；Rust 服务器迁至根目录 `server_rust/` |
| `v0.7.3-ue-data` | UE 5.9 only | 清理 `res://` 与 `.gdignore`；完成 11 张 UE DataTable 导出与离线契约校验；补齐 `Source_MMO_Ref/` 模块脚手架与导入脚本 |
| **v0.7.4（main）** | **UE 5.9 only** | 实现 UE 5.9 C++ 核心子系统（原子存档 `ShanheSaveSubsystem`、三值逻辑对话 `ShanheDialogueSubsystem`、机缘成长 `ShanheEncounterSubsystem`）及 C++ 自动化测试 `ShanheCoreTests.cpp` |

## 待办

- 在 Windows 开发机运行 `ue5_import_data_and_media.py`，将立绘/图标/音频/字体与 11 张 DataTable 导入 UE 内容目录。
- 安装 Visual Studio / MSVC 后，运行 `python ue5_mmoarpg/Scripts/enable_cpp_module.py --apply`，编译 `ShanheMMOEditor` 并执行 Headless 自动化测试 `Automation RunTest ShanheMMO;Quit`。
- 基于上述 C++ 子系统在 UE 中接入 UMG 对话框、机缘提示与存档菜单。
- Android 打包改走 UE（Android SDK/NDK 已在本机工具目录）。
