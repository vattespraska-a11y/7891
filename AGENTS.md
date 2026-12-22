# 《山河剑行》Godot 3D+HD-2D 分支规则（AGENTS.md）

适用范围：`godot-2d` 分支（自 `v0.9.0-godot-hd2d` 起按方向 3 升级为 **3D 国风卡通角色 + HD-2D 质感场景**；原纯 2D 基线已打标归档于 `v0.8.2-godot-2d-p0`）。`main` 分支保持纯 UE 5.9，不得互相混入对方引擎文件。

## 一、核心约束
- **引擎与渲染**：Godot **4.7.2**，GDScript 2.0；桌面端 `Forward Plus`，移动端 `Mobile`（低端机 / Web 回退 `GL Compatibility`）。所有角色与场景主风格必须在三种渲染器下保持主轮廓与色温一致；**Compatibility 不支持硬件景深/SSAO/体积雾**，必须由 `hd2d_compat_tiltshift.gdshader` + 指数雾降级替代。
- **3D 物理与移动**：使用 `Jolt Physics`，主角 `Player3D` 保持 `CharacterBody3D` + `_physics_process` 内 `move_and_slide()`，禁止用 `position +=` 跳过碰撞；地面碰撞体使用 `BoxShape3D` 而非受 Jolt 范围/符号约束的 `WorldBoundaryShape3D`。
- **坐标与存档约定**：世界坐标 1 单位 = 1 米，存档保持 `GameState.player_position`（`Vector3(x, 0, z)`）100% 向后兼容旧档。
- **美术管线红线**：
  - 角色主材质统一走 `shaders/toon_character.gdshader` + `next_pass: shaders/toon_outline.gdshader`；换装遵循 5 槽模块化（`BodySlot / HairSlot / OutfitSlot / WeaponSlot / AccessorySlot`）；
  - HD-2D 场景贴图尺寸须为 4 的倍数，按双轨材质执行（决议见 `docs/art/ASSET_SPEC_HD2D.md` §3.1）：
    - 地形 / 旧 GLB 回退：走 `shaders/hd2d_world_pixel.gdshader`，`filter_nearest` + `use_world_texel_density = true` 锁定 `32 px/m`（严禁 mixels）；
    - 地标 / 建筑 / 核心道具 GLB：自带 UV + `512 px/m` 内嵌可平铺 albedo，走 `shaders/hd2d_model_albedo.gdshader`（`filter_linear_mipmap`），不得再套 32 px/m 世界点阵材质；
    - 低模植被 / 岩石：硬边哑光纯色或顶点色，无贴图（可选双面），走 `make_faceted_matte_material()`；
  - 主角贴图：骨架版主档 `2048×2048`（`1024×1024` 回退），运行时 5 槽版保持纯色 toon 材质以支持阵营/门派染色。

## 二、验证门禁（全部必须退出码 0）
每次改动场景、着色器、脚本或数据后，必须执行：
1. `python3 check_godot_project.py .`（0 errors）
2. `godot --headless --path . --import`
3. `godot --headless --path . --script res://tests/compile_shaders.gd`（零 `SHADER ERROR`）
4. `godot --headless --path . --script res://tests/check_3d_scene.gd`（0 场景可见性/光照/相机缺陷）
5. `godot --headless --path . --script res://tests/run_tests_hd2d.gd`（退出码 0，0 failed）+ `godot --headless --path . --fixed-fps 60 --quit-after 60 res://scenes/main.tscn`（零 `ERROR:` / `SCRIPT ERROR`）

## 三、安全与诚实汇报
- 严禁写入硬编码 IP、密钥、Token、密码。
- 未经真机测试的数值标 `[PLACEHOLDER · 附假设与验证路径]`；未实测项一律标明"未验证"。
