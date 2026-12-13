# 开发说明（Claude Code 必读）

《山河剑行》现为 **Unreal Engine 5.9 单引擎项目**，Godot / Unity 已弃用（历史见 Git 标签）。完整规则以 `AGENTS.md` 为准。

## 权威文档
- `AGENTS.md` — 项目规则、工具路径、验证门禁
- `ue5_mmoarpg/README.md` — UE 工程结构、构建与游玩方式
- `README.md` — 目录总览、版本标签、待办
- `docs/story-data.md`、`docs/gameplay-spec.md`、`docs/ui-spec.md`、`docs/dialogue-v1.md` — 引擎无关的设计规格

## 工作约束
- 只用 UE 5.9；不要在主分支重新加入 `project.godot`、GDScript、Unity 工程等文件。
- 只在本目录内改动；不改系统、不装系统包、不联网下载素材。
- 关卡/资产构建走 `ue5_mmoarpg/Scripts/ue5_build_world.py`（幂等），完成标志 `UE5_BUILD_WORLD_OK`。
- 网络协议三处同步：`server_rust/src/protocol.rs`、`ue5_mmoarpg/Source_MMO_Ref/ShanheNetProtocol.h`、`ue5_mmoarpg/Scripts/ue5_mmo_live_test.py`。
- 手写中文注释；改动小而可回滚，不要大重构。
- 没跑过的验证一律写"未验证"。
