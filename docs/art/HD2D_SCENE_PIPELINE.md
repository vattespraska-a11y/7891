# 《山河剑行》Godot 4.7 HD-2D 质感场景落地手册

> 对应《武侠MMO_画面风格提示词.md》第四节，所有配置均已直接落地至工程代码：
> - 场景世界与光照：[world_3d.gd](../../scripts/world3d/world_3d.gd)
> - 固定机位与移轴景深：[hd2d_camera_rig.gd](../../scripts/world3d/hd2d_camera_rig.gd)
> - 场景点阵着色器：[hd2d_world_pixel.gdshader](../../shaders/hd2d_world_pixel.gdshader)
> - Compatibility 替代层：[hd2d_compat_tiltshift.gdshader](../../shaders/hd2d_compat_tiltshift.gdshader)

---

## 1. 场景模块尺寸与像素密度规则（防 mixels）

- **统一公式**：$$\text{meters\_per\_tile} = \frac{\text{texture\_size\_px}}{\text{texels\_per\_meter}}$$
  本工程默认 `texture_size_px = 64.0`，`texels_per_meter = 32.0` `[PLACEHOLDER · 需 PC 1080p 与手机端 1:1 截屏验证]`，即每张 `64×64` 点阵贴图严格铺满 `2.0m × 2.0m` 世界面积。
- **着色器级硬约束**：在 `hd2d_world_pixel.gdshader` 中，通过 `v_world_pos` 与 `v_world_normal` 做**硬主轴选面投影**（`abs(n.y)` / `abs(n.x)` / `abs(n.z)` 三选一，**不做软混合三平面**以免斜角处把像素混糊）。
- **违反后会出现的视觉问题**：
  1. **Mixels（像素大小不一）**：大石块像乐高粗块、旁边的木窗像精细矢量画，画面像两款游戏拼贴（对应《江南水乡场景.png》柳树过粗问题）；
  2. **拉伸畸变**：长墙直接拉伸同一份 UV 导致砖块变面条；
  3. **闪点/摩尔纹**：密度过高（>64 px/m）在 42° 俯视远距移动时会剧烈闪烁。

---

## 2. 固定机位构图参数与 Rationale

| 参数 | 工程默认值 | 区间 | Rationale |
| --- | --- | --- | --- |
| 俯角 `pitch_deg` | **45.0°**（风格锚点 v1 锁定） | `30°–50°` | 严格遵循风格锚点 v1 固定 45° 俯视近等轴构图，确保 20 人同屏零重叠遮挡与四边落地可读 |
| 垂直视场角 `fov_deg` | **28.0°** `[PLACEHOLDER]` | `22°–35°` | **HD-2D 微缩感核心秘密**：窄 FOV（长焦压缩）大幅削弱透视近大远小，既让点阵墙面保持整齐像素栅格，又使移轴景深的焦平面几乎平行于角色所在水平线 |
| 默认机位距离 `zoom_distance` | **19.5 m** `[PLACEHOLDER]` | `7.5m–34.0m`（滚轮/手势可推拉） | 配合 `FOV 28°` 与 `42°` 俯角，屏幕纵向可视约 `14m` 地面深度，主角占画面高约 `11%–13%`，单屏可清晰容纳完整石桥广场或 20 人演武坪 |
| 近/远裁切面 `near / far` | `0.5m / 240.0m` | — | 足够高的 `near`（≥0.5m）保证 Mobile/GLES3 24-bit 深度缓冲精度，杜绝远景房檐 Z-fighting |

---

## 3. 移轴景深围绕主角设定 + Compatibility 替代方案

### 3.1 Forward+ / Mobile 原生景深（`CameraAttributesPractical`）
每帧计算相机到主角胸口（`player.global_position + Vector3(0, 1, 0)`）的实时欧氏距离 $d$：
- **前模糊起点**：`dof_blur_near_distance = max(1.2, d - 5.2)`（过渡带 `4.5m`）`[PLACEHOLDER]`
  - Rationale：镜头前方 5.2m 以内的近景屋檐/树梢自然柔化，而主角身前 2–3 身位内的敌人与地面提示绝对锐利。
- **远模糊起点**：`dof_blur_far_distance = d + 7.5`（过渡带 `10.0m`）`[PLACEHOLDER]`
  - Rationale：留出约 `12.7m` 清晰焦带覆盖整个战斗场地（包括远程剑气射程），远处城镇与远山渐入柔和虚化。
- **Mobile 性能保护（真机调优后定版）**：实测 Android 手机端 `Mobile` 渲染器下硬件散景景深易引发移动 GPU 掉帧卡顿，因此 `Mobile` 与 `GL Compatibility` 默认统一走轻量 5-tap 移轴替代层（`hd2d_compat_tiltshift.gdshader`），硬件散景景深保留给 PC `Forward+` 端。

### 3.2 GL Compatibility 渲染器替代方案（不依赖硬件 DoF）
Compatibility 渲染器（GLES3 / Web）**完全不支持** `CameraAttributesPractical` 景深、SSAO 与体积雾。本工程采用**三件套无痛降级**（由 `Hd2dCameraRig.apply_renderer_profile()` 自动切换）：
1. **自动关闭高代价硬件景深**，在 `Mobile` 与 `GL Compatibility` 上统一启用位于 HUD 下方的 `CompatTiltShiftRect`（`shaders/hd2d_compat_tiltshift.gdshader`）：以主角屏幕纵向位置 `focus_y = 0.54` 为中心留出 `±0.22` 绝对锐利焦带，仅对屏幕最上缘与最下缘做 5-tap 轻量柔化，且严格遵循风格锚点 v1 **关闭暗角（`vignette_strength = 0.0`，四边与中心等亮）**；
2. **保留指数空气透视雾**（`Environment.fog_enabled = true`, `FOG_MODE_EXPONENTIAL`）：GL Compatibility 原生支持基础指数雾，利用冷青灰雾层拉开前中远景层次；
3. **显式颜色环境光**（`AMBIENT_SOURCE_COLOR`）：弥补 Compatibility 无默认清屏环境光回退的坑（参考 `godot-3d-essentials`）。

---

## 4. 点阵贴图在 3D 模型上的采样配置（不糊原则）

1. **着色器采样器强制声明**：`uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_enable;`
   - **严禁写 `filter_linear` 或 `filter_nearest_mipmap`**：`filter_nearest` 强制单级最近邻采样，即使贴图默认带 mipmap 也不会在 42° 斜视角发糊。
2. **贴图导入与压缩规范**：
   - 尺寸必为 4 的倍数（推荐 `64×64` / `128×128`），避免 ETC2/ASTC 边缘补齐产生接缝；
   - 仅反照率色贴图使用 `source_color`（sRGB）；若未来引入数据遮罩贴图，禁止加 `source_color`。
3. **防缝与防闪烁**：无缝平铺贴图在导出前必须经 3×3 拼接验收；相机拉远超过 `32m` 时依靠空气透视雾自然柔和远景高频细节，而非开线性模糊。

---

## 5. 可直接运行的 `WorldEnvironment` + `CameraAttributesPractical` 配置示例

以下代码与 [world_3d.gd](../../scripts/world3d/world_3d.gd) 及 [hd2d_camera_rig.gd](../../scripts/world3d/hd2d_camera_rig.gd) 保持 1:1 同步：

```gdscript
# 1) 暖夕照主光 + 冷环境光 + AgX + 薄雾（Forward+ / Mobile / Compatibility 全部有效）
var sun := DirectionalLight3D.new()
sun.rotation_degrees = Vector3(-42.0, -36.0, 0.0)
sun.light_color = Color("#ffd59c")
sun.light_energy = 1.48                # [PLACEHOLDER]
sun.shadow_enabled = true
sun.directional_shadow_max_distance = 110.0

var env := Environment.new()
env.background_mode = Environment.BG_SKY
var sky := Sky.new()
var sky_mat := ProceduralSkyMaterial.new()
sky_mat.sky_top_color = Color("#5d7e92")
sky_mat.sky_horizon_color = Color("#e8c398")
sky.sky_material = sky_mat
env.sky = sky
env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
env.ambient_light_color = Color("#6f8da4")
env.ambient_light_energy = 0.62        # [PLACEHOLDER]
env.tonemap_mode = Environment.TONE_MAPPER_AGX
env.fog_enabled = true
env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
env.fog_light_color = Color("#cdd4ce")
env.fog_density = 0.0042               # [PLACEHOLDER]

# 2) 固定机位 + 围绕主角的移轴景深（Forward+ / Mobile 生效；Compatibility 自动切 5-tap 后处理）
var attrs := CameraAttributesPractical.new()
attrs.dof_blur_near_enabled = true
attrs.dof_blur_far_enabled = true
attrs.dof_blur_near_distance = maxf(1.2, focus_dist - 5.2)   # [PLACEHOLDER]
attrs.dof_blur_far_distance = focus_dist + 7.5               # [PLACEHOLDER]
attrs.dof_blur_near_transition = 4.5
attrs.dof_blur_far_transition = 10.0
attrs.dof_blur_amount = 0.075                                # Mobile 降为 0.045
camera.attributes = attrs
```
