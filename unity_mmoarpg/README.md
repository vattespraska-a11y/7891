# 《山河剑行》Unity 6 MMOARPG 垂直切片（独立目录）

本目录与仓库根目录的 **Godot 4.7.2 单机版** 完全隔离（含 `.gdignore` 且已加入 Godot `export_presets.cfg` 排除表），互不影响。

## 目录结构

| 路径 | 说明 |
| --- | --- |
| `server_rust/` | **Rust 权威 20Hz MMOARPG 服务端**（纯 `std` 零外部依赖，已编译通过并完成 32 并发与 C# 联调） |
| `client_unity/` | **Unity 6 (6000.0 LTS + URP) 客户端工程**（已含 Blender 5.3.0 转换的 5 套骨骼古风仙侠 FBX、38 个地图 GLB、图标、字体与数据 JSON） |
| `启动_MMO服务器.bat` | 一键启动本地 Rust MMO 服务器（监听 `0.0.0.0:7891`，存档写至 `server_rust/save_data/players/`） |

## 核心玩法与架构特性

- **20Hz 权威服务端 + 九宫格 AOI 空间同步**（`server_rust/src/aoi.rs`）：24m×24m 空间分格，仅同步 3×3 视野内玩家/怪物/世界首领；防加速移动限幅校验。
- **实时 ARPG 动作战斗**（`server_rust/src/combat.rs` + `LocalPlayerController.cs`）：
  - **WASD** 对齐相机移动、`Shift` 轻功疾行、`Q / Space` 踏风瞬步（**0.28 秒服务端权威无敌帧 i-frames**）。
  - **左键 / J** 三段轻剑连招；**1 听雨剑气**（前方扇形）、**2 太极剑域**（360° 剑环）、**3 灵丹回春**（自身+小队群疗）、**4 山河剑阵**（大招群伤）。
- **三界分境 + 世界首领共斗**（`server_rust/src/world.rs`）：
  - `青溪村口`（新手切磋与巡山刀客）、`苍梧山·断魂谷`（世界首领 **「苍梧剑魔·玄冥」**，3000 血 + 红圈预警 AOE + 全员贡献共享修为/银两/击杀记录）、`东海沧江·听涛古渡`（世界首领 **「听涛剑客·赤蛟」**）。
- **自由第三人称鼠标视角**（`WuxiaOrbitCamera.cs`）：360° 水平 + `-70° ~ +18°` 仰俯视、滚轮缩放、`V` 切三档机位（武侠跟拍 / 近身越肩 / 山河远眺）、`C` 复位、`Alt` 临时唤出指针、`Tab / Esc` 切换指针。
- **组队、聊天与原子化角色存档**（`persistence.rs`）：写 `.tmp → 回读校验 → 备 .bak → 改名`，崩档自动无损恢复。

## 快速上手步骤

1. **启动 MMO 权威服务器**：双击 `unity_mmoarpg\启动_MMO服务器.bat`（默认监听 `0.0.0.0:7891`）。
2. **用 Unity 6.7 (`6000.7.0f1` LTS) 打开客户端**：
   - 在 Unity Hub 中选择 **Add project from disk** → 指向 `unity_mmoarpg/client_unity`。
   - 已内置 **CoplayDev Unity MCP (`com.coplaydev.unity-mcp` 10.3.x)** 嵌入式包（无需系统 PATH 配 `git`），打开后可在顶部菜单 **`Window → MCP for Unity`** 查看连接状态（服务端已配置到 Antigravity `mcp_config.json`）。
   - 首次打开后，点击顶部菜单 **`山河剑行 → 一键初始化 MMO 场景与角色预制体`**，自动生成角色预制体、配置图标并保存主场景 `Assets/Scenes/MainMMO.unity`。
3. **运行与多开联机**：
   - 点击 Unity Play 按钮，输入 `127.0.0.1:7891`、账号与外装即可进入江湖。
   - 构建 Windows 客户端或配合 Unity Multiplayer Play Mode 多开窗口，即可同屏组队共斗世界首领。

## 自动化验证命令（本机可离线直接运行）

```powershell
# Rust 权威服务端单元测试 + 形式化不变量 + 32 并发客户端 TCP 压测
$env:CARGO_HOME='G:\反重力\ai软件\rust\cargo'; $env:RUSTUP_HOME='G:\反重力\ai软件\rust\rustup'
$env:PATH="G:\反重力\ai软件\rust\cargo\bin;G:\反重力\ai软件\rust\mingw\mingw64\bin;$env:PATH"
cd unity_mmoarpg\server_rust
cargo test -- --nocapture
```
