# 《山河剑行》项目规则（AGENTS.md）

适用范围：本目录及全部子目录。与 `CLAUDE.md` 并存，冲突时以本文件和实测结果为准。

## 〇、核心工作原则
- 开始任务前，读取现有项目说明与规则，确认真实引擎、版本、入口和运行方式。
- 历史需求与讨论仅作为核对线索，不直接视为已经实现的功能（以当前代码与实测为准）。
- 优先复用现有输入、状态管理、伤害结算和场景切换机制。
- 战斗数值、资源风格和关卡节奏，只在本次需求涉及时调整。
- 多代理协作前明确文件归属；共享场景由指定代理统一集成。
- 保留用户已有修改，不用整体重写替代局部修复。
- 交付时列出：实际改动、已经执行的检查、观察结果及未验证部分。
- 每次经过大改动并完成验证后，可提交并上传至 GitHub；推送前须遵守第五节安全要求，确保不含密钥、证书或内网地址。

## 一、环境与权威资料
- 引擎 **Godot 4.7.2**，语言 GDScript，另有 Rust GDExtension（`rust_core/`）。
- Windows 引擎路径：优先取环境变量 `GODOT`，否则 `G:\反重力\ai软件\godot\Godot_v4.7.2-stable_win64_console.exe`（Headless 测试用 console 版）。
- **本机便携工具根目录 `G:\反重力\ai软件`**（及独立 Blender 目录）：系统 PATH 未必包含下列命令，需要时直接调用，不另装系统包（均已实测可用）：
  - Godot 4.7.2：`godot\Godot_v4.7.2-stable_win64_console.exe`（Headless）、`godot\Godot_v4.7.2-stable_win64.exe`（GUI）；导出模板 `export_templates\4.7.2.stable`（已通过 Junction 关联至 `%APPDATA%\Godot\export_templates\4.7.2.stable`）。
  - Git 2.56.1（完整版）：`Git\cmd\git.exe` 与 `Git\bin\bash.exe`（含 `grep`/`sed`/`awk`，可直接运行 `.sh` 脚本；原精简版备份在 `Git_mingit_bak\`）。
  - GitHub CLI：`gh\bin\gh.exe`。
  - Rust / Cargo 1.99.1：`rust\cargo\bin\cargo.exe`；调用前设 `CARGO_HOME=G:\反重力\ai软件\rust\cargo`、`RUSTUP_HOME=G:\反重力\ai软件\rust\rustup`；已安装 `x86_64-pc-windows-gnu` 与 `aarch64-linux-android` 目标；`rust_core/.cargo/config.toml` 已配置链接器。
  - JDK 17 & Android SDK / NDK：`JAVA_HOME=G:\反重力\ai软件\jdk17\jdk-17.0.21.1+2`、`ANDROID_HOME=G:\反重力\ai软件\android-sdk`（含 `platform-tools\adb.exe`、`platforms\android-35`、`build-tools\35.0.0`、`ndk\27.3.13750724`、`debug.keystore`）。
  - Python 3.12：`Python312\python.exe`（已装 `pillow`、`numpy`、`scipy`）。
  - Node & glTF 工具：`G:\node\node.exe`（PowerShell 下调用 `npm.cmd` 而非 `npm.ps1`）配合 `G:\反重力\ai软件\gltf_tools\node_modules\.bin\gltf-transform.cmd`。
  - **3D 建模规范（统一用 Blender）**：项目内所有 3D 建模、骨骼绑定、动画修复、减面减重与 GLB 导出统一使用 **Blender 5.3.0**（`G:\反重力\New Folder\blender.exe`，内置 Python 3.13 已装 `numpy`/`pillow`，支持 glTF 2.0 导出），配合 `gltf-transform` 压包优化，禁止绕过 Blender 引入未清理的高面数扫描原件；`G:\反重力\ai软件\blender\blender-4.2.0-windows-x64\blender.exe` 保留作旧脚本兼容备用。
- 文档优先级：`docs/` 下规格（`battle-v1-godot.md`、`godot-ui-plan.md`、`dialogue-v1.md`、`shanhe_android_perf_budget.md`）> `README.md` > `BRIEF.md`。
- `BRIEF.md` 里早期的 Sprite3D 纸片人路线已作废：人物现为 3D 卡通 GLB（第 3 轮起），场景为 HD-2.5D 画稿（第 8 轮起）。

## 二、强制验证门禁
改动脚本、场景、数据、着色器、`project.godot`、导出配置或 Rust 后，必须在项目根目录跑完下列测试，并同时检查**退出码**与输出中的 `ERROR:` / `SCRIPT ERROR:` / `USER ERROR` / `Parse Error`：

```powershell
$g = if ($env:GODOT) { $env:GODOT } else { 'G:\反重力\ai软件\godot\Godot_v4.7.2-stable_win64_console.exe' }
& $g --headless --path . -s tests/run_tests.gd                                   # 要求 145/145
& $g --headless --path . res://tests/ui_tests.tscn --quit-after 1800             # 要求 4/4
& $g --headless --path . --fixed-fps 60 -s tests/test_idle_breath.gd
& $g --headless --path . --fixed-fps 60 -s tests/test_foot_lock.gd
& $g --headless --path . --fixed-fps 60 -s tests/test_movement.gd
& $g --headless --path . res://tests/test_open_world.tscn --quit-after 1800      # 要求 10/10
& $g --headless --path . -s tests/test_rust_core.gd
& $g --headless --path . res://scenes/main.tscn --quit-after 30                  # 冒烟
```
- Linux/服务器可用 `GODOT=godot bash tests/run_all.sh`。
- 只改文档可不跑测试，但必须说明。
- 负向用例会主动 `push_error`（如 `bad condition dictionary`）：新增此类用例须同步登记白名单（`ERROR_ALLOWLIST`），不得靠 `ALLOW_ERRORS=1` 蒙混。
- 已知基线失败（`SAV-013`、`foot_lock` 滑步）修复前，不得再引入新的失败或新增 ERROR。

## 三、防回归红线
- **骨骼/动画**（`foot_lock.gd`、`character_anim.gd`、`idle_breath.gd`）：不得未经实测改动 `_process` / `_physics_process` / `_process_modification_with_delta` 的写入时序；改后必跑 `test_foot_lock.gd`（鞋底滑移 ≤ 0.02 m）与 `test_idle_breath.gd`。
- **存档**（`save_manager.gd`、`cloud_save.gd`）：保持“写 tmp → 回读校验 → 旧档转 .bak → 改名”的原子流程；仅当 `.bak` 自身校验通过才可标 `recovered = true`；改动与 `SAV-*` 用例契约须一致，要改契约先改测试并说明。
- **Rust 扩展**：目前只有 Windows x86_64 的 `.dll`。所有 `ShanheWorldKernel` / `ShanheCombatEngine` 调用点必须保留 `ClassDB.class_exists()` 判断和完整 GDScript 兜底。
- **数据**（`data/*.json`）：改后确认 JSON 合法，并与代码认的键值对齐（如 `regions.json` 的 `feature` 须是 `chunk_builder.gd` 识别的值）；隐藏剧情 flag 只能在 `dlg.hidden.*` 命名空间，不得锁死主线/支线/探索。
- 运行时代码禁止引用不进导出包的路径：`res://docs/`、`res://captures/`、`res://demo/`、`res://tests/`、`res://tools/`。立绘走 `res://assets/portraits/` 并保留兜底。

## 四、渲染与性能
- 横屏 1920×1080，`canvas_items` + `expand`；保留 `assets/fonts/shanhe_serif.otf` 与 `gui/theme/custom_font`。
- 移动端使用 **Mobile** 渲染器；不开 SSAO / SSR / SDFGI / SSIL / 体积雾；保持 `import_etc2_astc=true`；不对导入网格调用 `create_trimesh_shape()` / `create_convex_shape()`。
- 默认档 30fps；预算：DrawCall ≤ 300、同屏 MultiMesh 实例 ≤ 3000、对象数 ≤ 250、三角面 ≤ 600k、APK ≤ 150 MB（现状超标项见 `REPORT-INTEGRATION.md`，不得再恶化）。
- 渲染相关设置（renderer、3D scale、MSAA）有改动时，须同步说明并更新 `CLAUDE.md` / `README.md`，避免文档与配置漂移。

## 五、安全与导出
- 严禁新增硬编码的密钥、Token、keystore（`.keystore` / `.jks` / `.p12`）、真实内网 IP、Tailscale 域名、SSH 地址。云存档地址与密钥应走 `user://` 配置或本地覆盖文件；现存的硬编码值只可迁出，不可再扩散。
- 版本号保持一致：`project.godot` 的 `config/version` 与 `export_presets.cfg` 中 Android / Windows 版本字段同步升级。
- `export_presets.cfg` 的 `exclude_filter` 须覆盖 `docs/*, captures/*, handover/*, tests/*, tools/*, build/*, demo/*, rust_core/*` 及 `*.bat, *.sh, *.md` 类非运行文件。
- 不在 `assets/` 下保留重复/未优化的模型副本；`build/` 下的 `.tmp` 等导出残留应及时清理（删除前先向用户确认）。

## 六、代码风格与变更边界
- GDScript：Tab 缩进，尽量加静态类型，手写简洁中文注释。
- 只在本项目目录内改动；小步、可回滚，不顺手重构无关模块（如 `game_state.gd` 拆分须单独立项）。
- 不擅自联网下载素材，不改系统环境。
- 改动结构、资产或验收指标后同步更新 `README.md`。
- **诚实汇报**：没有实际运行的测试、截图或导出，必须写“未验证”；不得谎报通过，也不得为过门禁而削弱断言。
