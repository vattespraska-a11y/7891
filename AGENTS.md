# 《山河剑行》项目规则（AGENTS.md）

适用范围：本目录及全部子目录。与 `CLAUDE.md` 并存，冲突时以本文件和实测结果为准。

## 〇、核心工作原则
- **引擎只用 Unreal Engine 5.9。Godot 与 Unity 已弃用**（见标签 `v0.5.0-godot`、`v0.6.0-unity-mmo`、`v0.7.1-archive-all`），不得在主分支重新引入 Godot / Unity 工程文件。
- 开始任务前，读取现有项目说明与规则，确认真实引擎版本、入口和运行方式。
- 历史需求与讨论仅作为核对线索，不直接视为已经实现的功能（以当前工程与实测为准）。
- 优先复用现有输入（Enhanced Input）、GameMode / PlayerController、网络协议与关卡构建脚本。
- 战斗数值、资源风格和关卡节奏，只在本次需求涉及时调整。
- 多代理协作前明确文件归属；共享关卡（`.umap`）由指定代理统一集成，避免二进制资产冲突。
- 保留用户已有修改，不用整体重写替代局部修复。
- 交付时列出：实际改动、已经执行的检查、观察结果及未验证部分。
- 每次经过大改动并完成验证后，可提交并上传至 GitHub；推送前须遵守第五节安全要求。

## 一、环境与权威资料
- 引擎 **Unreal Engine 5.9**：`G:\反重力\游戏\游戏引擎\Epic Games Launcher\UE_5.9\Engine\Binaries\Win64\UnrealEditor.exe`（GUI）、`UnrealEditor-Cmd.exe`（Headless / Python 脚本）。
- 工程：`ue5_mmoarpg/ShanheMMO.uproject`（Blueprint + Python，已启用 `PythonScriptPlugin` Remote Execution 供 `@runreal/unreal-mcp` 接管）。
- 服务器：`server_rust/`（Rust 20Hz 权威服务器，协议 `0x0001..0x0108`，与 `ue5_mmoarpg/Source_MMO_Ref/ShanheNetProtocol.h` 1:1 对齐）。
- **本机便携工具根目录 `G:\反重力\ai软件`**：系统 PATH 未必包含下列命令，需要时直接调用，不另装系统包：
  - Git 2.56.1：`Git\cmd\git.exe` 与 `Git\bin\bash.exe`。
  - GitHub CLI：`gh\bin\gh.exe`。
  - Rust / Cargo 1.99.1：`rust\cargo\bin\cargo.exe`；调用前设 `CARGO_HOME=G:\反重力\ai软件\rust\cargo`、`RUSTUP_HOME=G:\反重力\ai软件\rust\rustup`。
  - JDK 17 & Android SDK / NDK（UE Android 打包用）：`JAVA_HOME=G:\反重力\ai软件\jdk17\jdk-17.0.21.1+2`、`ANDROID_HOME=G:\反重力\ai软件\android-sdk`。
  - Python 3.12：`Python312\python.exe`（已装 `pillow`、`numpy`、`scipy`）。
  - Node & glTF 工具：`G:\node\node.exe` 配合 `gltf_tools\node_modules\.bin\gltf-transform.cmd`。
  - **3D 建模统一用 Blender 5.3.0**（`G:\反重力\New Folder\blender.exe`）：建模、绑定、动画、减面与 FBX/GLB 导出均经 Blender，输出到 `ue5_mmoarpg/ArtSource/`，再由 `Scripts/ue5_build_world.py` 导入。
- 文档优先级：`ue5_mmoarpg/README.md` > `README.md` > `docs/`（引擎无关的剧情、玩法、UI 规格）。

## 二、验证门禁
- 改动 `ue5_mmoarpg/Scripts/*.py`、`Config/*.ini`、关卡或蓝图后，至少 Headless 跑一次：
  ```powershell
  & 'G:\反重力\游戏\游戏引擎\Epic Games Launcher\UE_5.9\Engine\Binaries\Win64\UnrealEditor-Cmd.exe' `
    'ue5_mmoarpg\ShanheMMO.uproject' -run=pythonscript -script='ue5_mmoarpg\Scripts\ue5_build_world.py' `
    -unattended -nop4 -nosplash -NullRHI
  ```
  要求输出 `UE5_BUILD_WORLD_OK`，且日志无新增 `Error:`。
- 改动 `server_rust/` 后：`cargo build --release` 与 `cargo test` 通过，并用 `ue5_mmo_live_test.py` 联调。
- 协议改动必须同步修改 `server_rust/src/protocol.rs`、`Source_MMO_Ref/ShanheNetProtocol.h` 与 `Scripts/ue5_mmo_live_test.py`。
- 只改文档可不跑测试，但必须说明。

## 三、渲染与性能
- 桌面：Lumen GI & Reflections、Virtual Shadow Maps、Nanite、DX12 SM6（见 `Config/DefaultEngine.ini`）。
- 移动端打包时须单独评估（关闭 Lumen / VSM，改用移动渲染路径），不得为移动端改动桌面默认配置。
- 静态环境资产优先用 Nanite StaticMesh；角色用 SkeletalMesh，注意面数预算（主角约 73k 三角面为上限参考）。

## 四、资产规范
- 原始资产放 `ue5_mmoarpg/ArtSource/`，UE 内资产放 `/Game/Shanhe/...`；不直接提交未经 Blender 清理的高面数扫描原件。
- 根目录 `assets/`、`data/` 为历史素材与数据来源，导入 UE 后以 UE 内资产为准。
- 不提交 `Binaries/`、`Intermediate/`、`Saved/`、`DerivedDataCache/`（已在 `.gitignore`）。

## 五、安全
- 严禁新增硬编码的密钥、Token、keystore（`.keystore` / `.jks` / `.p12`）、真实内网 IP、Tailscale 域名、SSH 地址。
- 服务器地址走配置文件或命令行参数，默认仅示例 `127.0.0.1` / `0.0.0.0`。

## 六、代码风格与变更边界
- Python（UE 脚本）：4 空格缩进、类型标注、幂等可重复执行；C++ 遵循 UE 编码规范；Rust 用 `cargo fmt`。
- 手写简洁中文注释；小步、可回滚，不顺手重构无关模块。
- 不擅自联网下载素材，不改系统环境。
- 改动结构、资产或验收指标后同步更新 `README.md`。
- **诚实汇报**：没有实际运行的测试、截图或打包，必须写"未验证"；不得谎报通过。
