# 《山河剑行》 Unreal Engine 5.9 MMOARPG 客户端 (`ue5_mmoarpg`)

本目录是《山河剑行》基于 **Unreal Engine 5.9.0**、**UE MCP (`@runreal/unreal-mcp`)** 与 **Blender 5.3 MCP** 管线构建的国风武侠 3D MMOARPG 工程，复用同一套 Rust 20Hz 权威 MMO 服务器（`server_rust/target/release/shanhe_mmo_server.exe`，二进制协议 `0x0001..0x0108`）。

## 目录结构
- `ShanheMMO.uproject`：纯 Blueprint / Python 零编译门槛 UE 5.9 工程（直接双击或运行 `启动_UE5编辑器.bat` 即可无弹窗打开），已启用 `PythonScriptPlugin`、`EditorScriptingUtilities`、`EnhancedInput`、`Interchange`、`InterchangeEditor`、`InterchangeAssets`。
- `Config/DefaultEngine.ini`：
  - 预开启 **Lumen GI & Reflections**、**Virtual Shadow Maps**、**Nanite**、DX12 SM6。
  - 预开启 `PythonScriptPlugin` **Remote Execution**（`bRemoteExecution=True`，多播组 `239.0.0.1:6766`），UE 5.9 打开后 `@runreal/unreal-mcp` 可立即接管。
  - 已内置两张完整可玩 UE 5.9 关卡：
    1. `/Game/Shanhe/Maps/L_QingxiVillage`（默认启动与主城：清溪村广场 + 东侧擂台 + 12 类国风建筑植被 + 5 名骨骼角色）
    2. `/Game/Shanhe/Maps/L_CangwuSwordArena`（Zone 2 世界 Boss 苍梧剑冢：八卦剑坛 + 6 根残柱 + 18.5m 倾插巨剑碑 + 悬崖残亭 + 6 株绝壁苍松 + 云海峰群 + 玄冥剑主 Boss）
- `Config/DefaultGame.ini` & `Config/DefaultInput.ini`：版本 `0.7.3`，键位绑定（WASD + 360° 鼠标视角 + 滚轮缩放 + Q/Shift/Space 闪避轻功 + 1-4 武学技能 + V 镜头预设 + C 回正 + Alt 切换光标），已将 `/Game/Shanhe/{Data,UI,Audio}` 加入打包 Cook 目录。
- `ArtSource/`：由 Blender MCP 管线输出的原始 FBX/GLB 资产源目录：
  - `ArtSource/Characters/`：骨骼角色与动画（导入为 SkeletalMesh + Animation）
  - `ArtSource/Environment/`：清溪村建筑/植被/石景（导入为 Nanite StaticMesh）
  - `ArtSource/ModularKit/`：苍梧剑冢 6 套模块化组件（导入至 `/Game/Shanhe/ModularKit/` 为 Nanite StaticMesh）
- `DataTables/`：由 `Scripts/export_ue_datatables.py` 从根目录 `data/*.json` 自动生成的 11 张 UE 5.9 DataTable 原生 JSON 表（共 450 行：成长、机缘、NPC、区域厘米坐标、隐藏传闻与三章合并剧情），与 `Source_MMO_Ref/ShanheDataTables.h` 1:1 字段对齐。
- `Scripts/`：
  - `ue5_build_world.py`：幂等 UE 5.9 Python 构建脚本（支持时间戳自动增量重导），一键导入 `ArtSource/` 资产并生成/保存 `L_QingxiVillage.umap` 与 `L_CangwuSwordArena.umap`。
  - `export_ue_datatables.py` & `test_data_migration.py`：纯 Python 3 离线 DataTable 导出器与 9 项契约/引用/C++ 字段对齐自检。
  - `ue5_import_data_and_media.py`：UE 5.9 Headless 素材与数据表导入脚本（导入 `assets/{portraits,icons,audio,fonts}` 至 `/Game/Shanhe/{UI,Audio}`，并在 C++ 模块启用后导入 `DataTables/DT_*.json` 至 `/Game/Shanhe/Data/`）。
  - `enable_cpp_module.py`：一键将 `Source_MMO_Ref/` 装配为 `Source/ShanheMMO/` 并注册模块（需 Visual Studio / MSVC，默认 dry-run，加 `--apply` 生效）。
  - `ue5_mmo_live_test.py`：可在 UE 5.9 Python 内部或独立 Python 3 运行的实时 MMO 客户端桥接脚本，直连 `127.0.0.1:7891`。
- `Source_MMO_Ref/`：完整 UE 5.9 C++ 模块参考源码：
  - 模块与构建：`ShanheMMO.Build.cs`、`ShanheMMO.Target.cs`、`ShanheMMOEditor.Target.cs`、`ShanheMMO.h/.cpp`
  - 数据表结构体：`ShanheDataTables.h`（11 个 `FTableRowBase` 结构体，与 `DataTables/DT_*.json` 1:1 对齐）
  - 核心玩法子系统：`ShanheSaveSubsystem.h/.cpp`（原子落盘 `.tmp → 回读校验 → .bak → 改名` 与版本迁移）、`ShanheDialogueSubsystem.h/.cpp`（三值逻辑条件求值、结束提交事务与隐藏传闻匹配）、`ShanheEncounterSubsystem.h/.cpp`（区域权重机缘与境界成长）
  - MMO 网络与角色：`ShanheNetProtocol.h`、`ShanheMmoNetSubsystem.h/.cpp`、`ShanheOrbitCharacter.h/.cpp`
  - 自动化测试：`ShanheCoreTests.cpp`（`UnrealEditor-Cmd ... -ExecCmds="Automation RunTest ShanheMMO;Quit"`）

## 快速工作流

### 0. 离线 DataTable 导出与校验（无需 UE 编辑器）
```bash
python ue5_mmoarpg/Scripts/export_ue_datatables.py
python ue5_mmoarpg/Scripts/test_data_migration.py
```
在 Windows UE 5.9 机上导入立绘、图标、音频、字体及 DataTable：
```powershell
& 'G:\反重力\游戏\游戏引擎\Epic Games Launcher\UE_5.9\Engine\Binaries\Win64\UnrealEditor-Cmd.exe' `
  'ue5_mmoarpg\ShanheMMO.uproject' -run=pythonscript `
  -script='ue5_mmoarpg\Scripts\ue5_import_data_and_media.py' `
  -unattended -nop4 -nosplash -NullRHI
```

### 1. Headless 自动化导入资产 & 构建清溪村关卡
```powershell
& 'G:\反重力\游戏\游戏引擎\Epic Games Launcher\UE_5.9\Engine\Binaries\Win64\UnrealEditor-Cmd.exe' `
  'g:\反重力\游戏\godogen-shanhe-fe-master\ue5_mmoarpg\ShanheMMO.uproject' `
  -run=pythonscript `
  -script='g:\反重力\游戏\godogen-shanhe-fe-master\ue5_mmoarpg\Scripts\ue5_build_world.py' `
  -unattended -nop4 -nosplash -NullRHI
```
执行完成后，将在控制台输出 `UE5_BUILD_WORLD_OK assets=<N> qingxi_actors=<M1> cangwu_actors=<M2> maps=/Game/Shanhe/Maps/L_QingxiVillage,/Game/Shanhe/Maps/L_CangwuSwordArena` 并保存真实 `.umap` / `.uasset`。

### 2. 启动 UE 5.9 编辑器、Alt+P 立即实机游玩 & 连接 UE MCP (`@runreal/unreal-mcp`)
1. 双击运行 `启动_UE5编辑器.bat`，默认打开主城 `/Game/Shanhe/Maps/L_QingxiVillage`（也可在 Content Browser 中打开 `/Game/Shanhe/Maps/L_CangwuSwordArena` 苍梧剑冢）。
2. 按 **`Alt + P`** 进入 Play-In-Editor（PIE）即可直接操控 73k 面三视图精修主角 **沈砚 (`BP_ShanhePlayer`)** 实机游玩（由 `BP_ShanheGameMode` + `BP_ThirdPersonPlayerController` + Enhanced Input 自动驱动）：
   - `W / A / S / D`：角色全向自由奔跑（移速 `520 cm/s`，自动朝向移动方向）
   - `鼠标移动`：360° 第三人称运镜（弹簧臂 `460 cm`、柔顺相机延迟）
   - `Space`：跳跃（支持在清溪村广场及苍梧剑冢八卦坛石阶上自由跳跃探索）
   - `Shift + F1` / `Esc`：释放鼠标 / 退出 PIE
3. 编辑器加载后自动监听 Python Remote Execution（`239.0.0.1:6766`），`@runreal/unreal-mcp` 即可直接查询/编辑当前关卡 Actor、蓝图与材质。
4. 若需重建可玩蓝图或校准出生点，可随时运行：
```powershell
& 'G:\反重力\游戏\游戏引擎\Epic Games Launcher\UE_5.9\Engine\Binaries\Win64\UnrealEditor-Cmd.exe' `
  'g:\反重力\游戏\godogen-shanhe-fe-master\ue5_mmoarpg\ShanheMMO.uproject' `
  -run=pythonscript `
  -script='g:\反重力\游戏\godogen-shanhe-fe-master\ue5_mmoarpg\Scripts\ue5_setup_playable_bp.py' `
  -unattended -nop4 -nosplash -NullRHI
```

### 3. 启动 Rust 20Hz 权威 MMO 服务器 & 联调
1. 双击运行 `启动_MMO服务器.bat`（监听 `0.0.0.0:7891`）。
2. 运行实时协议验证：
```powershell
& 'G:\反重力\ai软件\Python312\python.exe' `
  'g:\反重力\游戏\godogen-shanhe-fe-master\ue5_mmoarpg\Scripts\ue5_mmo_live_test.py' `
  --host 127.0.0.1 --port 7891
```
在 UE 5.9 编辑器内执行时传入 `--sync-ue` 或调用 `run_live_smoke(sync_ue=True)`，即可将服务器实时实体同步为关卡内标记 Actor。

### 4. Android (arm64 ASTC) 一键出包（Windows 开发机）
Android 专用配置位于 `Config/Android/AndroidEngine.ini`（独立关闭 Lumen / VSM / Nanite / 体积云并启用 Vulkan + ES3.1 兜底、单 APK 内置 pak，不影响桌面画质）及 `Config/Android/AndroidInput.ini`。
- 双击 `打包_Android.bat` 出 **Development 测试包**（先跑 `DataValidation`，再用 `RunUAT.bat BuildCookRun` 输出至 `ue5_mmoarpg\Builds\Android_ASTC\`）；
- 命令行传参 `打包_Android.bat Shipping` 出 **Shipping 正式包**；
- 手机连接 USB 后执行 `adb install -r ue5_mmoarpg\Builds\Android_ASTC\*.apk` 实机测试。
