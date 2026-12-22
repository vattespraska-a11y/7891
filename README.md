# 游戏

《山河剑行》是一个开发中的国风武侠角色扮演游戏项目，当前围绕单机探索、回合战斗、局域网多人互动与山水场景持续迭代。仓库按引擎分分支维护，各分支的代码与实测结果严格分开记录。

## 分支导览

| 分支 | 状态 | 内容 | 入口 |
| --- | --- | --- | --- |
| [`godot-2d`](https://github.com/vattespraska-a11y/7891/tree/godot-2d) | **当前活跃开发线** | Godot 4.7.2 · v0.10.0「青溪河谷」PC 预览版（含第 1~4 轮混合架构重构、空间哈希 AoI、Rust 游客联机与河谷 Blender 工程） | 切到 `godot-2d` 分支，用 Godot 4.7.2 打开根目录 `project.godot` |
| [`main`](https://github.com/vattespraska-a11y/7891/tree/main) | 历史留档（v0.7.4） | Unreal Engine 5.9 客户端工程与旧版 Rust TCP 服务端 | [UE 客户端工程](ue5_mmoarpg/ShanheMMO.uproject) · [服务端](server_rust/) |

## 当前真实进度（以 `godot-2d` 分支为准）

- **已实现玩法与重构**：
  - 16 区块开放世界、3 章主线与 5 条支线、42 条动态机缘（每 24 游戏分钟刷新）、31 名剧情/散人 NPC、回合制战斗、四宗心法、市集与悬赏、带 `.bak` 恢复及 `DQ-05` 存盘失败回滚的本地原子存档（v1~v3 兼容）。
  - 俯视/越肩双视角切换（`V`）、青溪本地四季预览与词条（`F6`）、随机换景（`F7`）、加载屏进度与江湖贴士（`scenes/loading.tscn`）。
  - 单机自由活动时按 `F8` 可进入独立「青溪河谷」步行观景（`1`~`4` 切换机位，`Esc`/`F8` 返回原地图）。
  - 已完成四轮混合架构重构（不强套单一 MVVM，参考 Nystrom《Game Programming Patterns》、Overwatch GDC 2017、ACM CSUR AoI 兴趣管理综述与 Godot 场景组合实践，详见 `godot-2d` 分支 `docs/architecture-hybrid.md`）：静态配置外置（`catalog.json`、`battles.json`、`world_config.json`）、纯规则与无状态视图模型、二维空间哈希网格 `SpatialHashGrid`（16m AoI 索引）与 `CrowdLodScheduler`、`WorldGeometryBuilder` 拆分，生产脚本跨模块 `._` 私有访问归零。
  - 局域网游客联机（`server_rust/` `shanhe_online`）：支持本机/可信局域网内双人同屏移动、世界/小队聊天、组队与青溪村心木人服务端权威合练。

- **已执行测试结果**：
  - Linux ARM64 + Godot 4.7.2 无头验证：静态门禁 107 文件 0 错误 0 警告、10 个着色器解析通过、3D 场景 0 问题、启动入口 threaded/sequential 双模式通过、**主工程 456 项自动化回归全通过（0 失败、0 泄漏）**、青溪河谷 10 项回归通过、60 帧无头冒烟 0 ERROR、跨版本双向存档互通通过、本机双客户端 WebSocket 真联机冒烟通过。
  - Android 局部场景短测（Adreno 750 / Vulkan Mobile，1280×720 单独加载 `valley/river.tscn`）：浅滩固定机位 6.242 秒绘制 64 帧，平均约 **10.3 帧/秒**（性能仍需优化）。

- **尚未达标与未验证项（如实说明）**：
  - **人物与动作**：主角仍为 27 骨程序姿势插值，无动捕、无面部表情系统与布料物理，未达到《永劫无间》级写实人物与动作标准。
  - **河谷场景**：采用原创合成地形与 Poly Haven CC0 1K 贴图，非真实地点测绘数据，未达到现场实拍级真实感；河谷暂未接入任务、NPC、四季联动与联机。
  - **真机与硬件性能未验**：PC 截图来自 Linux 软件渲染，**实体独立显卡 Forward+ 1080p 60 帧、显存峰值、真实音频播放、Android 完整安装包与手机触控均未验证**。
  - **MMORPG 正式能力未完成**：当前联机仅限本机/可信局域网临时游客会话，尚无公网账号鉴权、WSS、服务端持久存档与高并发压测。

> 详细运行、复测命令、河谷 PC/手机实渲截图与素材署名请直接查看 [`godot-2d` 分支 README](https://github.com/vattespraska-a11y/7891/tree/godot-2d)。
