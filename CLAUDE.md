# 开发说明（Godot 4.7.2 · 3D 卡通角色 + HD-2D 场景）

本分支是《山河剑行》的 **Godot 4.7.2 · 方向 3（3D 国风卡通角色 + HD-2D 质感场景）** 工程（原纯 2D 历史基线在标签 `v0.8.2-godot-2d-p0`，UE 5.9 主线在 `main`）。

- 入口：`project.godot` → `scenes/main.tscn` (`MainHD2D`)
- 3D+HD-2D 核心：`scripts/world3d/{hd2d_materials,character_rig_3d,hd2d_camera_rig,player_3d,npc_3d,encounter_3d,world_3d}.gd`
- 着色器：`shaders/{toon_character,toon_outline,hd2d_world_pixel,hd2d_water_pixel,hd2d_compat_tiltshift}.gdshader`
- 美术与管线规范：`docs/art/{ASSET_SPEC_HD2D,HD2D_SCENE_PIPELINE,STYLE_REVIEW_CHECKLIST}.md`
- 门禁与实机渲染脚本：`tests/{compile_shaders,check_3d_scene,run_tests_hd2d,capture_review_shots}.gd`
- 严禁写入硬编码密钥/IP 或混入 UE/Unity 文件。
