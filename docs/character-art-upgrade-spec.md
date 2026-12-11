# 《山河剑行》3D 角色建模、贴图与提示词重制规范（Blender 5.3.0 / Godot 4.7.2 双端）

> **文档定位**：针对当前版本角色存在的“面部偏非人感、UV 碎岛导致五官模糊与法线噪斑、单材质塑料感、配饰穿模及武器与立绘不符”问题，锁定下一阶段 **Blender 5.3.0 专业手工雕刻/重拓扑/分区烘焙** 与 **双端 PBR 着色** 工程基准。本文件归档于 `docs/`，不打入导出包。

---

## 一、现状实测问题诊断

基于实机截图（[shenyan_close.png](file:///g:/反重力/游戏/godogen-shanhe-fe-master/captures/shenyan_close.png)、[shenyan_attack.png](file:///g:/反重力/游戏/godogen-shanhe-fe-master/captures/shenyan_attack.png)）、立绘参考（[shenyan_portrait.png](file:///g:/反重力/游戏/godogen-shanhe-fe-master/assets/portraits/shenyan_portrait.png)）、当前构建脚本（[blender_build_characters.py](file:///g:/反重力/游戏/godogen-shanhe-fe-master/tools/blender_build_characters.py)）及导出资产（[shenyan_hero.glb](file:///g:/反重力/游戏/godogen-shanhe-fe-master/assets/glb/opt/shenyan_hero.glb) / [shenyan_shenyan_Tex.jpg](file:///g:/反重力/游戏/godogen-shanhe-fe-master/assets/glb/opt/shenyan_shenyan_Tex.jpg) / [shenyan_shenyan_Tex_Nrm.png](file:///g:/反重力/游戏/godogen-shanhe-fe-master/assets/glb/opt/shenyan_shenyan_Tex_Nrm.png)）的直接核查，主要缺陷如下：

1. **解剖与造型失真（“非人感”主因）**
   - `prepare_base_and_head()` 将 `sintel.glb` 卡通风格头部网格嫁接到通用人体 `base.glb` 上，并通过 `sculpt_mature_male_head()` 纯数学系数硬拉宽下颌与压缩颅顶，导致鼻梁、眉弓、颧骨与唇周缺乏真实肌肉骨点支撑，五官僵硬狭长。
   - **眼球无神**：眼球与皮肤混在同一不透明材质内，无独立虹膜凹陷与低粗糙度透明角膜高光（眼神光），在阴影下显得死黑空洞。
   - **头发与服饰穿模**：侧脸发束以硬质条块贴面包裹，交领处红蓝三角装饰生硬突兀，下摆接近硬锥壳体，肩颈、腕部护腕过渡生硬。
   - **主角武器与立绘不一致**：当前 [shenyan_hero.glb](file:///g:/反重力/游戏/godogen-shanhe-fe-master/assets/glb/opt/shenyan_hero.glb) 挂载 `weapons/Katana.glb`（日式弯刀），与立绘 [shenyan_portrait.png](file:///g:/反重力/游戏/godogen-shanhe-fe-master/assets/portraits/shenyan_portrait.png) 中的**中式直身双刃汉剑**严重不符；同时模型残留未清理的 42 顶点 `Icosphere` 骨骼辅助网格。
2. **UV 破碎与贴图烘培瑕疵**
   - `bake_pbr_single_material()` 使用 `uv.smart_project(angle_limit=82°, island_margin=0.004)` 将 40,007 个顶点切碎为数百个多边形碎岛，导致**头部与面部在 2K 图谱中分到的像素极少**，五官细节和胡茬完全糊化。
   - 法线贴图（[shenyan_shenyan_Tex_Nrm.png](file:///g:/反重力/游戏/godogen-shanhe-fe-master/assets/glb/opt/shenyan_shenyan_Tex_Nrm.png)）在碎岛接缝和斜角面产生大量黄绿色/多色切线空间噪斑，进引擎后在面部留下黑斑与脏污感。
   - 全身皮肤、眼球、头发、粗麻衣袍、皮革与金属强行压缩在 **1 个材质槽** 内，难以对皮肤做独立的次表面暖调补光与柔和粗糙度控制，也无法对发梢做 `Alpha Clip`。
3. **运行时性能与法线覆盖回归（已在本轮代码修复）**
   - 此前每次启动会触发 [character_mesh_optimizer.gd](file:///g:/反重力/游戏/godogen-shanhe-fe-master/scripts/world/character_mesh_optimizer.gd) 在 GDScript 层逐顶点重走 `SurfaceTool` + `generate_normals()` + `PackedScene.pack()`，不仅造成启动耗时 ~27–45 秒，还会覆盖 Blender 原始法线。
   - 本轮已将干净单 surface 模型改为**直通快路径**（保留原生法线/切线、移除冗余背面 Pass、剔除 `Icosphere`），并在 [toon_char_front.gdshader](file:///g:/反重力/游戏/godogen-shanhe-fe-master/shaders/toon_char_front.gdshader) 与 [toon_char_vcol.gdshader](file:///g:/反重力/游戏/godogen-shanhe-fe-master/shaders/toon_char_vcol.gdshader) 中对自然肤色单独压低异常法线强度并注入轻量暖肤次表面补光，立即缓解死灰与斑驳感；但**解剖骨点、UV 布局与武器更换仍须在 Blender 5.3.0 按下文规范重制**。

---

## 二、Blender 5.3.0 专业人体建模与贴图重制规范

### 2.1 人体解剖与拓扑标准（禁止卡通头嫁接与 AI 生成网格）
- **核心红线**：所有人类角色本体网格（主角、BOSS、重要 NPC、杂兵）**严禁使用文生 3D AI 网格、严禁二次元或卡通头拼接**，统一在 **Blender 5.3.0**（`G:\反重力\New Folder\blender.exe`）完成雕刻、四边面重拓扑、绑定、烘焙与 GLB 导出。
- **比例与骨点**：
  - 成年男性主角/侠客采用 **7.3–7.5 头身** 东亚成年人体比例；成年女性 **7.2–7.4 头身**；身高精确对齐米制（`1 unit = 1 m`），脚底精确贴合 `y = 0`（导出 Godot Y-up 前完成 Apply Transform）。
  - 颧骨、眉弓、鼻背与鼻翼转折、人中、上下唇厚度、下颌角（Gonion）与颏隆凸（Chin）、胸锁乳突肌、锁骨窝及喉结均须在高模阶段按真实解剖塑造。
- **拓扑与布线**：
  - **纯四边面（Quad）主导拓扑**（三角面仅允许藏于发际线内或腋下等隐蔽处，杜绝 N-gon 与孤立悬浮面）。
  - **面部同心环布线**：眼轮匝肌环形线、口轮匝肌环形线、鼻唇沟循环线清晰连续，保证微笑/皱眉/张口无挤捏。
  - **四肢关节三环线**：肩、肘、腕、髋、膝、踝至少保留 3 圈完整支撑环线，弯曲 90°–120° 不塌陷。
- **眼球分层结构**：
  - 内层球体：巩膜（微黄白带淡血丝边缘）+ 微微内凹的深棕虹膜 + 瞳孔（独立 `UV` 居中）。
  - 外层角膜罩：略微外凸包围虹膜的薄壳（`Roughness 0.04–0.08`、`SPECULAR 0.65`、`Coat/Clear` 反射高光，Android `Mobile` 渲染器下走低粗糙度半透光泽片或高光叠加，禁止在主身体材质里糊死）。
- **头发与中式衣袍规范**：
  - **发髻与发丝**：束发主髻使用整洁低模体积块打底，外层与鬓角/额前碎发使用 **3–4 层交叉曲线导出的带状 UV 发片（Hair Cards）**，启用 `Alpha Clip`（Scissor `0.45–0.55`，严禁 `Alpha Blend` 排序穿帮），配各向异性发丝方向/Alpha/AO 贴图。
  - **汉服/江湖劲装**：交领右衽领缘独立翻折、腰带与革带分件包裹加厚、衣摆按布料重力做出垂直垂坠折痕；**移动端禁用实时布料物理**，下摆与宽袖摆统一靠骨骼权重（裙摆前/后/左/右次级骨）+ 轻量顶点微摆实现。
- **主角兵器更换**：
  - 移除 `weapons/Katana.glb`，按 [shenyan_portrait.png](file:///g:/反重力/游戏/godogen-shanhe-fe-master/assets/portraits/shenyan_portrait.png) 制作**中式双刃直身汉剑**：`SM_Weapon_Jian_Blade_LOD{0|1|2}`（金属剑身 + 云纹/夔龙铜剑格 + 缠皮长剑柄 + 铜剑首）与 `SM_Weapon_Jian_Scabbard_LOD{0|1|2}`（深褐木胎覆皮/铜箍剑鞘，鞘口内壁完整封口）。

### 2.2 四材质分区与专用 UV 分配（严禁全身 `smart_project`）

彻底废除 `smart_project(82°)` 单贴图混烤，按材质物理特性与像素密度需求拆为 **4 个标准材质槽**（总 UV 套数每材质 ≤ 2 套，严守 ≤ 4 套红线）：

| 材质槽命名 | 涵盖部位 | UV 展开与接缝规范 | 分辨率与 PBR 通道 | 材质核心参数区间（PBR） |
|---|---|---|---|---|
| `M_Char_HeadSkin` | 头部、颈部、耳廓、双手露肤区 | 人工切线展 UV：**正脸+五官独占 UV 象限 ≥ 50% 面积**，接缝严禁过脸颊，统一藏于耳后、发际线与下颌底；严格保证零重叠、边距 `8–16 px`（2K 下） | **Desktop**：2048×2048（特写可选 4K）<br>**Mobile**：1024×1024<br>通道：Albedo（去光照）、Normal（OpenGL +Y，高模 16-bit 烘焙后无损压缩）、ORM（R=AO, G=Roughness, B=0）+ 次表面暖度遮罩 | **Skin**：去光照自然暖棕黄皮；鼻尖/唇/指节带微妙血色；Roughness 约 `0.42–0.58`（额/鼻梁微润 `0.40`，脸颊 `0.55`），Metallic `0.0` |
| `M_Char_Eyes` | 虹膜、巩膜、角膜高光罩 | 左右眼共享或并排规范圆形 UV 居中，保证虹膜纹理锐利 | **Desktop / Mobile**：512×512<br>通道：Albedo(+Alpha 仅角膜罩或高光叠加)、Normal（极轻角膜/虹膜凹凸）、Roughness `0.05–0.15` | 高清深褐虹膜纹理 + 明显径向纤维；角膜表面低粗糙度清澈高光，形成稳定眼神光 |
| `M_Char_Hair` | 顶髻底座、鬓角/脑后多层 Hair Cards | 发片按顺直发丝方向统一纵向排列（`V` 轴从发根到发梢），便于切线方向、发根 AO 渐变与高光带一致 | **Desktop**：1024×1024<br>**Mobile**：512–1024<br>通道：Albedo+Alpha（Alpha Clip 专用发丝透明度）、Normal（发丝细条纹）、ORM（发根暗色 AO） | 炭黑偏深青黑发色（避免纯黑 `(0,0,0)` 死黑无高光）；Roughness `0.38–0.55` 呈自然丝质光泽；**禁用 Alpha Blend** |
| `M_Char_Outfit` | 交领外袍、内衬、腰带、护腕、长裤、靴、玉佩、铜扣 | 服装按对称大块裁剪展开，领口/胸前/玉佩给予高 UV 密度；布纹、革纹按实际经纬朝向摆正 | **Desktop**：2048×2048<br>**Mobile**：1024×1024（杂兵可 512–1024 共用图集）<br>通道：Albedo（中性去光照）、Normal（织物经纬/皮纹/褶皱高模法线）、ORM（R=AO, G=Roughness, B=Metallic） | **粗麻/棉麻长袍**：Roughness `0.85–0.92`，Metallic `0.0`<br>**皮革护腕/剑带**：Roughness `0.50–0.65`，Metallic `0.0`<br>**青玉佩**：半哑光润泽 Roughness `0.25–0.35`<br>**黄铜带扣/金饰**：Metallic `0.85–0.95`，Roughness `0.28–0.38` |

> **高模烘焙防噪斑铁律**：
> 1. 高模向低模烘焙法线时，**必须使用 Cage（包裹网格）+ 32-bit 浮点缓冲降采样至 16-bit PNG**，低模统一全部面平滑（Smooth）并由烘焙法线补偿硬边（切分 UV 岛处对应锐边，避免 82° 自动切碎导致孤岛尖角反光）。
> 2. **Albedo 绝对去光照（Delighted）**：Albedo 不许画死硬黑影与高光亮斑，明暗起伏统一交由 Normal 与 AO + 实时光渲染完成。
> 3. **导出洁净度检查**：导出 `.glb` 前必须清理全部辅助网格（如 `Icosphere`、Cage、参考平面）、清空未使用材质/图像数据块，确保骨架统一重命名为标准骨骼层级且无多余空节点。

### 2.3 双端三角面预算、LOD 与压缩规范

| 资产定位 | Desktop LOD0 / LOD1 / LOD2（tris） | Mobile LOD0 / LOD1 / LOD2（tris） | Desktop 纹理压缩（BC 系列） | Android 主包纹理压缩（仅 ASTC，零 ETC2） | 渲染与碰撞红线 |
|---|---|---|---|---|---|
| **主角 `CH1`（沈砚 `SK_Char_Hero`）** | `35,000–60,000`<br>/ `17,500–30,000`<br>/ `7,000–12,000` | `18,000–28,000`<br>/ `9,000–14,000`<br>/ `3,600–5,600` | Albedo `BC7`/`BC1`<br>发片含 Alpha `BC7`/`BC3`<br>Normal `BC5`<br>ORM `BC7`/`BC1` | Color/Alpha `ASTC 6×6`（主角面部/眼可 `ASTC 4×4`）<br>Normal & ORM **`ASTC 4×4`** | Godot `Mobile` 渲染器；禁 SSAO/SSR/SDFGI/体积雾；角色碰撞仅用 `CapsuleShape3D`，严禁调用 `create_trimesh_shape()` |
| **重要 NPC `CH3`（林照晚/守门长老/隐士）** | `25,000–40,000`<br>/ `12,500–20,000`<br>/ `5,000–8,000` | `12,000–18,000`<br>/ `6,000–9,000`<br>/ `2,400–3,600` | 同上（HeadSkin 2K / Mobile 1K） | Color `ASTC 6×6` / Normal & ORM `ASTC 4×4` | 15m 外冻结次级骨骼/头发摆动，12m 外关实时投影改用 Blob 影 |
| **杂兵 / 散人 `CH4`（断魂谷巡卫等）** | `10,000–15,000`<br>/ `5,000–7,500`<br>/ `2,000–3,000` | `6,000–10,000`<br>/ `3,000–5,000`<br>/ `1,200–2,000` | 共用图集 1K，`BC1`/`BC5`/`BC7` | Color `ASTC 6×6` / Normal & ORM `ASTC 4×4` | 推荐 1–2 共享材质批处理，同屏 NPC 渲染上限 ≤ 10 |
| **中式直剑拆件 `C3`（剑身 + 剑鞘）** | 合计 `1,000–2,000`（剑身 `500–1,000` + 剑鞘 `500–1,000`） | 合计 `600–1,200`（剑身 `300–600` + 剑鞘 `300–600`） | `1024`（`BC1`/`BC5`/`BC7`） | `512–1024`，`ASTC 6×6` / `4×4` | 战斗攻击判定用独立 `Area3D + BoxShape3D`；剑鞘口内壁封口无穿帮 |

---

## 三、升级版中英文角色提示词库（可直接用于概念三视图与 Blender 制作参照）

> **边界重申**：
> - **`C1` / `C2` / `C7` / `C8`** 均为 **2D 正/侧/背三视图概念参考（不进引擎包，严禁附加 3D 网格约束块）**，专供 Blender 5.3.0 角色美术手工雕刻与重拓扑对照。
> - **`C3`** 为 **3D 兵器高模辅助提示词**，须附 `7.0-A` 实体封闭流形约束块，并在 Blender 硬表面阶段拆为带鞘与拔剑两件。

### `C1` 主角概念三视图 —— 沈砚（严格对齐 [shenyan_portrait.png](file:///g:/反重力/游戏/godogen-shanhe-fe-master/assets/portraits/shenyan_portrait.png)，对应 `CH1: SK_Char_Hero_LOD0`）

- **中文提示词（2D 文生图参考，不进引擎）**：
  > 写实中国武侠男性主角概念设计三视图（沈砚，约二十八至三十二岁江湖游侠），正/侧/背三视图同一画布水平等高并排，标准 A-pose，全身入镜，真实 **7.5 头身成年人体解剖比例**；写实东亚男性面容：剑眉微蹙、鼻梁挺直立体、颧骨与下颌骨点清晰自然、下巴与唇周保留轻微真实胡茬、深褐色有神采眼眸带清晰巩膜与自然高光、麦黄略经风霜的真实暖肤质感，绝非二次元或僵硬塑料人偶脸；黑色长发盘成紧凑高发髻并用古旧木簪横贯固定，额角与耳鬓垂落少量自然细碎发丝；身着宋明江湖制式青灰粗麻质感**交领右衽长袍**（内搭米白素布中衣交领），前臂衣袖自然卷起至小臂中段，双腕缠绕深炭灰布条护腕，腰间系宽幅深靛蓝布质缠腰并垂挂一枚圆环温润碧玉平安扣，下着深色武侠长裤与软底布靴；双刃中式直身汉剑单独置于画布右侧等比例垂直展示，不遮挡正侧背躯干结构；写实材质区分清晰（粗麻布纹理、细微皮革、素布缠带、青玉与暗铜配件），中性无强阴影均匀平光，干净浅灰纯色背景，无文字标注、无尺寸线、无水印、无 logo。

- **English Prompt (2D Concept Turnaround Only, Do Not Export to Engine)**:
  > Realistic Chinese wuxia male protagonist character turnaround sheet (Shenyan, wandering swordsman aged 28–32), front/side/back orthographic views aligned horizontally at equal height on one canvas, standard A-pose, full body in frame, **true-to-life 7.5-head adult human anatomical proportions**; realistic East Asian male facial anatomy with well-defined brow ridge, straight nose bridge, natural cheekbones and sculpted jawline, subtle realistic chin and upper-lip stubble, expressive dark-brown eyes with clear sclera and crisp corneal catchlights, warm weathered skin texture—never anime, doll-like, or plastic; black hair tied into a neat topknot pinned with a weathered wooden hairpin with a few natural loose temple strands; Song/Ming-inspired martial attire matching portrait reference: slate-grey coarse linen crossed-collar robe (jiaoling youren) over an off-white inner collar, sleeves rolled up to mid-forearm revealing dark charcoal cloth wrist wraps, wide deep-indigo wrapped fabric waist sash suspending a circular celadon jade bi-disc pendant, dark fitted trousers and cloth martial boots; double-edged Chinese straight Jian sword displayed vertically on the far right at true scale without occluding the front/side/back torso silhouettes; clear material separation (coarse linen weave, matte leather, cotton wraps, semi-translucent jade, aged bronze), neutral flat diffused lighting without harsh shadows, clean solid light-grey background, no text labels, no dimension lines, no watermark, no logo.

### `C2` BOSS 概念三视图 —— 断魂谷谷主（对应 `CH2: SK_Char_Boss_Duanhun_LOD0`）

- **中文提示词（2D 文生图参考，不进引擎）**：
  > 写实中国武侠玄幻偏写实 BOSS 概念设计三视图（断魂谷谷主，四十岁左右冷峻高瘦中年男性），正/侧/背三视图同一画布水平等高并排，标准 A-pose，全身入镜，真实 **7.5 头身成年男性解剖比例**；真实东亚中年男面相：眉骨深邃、太阳穴微凹、鼻梁瘦削高挺、唇线冷硬、眼眸沉冷带清晰眼神高光与真实肌理皮肤，束黑灰银丝混合长发配玄铁纹束发冠；玄黑与暗紫灰重磅织锦叠穿宽袖交领武袍，肩臂与前胸镶嵌做旧暗铁/青铜护肩与鳞片轻甲、肩甲边缘紧贴肩线自然承重（绝不漂浮或僵硬插片），腰封嵌铜兽扣配厚革悬带，深色皮靴带铁护胫；长柄中式重剑单独置于画布右侧垂直展示不遮挡正侧背躯干结构；写实锻铁、织锦暗纹、磨损皮革与苍白风霜肤质对比分明，中性均匀平光，干净浅灰背景，无文字标注、无尺寸线、无水印、无 logo。

- **English Prompt (2D Concept Turnaround Only, Do Not Export to Engine)**:
  > Realistic Chinese wuxia BOSS character turnaround sheet (Master of Duanhun Valley, gaunt austere ~40-year-old male), front/side/back orthographic views aligned horizontally at equal height, standard A-pose, full body in frame, **realistic 7.5-head adult male anatomical proportions**; lifelike East Asian middle-aged male face with deep brow ridge, gaunt cheekbones, sharp nose bridge, weathered skin pores, and crisp dark eyes with corneal catchlights; long charcoal-grey streaked hair bound by an iron hair crown; layered charcoal-black and muted dark plum heavy brocade wide-sleeve crossed-collar robe fitted with weathered dark-iron shoulder pauldrons and chest lamellar plates resting naturally on shoulders without floating geometry, bronze-buckled leather waist belt, greaved dark leather boots; long-hilted Chinese heavy broadsword displayed vertically on the far right without occluding body silhouettes; crisp PBR material contrast between matte silk brocade, worn leather, and hammered iron, neutral flat diffused lighting, clean solid light-grey background, no text labels, no watermark, no logo.

### `C7` 重要 NPC 概念三视图 —— 守门长老 / 隐士侠客（对应 `CH3: SK_Char_NPC_Major_LOD0`）

- **中文提示词（2D 文生图参考，不进引擎）**：
  > 写实中国武侠重要 NPC 概念设计三视图（五十五岁左右宗门守门长老/隐士剑客），正/侧/背三视图水平等高并排，标准 A-pose，全身入镜，真实 **7.5 头身成年人类解剖比例**；写实饱经风霜的东亚老年面相：自然抬头纹与眼角鱼尾纹、骨感下颌、自然眼神光与花白修整长须，银灰束发配素木发冠；宋明考据服饰：青灰与茶褐色粗棉交领直裰长袍、外罩暗纹麻布半臂马甲、麻绳铜扣宽腰带配素玉环、深褐软布靴；布料磨损毛边与天然肤质真实可辨，中性均匀平光无强影，干净浅灰背景，无文字水印或标注。

- **English Prompt (2D Concept Turnaround Only, Do Not Export to Engine)**:
  > Realistic Chinese wuxia major NPC turnaround sheet (~55-year-old gatekeeper elder / reclusive swordsman), front/side/back orthographic views aligned horizontally at equal height, standard A-pose, full body in frame, **realistic 7.5-head adult human anatomical proportions**; weathered East Asian elder face with authentic forehead and eye wrinkles, natural skeletal landmarks, corneal eye highlights, trimmed greying beard, silver-grey topknot pinned with a wooden crown; grounded Song/Ming attire: muted cyan-grey and tea-brown coarse cotton crossed-collar zhiduo robe under a plain woven sleeveless vest, wide hemp belt with aged bronze clasp and plain jade ring, dark cloth boots; distinct worn fabric weave and natural skin shading, neutral flat diffused lighting, clean solid light-grey background, no text, no dimension lines, no watermark.

### `C8` 杂兵概念三视图 —— 断魂谷巡卫 / 悍匪（对应 `CH4: SK_Char_Mob_Bandit_LOD0`）

- **中文提示词（2D 文生图参考，不进引擎）**：
  > 写实中国武侠杂兵概念设计三视图（壮年男性巡谷护卫/山寨刀手），正/侧/背三视图水平等高并排，标准 A-pose，全身入镜，真实 **7.3–7.5 头身成年男性解剖比例**；真实东亚壮年男粗犷面孔，清晰五官轮廓与真实皮肤纹理、扎紧短束发加粗布抹额；简洁干练的玄黑、铁灰与暗褐低饱和劲装短打（少多余飘带以适配共用 1K 图集与低面数骨架）：窄袖收口短衫、旧皮革护腕、小腿绑腿布与厚底麻鞋，素铁扣宽腰带；制式朴刀单独陈列于画布最右端不遮挡躯干轮廓；中性均匀平光，干净浅灰背景，无文字水印。

- **English Prompt (2D Concept Turnaround Only, Do Not Export to Engine)**:
  > Realistic Chinese wuxia foot soldier / valley guard turnaround sheet (burly adult male), front/side/back orthographic views aligned horizontally at equal height, standard A-pose, full body in frame, **realistic 7.3–7.5-head adult male anatomical proportions**; rugged East Asian male facial anatomy with natural weathered skin texture and clear eye speculars, tightly tied short hair with coarse cloth headband; practical color-blocked charcoal, iron-grey, and muted dark brown fitted martial tunic (minimal dangling ribbons for shared 1K atlas and 6k–15k tri budget): narrow cuffed sleeves, scuffed leather bracers, cloth leg wraps (puttees) with sturdy martial shoes, plain iron-buckled belt; standard Chinese Dadao saber shown vertically off to the far right without blocking torso views; neutral flat diffused lighting, clean solid light-grey background, no text, no watermark.

### `C3` 主角中式长剑及剑鞘 3D 高模提示词（对应 `SM_Weapon_Jian_Blade_LOD0` / `SM_Weapon_Jian_Scabbard_LOD0`）

- **中文提示词（文生 3D + 下游 Blender 硬表面拆分，`7.0-A`）**：
  > 一柄写实古风中式双刃直身汉剑（**严禁日式弧形武士刀**），全长约 1.0 米，直身八面/四面平直精钢剑刃配中间起脊血槽、做旧暗黄铜云纹宽格挡、棕色缠皮木柄与八棱铜剑首；另配相匹配的深褐色覆皮木质直剑鞘（鞘身带两道古铜挂环箍与铜镖头，鞘口留明显厚度）。材质区分高光精钢、做旧铜件与粗粝皮革纹。单一完整网格；封闭流形、无破面；无悬浮碎块、无断开部件；无文字、无水印、无 logo；输出 PBR 贴图组（Albedo/Normal/Roughness/Metallic/AO）；AI 阶段允许三角面高模，重拓扑并拆分剑体与剑鞘后合计三角面上限 2000；物体原点位于剑柄中心；导出 Y-up、1 单位 = 1 米；风格：写实偏风格化的中国武侠风，风化做旧质感；背景纯净无场景杂物。

- **English Prompt (Text-to-3D High-Poly + Blender Split to Blade/Scabbard, `7.0-A`)**:
  > A realistic ancient Chinese double-edged straight Jian sword (**strictly straight symmetrical blade, never a curved Japanese katana**), ~1.0 m total length, faceted steel blade with central ridge, weathered antique brass cloud-motif crossguard, dark brown leather-wrapped wooden grip and octagonal brass pommel; paired with a matching dark brown leather-covered wooden straight scabbard featuring two antique bronze suspension bands and bronze chape with solid thick mouth rim. Crisp PBR separation across brushed steel, aged brass, and worn leather. Single unified mesh; closed manifold, no open edges; no floating fragments or detached parts; no text, watermark or logo; deliver PBR texture set (Albedo/Normal/Roughness/Metallic/AO); triangle high-poly acceptable at AI stage, combined post-retopo split cap (blade + scabbard) 2000 tris; object origin at hilt grip center; export Y-up, 1 unit = 1 meter; style: stylized-realistic Chinese wuxia, weathered and aged; clean empty background.

---

## 四、后续 Blender 5.3.0 实操验收清单（逐项勾稽）

1. **人体解剖与面相自检**：在 Blender 视口无贴图纯白模（MatCap）下检查五官、颧弓、下颌角、锁骨与指节轮廓清晰，**无白模“外星人/面具感”**。
2. **四材质分区验证**：导出 `.glb` 进 Godot 检查材质数严格为 4 槽（或杂兵 1–2 槽），`M_Char_HeadSkin` UV 面部占比 ≥ 50%，法线图无黄绿碎斑。
3. **眼球高光与皮肤观感验证**：关闭背面冗余 Pass，确认主太阳光+补光角度下双眼存在清晰角膜高光，面部阴影呈自然暖灰而非死灰。
4. **武器与挂点验证**：沈砚替换中式直剑并校准胸背挂点与 `hand.R` 握持矩阵，拔剑出鞘动作剑刃朝向正确且不穿手腕。
5. **双端性能复测**：导出后执行 `AGENTS.md` §二全部 Godot 门禁与 Android Mobile 渲染器 30 fps 真机验证。
