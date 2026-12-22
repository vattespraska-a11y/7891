# 游戏

《山河剑行》是一款国风武侠角色扮演游戏。本分支（`godot-2d`）为 **Godot 4.7.2 · v0.10.0「青溪河谷」PC 预览版**，并在 v0.10.0 基础上完成了四轮混合架构重构（结合 UI 轻 MVVM、Type Object 数据驱动、Godot 场景树组合与空间哈希 AoI 索引，详见 [混合架构说明](docs/architecture-hybrid.md)）。可在青溪村探索、交谈、触发机缘、回合战斗，也可按 `F8` 进入独立河谷场景步行看景。

![青溪河谷浅滩，运行导出包后截取的游戏画面](docs/valley/valley1.png)

[河岸](docs/valley/valley0.png) · [远山](docs/valley/valley2.png) · [林下](docs/valley/valley3.png)

## 从源码运行

用 **Godot 4.7.2** 打开根目录 `project.godot`，等待资源导入后按 `F5`。也可以在项目根目录执行：

```sh
godot --headless --import
godot --path .
```

首次运行会生成本机 `.godot/` 导入缓存。单机游玩无需启动 Rust 服务。若设备不支持 Forward+，可用 `godot --path . --rendering-method gl_compatibility` 启动。

| 场景 | 操作 |
| --- | --- |
| 单机自由活动 | `WASD` / 方向键移动，`E` / `Enter` 交谈与探察，`J` / `Space` 攻击，`Q` / `Shift` 轻功，`F` 听风剑意，`R` 调息/煎药，`H` 服药 |
| 界面与全屏 | `M` 山河图（点击地名快速传送），`B` / `I` 行囊，`F11` 桌面全屏 |
| 村庄视角与环境 | `V` 或右上「镜」切换俯视与越肩，`F6` 或「季」切换四季预览（带四季词条），`F7` 随机换景 |
| 进入河谷 | 单机自由活动时按 `F8`（对话、战斗、打开菜单或联机期间禁用） |
| 河谷步行与取景 | `WASD` 行走，`Shift` 加速，按住鼠标右键转头；`1`~`4` 切河岸/浅滩/远山/林下机位，`0` 或移动恢复步行 |
| 返回村庄 | 按 `Esc` 或 `F8` 返回，恢复原地图位置与时钟状态 |

## 当前真实进度与局限

### 已实现内容
- **单机主世界与剧情**：16 区块 240m×240m 地图、3 章主线 + 5 条支线、42 条动态机缘（6 处采集 / 13 个宝箱 / 2 道光柱 / 6 场野外战 / 15 处碑刻奇遇，每 24 游戏分钟刷新）、31 名剧情与散人 NPC、回合制战斗、四宗门派心法、市集/悬赏、带 `.bak` 恢复和 `DQ-05` 存盘失败回滚的本地原子存档（v1~v3 兼容）。
- **青溪河谷独立预览场景**：独立物理世界，地形由 Blender 建模，采用 Poly Haven CC0 1K 贴图、分块植被、草叶风动与独立反射相机水面。
- **混合架构重构（已完成第 1~4 轮，见 [docs/architecture-hybrid.md](docs/architecture-hybrid.md)）**：
  - **Type Object 数据驱动**：静态物品/心法/装备/悬赏/加载贴士/四季词条统一收敛至 `data/catalog.json` + 只读 `ItemCatalog`，14 组战斗档案外置 `data/battles.json` + `BattleData`，3 处场景预设、13 处剧情点与空间/LOD 预算外置 `data/world_config.json` + `WorldConfig`；
  - **纯规则与无状态视图模型**：拆出 `InventoryRules`、`BountyRules`、`QuestRules`、`QuestConditions`、`SaveCodec` 及无状态 `InventoryViewModel`、`HudViewModel`、`BattleViewModel`；
  - **开放世界空间索引与组合构建**：引入二维均匀空间哈希网格 `SpatialHashGrid`（16m 格网 $O(1)$ 邻域/AoI 查询）与 `_chunk_lookup`（$O(1)$ 区块查表），将几何装配与人群滞回 LOD 抽离为 `WorldGeometryBuilder` 与 `CrowdLodScheduler`（`world_3d.gd` 由 963 行精简至 373 行）；
  - 生产脚本跨模块私有成员（`._`）访问已清零；修复了煎药/领赏/任务派发/机缘与战后结算重复触发 `changed`、商店关闭按钮遮挡、联机刷新重现单人任务栏、独立释放 HUD 时 `VillagePanel` 孤立节点泄漏等缺陷。
- **局域网游客联机（`server_rust/`）**：基于 Rust `tungstenite`/`serde` 与 Godot `WebSocketPeer`，支持青溪村双人互见、20 Hz 位置同步、世界/小队聊天、建队/入队/离队与村心木人服务端权威合练。联机期间暂停单人交互且不改写单机存档。

### 未达标与未验证项（如实说明）
- **人物与动作**：主角使用 27 骨蒙皮与代码驱动姿势插值，**尚无 `AnimationPlayer`/`AnimationTree` 动捕动画、面部表情系统与布料物理**，距离《永劫无间》级写实人物与动作存在代际差距。
- **河谷写实度与玩法**：河谷地形为原创合成，**未采用真实地点测绘/DEM 数据**，未达到实景摄影级真实感；河谷内目前仅供步行看景，尚无任务、NPC、敌人、四季联动、游泳或联机同步。
- **PC 独显、音频与整包未验证**：PC 截图由无独显 Linux 服务器的 Xvfb + `GL Compatibility` + Mesa 软件渲染生成；**尚未在实体独立显卡上验证 Forward+、1080p 60 帧、显存峰值、真实音频播放与完整桌面安装包**。
- **Android 仅完成局部河谷短测**：使用 Godot 4.7.2 + Adreno 750 + Vulkan Mobile 在隐藏虚拟屏单独加载 `valley/river.tscn`（1280×720、浅滩固定机位限帧 30），连续 6.242 秒绘制 64 帧，平均约 **10.3 帧/秒**，流畅度仍需优化；**完整 APK、手机触控与音频均未验证**。
- **联机仅限局域网游客会话**：未实现账号鉴权、公网 TLS（`wss://`）、服务端持久存档、MMO 经济/任务同步及高并发压测，请勿将游客服务直接暴露到公网。

[手机河岸](docs/valley/mobile0.png) · [手机浅滩](docs/valley/mobile1.png) · [手机远山](docs/valley/mobile2.png) · [手机林下](docs/valley/mobile3.png)

## 局域网游客服启动

在已安装 Rust 工具链的机器上执行：

```sh
cd server_rust
cargo run --locked --release --features online --bin shanhe_online
```

默认监听 `localhost:7892`。两个客户端点击右上角「盟」，填入不同侠名连接 `ws://localhost:7892` 即可测试同屏、组队与合练木人。局域网联测时设置 `SHANHE_WS_BIND=0.0.0.0:7892`。

## 自动化检查与复测结果

以下命令已在 Linux ARM64 + Godot 4.7.2 无头环境下实际执行通过（仅代表静态、无头逻辑、协议与结构检查，**不能替代实体 GPU/音频/真机验证**）：

```bash
# 1. 静态门禁（107 文件，0 错误 0 警告，含 catalog/battles/world_config 全量校验）
python3 check_godot_project.py .

# 2. 无头资源导入（0 错误）
godot --headless --path . --import --quit

# 3. 全部 10 个着色器解析检查
godot --headless --path . --script res://tests/compile_shaders.gd

# 4. 3D 场景与加载入口检查（SHANHE_READY 10/10，problems=0）
godot --headless --path . --script res://tests/check_3d_scene.gd
godot --headless --path . --script res://tests/check_entry.gd
godot --headless --path . --script res://tests/check_entry.gd -- sequential

# 5. 主工程自动化回归（456 项全通过，0 失败，退出 0 RID/ObjectDB 泄漏）
godot --headless --path . --script res://tests/run_tests_hd2d.gd

# 6. 青溪河谷无头回归（10 项全通过）与 60 帧无头冒烟（0 ERROR）
godot --headless --path . --fixed-fps 60 --script res://tests/test_river.gd
godot --headless --path . --fixed-fps 60 --quit-after 60

# 7. 本机双客户端 WebSocket 真联机冒烟（需 shanhe_online 可执行文件）
python3 tests/run_live_village.py /path/to/shanhe_online godot
```

## 源文件与素材署名

- [河谷建模工程与复建步骤](tools/Blender_Qingxi/README.md)
- [河谷素材署名（Poly Haven CC0）](valley/CREDITS.md) 与 [来源清单](docs/valley_sources.json)
- [音乐与音效署名](CREDITS-AUDIO.md)
- [历史 UE 5.9 工程所在的 main 分支](https://github.com/vattespraska-a11y/7891/tree/main)

本仓库不含任何商业游戏拆包素材、真实服务器 IP、口令或私钥。
