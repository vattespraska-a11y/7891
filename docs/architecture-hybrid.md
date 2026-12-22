# 游戏混合架构说明（开源模式与论文参考）

本项目**没有全盘照搬单一 MVVM 模板**，而是结合 Godot 4 场景树特性与开源/学术界成熟的游戏工程模式，按子系统特点采用**混合分层架构**：

## 1. 各子系统选型与参考来源

| 子系统 | 采用架构模式 | 参考来源 | 项目落地文件 |
| --- | --- | --- | --- |
| 静态内容与平衡配置 | **Type Object（类型对象）+ 数据驱动只读目录** | Robert Nystrom《Game Programming Patterns》Type Object；Timothy Ford《Overwatch Gameplay Architecture and Netcode》(GDC 2017) | `data/catalog.json` + `ItemCatalog`、`data/battles.json` + `BattleData`、`data/world_config.json` + `WorldConfig` |
| 核心状态与业务规则 | **单一运行态所有者 + 纯规则模块 + 原子事务/回滚** | Domain-Driven Design / 事务快照回滚（`DQ-05`） | `GameState`（运行态所有者）+ `InventoryRules`、`BountyRules`、`QuestRules`、`QuestConditions`、`SaveCodec` |
| UI 界面与弹窗 | **无状态 ViewModel（轻 MVVM）+ 信号驱动** | Godot 官方文档「Call down, signal up」；`AI-GAME-ARCHITECTURE.md` | `InventoryViewModel`、`HudViewModel`、`BattleViewModel` + `GameHUD` / `BattlePanel` |
| 开放世界空间检索与 MMO 演进 | **均匀二维空间哈希网格（Spatial Hash Grid / AoI）** | Robert Nystrom《Game Programming Patterns》Spatial Partition；Boulanger, Kienzle & Verbrugge (NetGames 2006)《Comparing Interest Management Algorithms for Massively Multiplayer Games》；Liu & Theodoropoulos (*ACM Computing Surveys*, 2014)《Interest Management for Distributed Virtual Environments: A Survey》 | `scripts/world3d/spatial_hash_grid.gd`（16m 格网，`upsert/remove/query_radius/query_nearest`）+ `ShanheWorld3D._chunk_lookup`（O(1) 区块查表） |
| 3D 世界装配与人群渲染预算 | **场景树组合 + 滞回预算 LOD 调度** | Godot 官方最佳架构实践（Composition over Inheritance）；近远景预算控顶与滞回防抖 | `scripts/world3d/world_geometry_builder.gd`、`scripts/world3d/crowd_lod_scheduler.gd`、`scripts/world3d/world_3d.gd` |
| 多人联机（演进基础） | **权威服务端 20Hz Tick + 客户端表现投影** | 权威状态同步（参考 Overwatch/MMO 服务端隔离客户端本地存档原则） | `server_rust/`（`shanhe_online`）+ `scripts/online/village_session.gd` |

## 2. 为什么不把全部系统硬改成 MVVM？

1. **MVVM 适合 UI 与表单层**：背包、商店、任务栏、战斗面板频繁迭代展示文案和按钮状态，把格式化逻辑放进无状态 ViewModel 可在不启动 UI 场景的情况下直接单测。
2. **3D 世界与空间检索需要面向数据的结构**：开放世界 NPC、动态机缘与未来 MMO 远端玩家随规模增长时，全场景树遍历（`get_nodes_in_group` $O(N)$）会成为瓶颈；引入 `SpatialHashGrid` 将邻域查询收敛到局部格子（$O(1)$ 查桶），同时为后续服务端/客户端 AoI（兴趣区）裁剪提供统一原语。
3. **世界几何构建与运行态调度职责正交**：把 550+ 行地形/水乡/演武场/GLB 碰撞构建抽离为 `WorldGeometryBuilder`，把带滞回防抖的视口人群 LOD 分配抽离为 `CrowdLodScheduler`，让 `ShanheWorld3D` 回归轻量的场景协调者角色。

## 3. 核心架构不变量（已纳入自动化与静态门禁）

- 生产脚本跨对象私有成员（`._`）直接访问必须为 **0**。
- 所有静态配置 JSON 须在 `check_godot_project.py`（Gate 1）通过 schema 与交叉引用校验，运行时经由只读字典/数组对外暴露。
- 状态变更（煎药、领赏、任务事件、机缘奖励、战后胜利结算）原子落账后仅发 **1 次** `changed`；涉及支线奖励的对话结算遵循 `DQ-05` 存盘失败自动回滚。
- 存档维持 v1~v3 向后兼容与未知字段/未来块原样无损透传。
