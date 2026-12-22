shader_type spatial;
render_mode depth_draw_opaque, cull_back;

// ============================================================================
// 《山河剑行》3D 国风卡通角色主着色器（方向 3：3D 卡通角色 + HD-2D 场景）
// 渲染器兼容：
// - Forward+：全功能（两段硬阴影 + 高光 + 菲涅耳轮廓光 + 硬件阴影衰减 + 环境光）
// - Mobile：全功能，无 SSAO/体积雾依赖；低端机可将 specular_enabled 设为 false、rim_strength 设为 0.0
// - GL Compatibility：全功能成立（纯前向 light() 标量运算，零 screen/depth/normal_roughness 纹理依赖）
//
// 未处理、需后续补齐项：
// 1. 头发各向异性天使环高光（需切线贴图与 Hair 专用子材质）
// 2. 面部专用阴影贴图（SDF Face Shadow Map，避免俯视角鼻梁产生锯齿自阴影）
// 3. 受击闪白 / 内力外放的实例化 per-instance shader parameter 通道
// 4. 轻纱/丝带半透明双面渲染（当前为纯不透明管线以保持深度写入与投影正常）
// ============================================================================

// 基础反照率染色；与贴图相乘，用于换装/阵营队色快速染色。取值：sRGB 颜色
uniform vec4 albedo_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
// 可选角色手绘/平涂贴图；无贴图时默认纯白由 albedo_color 控制。过滤：linear（角色平滑面）或由材质覆盖
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
// 是否采样 albedo_tex（纯顶点/纯色模块化部件可置 false 省一次纹理采样）
uniform bool use_albedo_tex = false;

// 暗部偏移色：对齐风格锚点 v1 深蓝灰 #3A464A 与墨黑 #2C2D29 冷阴影基调。[PLACEHOLDER · 需真机复核]
uniform vec4 shadow_tint : source_color = vec4(0.227, 0.275, 0.290, 1.0);
// 明暗分界阈值（N·L 空间）：>0 使背光面略扩大，增强低模立体剪影。取值 [-0.5, 0.6] [PLACEHOLDER]
uniform float shadow_threshold : hint_range(-0.5, 0.6, 0.01) = 0.14;
// 明暗交界过渡宽度：保持极窄以获得赛璐璐硬边，同时消除斜角像素锯齿。取值 [0.005, 0.25] [PLACEHOLDER]
uniform float shadow_softness : hint_range(0.005, 0.25, 0.005) = 0.035;
// 暗部基础提亮系数（防止 Compatibility 弱环境光下死黑，同时保留鲜明两段明暗反差）。取值 [0.0, 0.6] [PLACEHOLDER]
uniform float shadow_floor : hint_range(0.0, 0.6, 0.01) = 0.18;

// 风格锚点 v1：布料/皮肤默认全哑光无高光，仅武器与金属饰件允许单一高光档。取值 bool
uniform bool specular_enabled = false;
// 高光颜色（对齐暖沙 #CFBA92）。取值 sRGB 颜色
uniform vec4 specular_color : source_color = vec4(0.812, 0.729, 0.573, 1.0);
// 高光锐度（Blinn-Phong 幂次）：数值越大高光斑越小。取值 [4.0, 128.0] [PLACEHOLDER · 需金属/布料区分调优]
uniform float specular_shininess : hint_range(4.0, 128.0, 1.0) = 28.0;
// 高光硬裁切阈值。取值 [0.1, 0.95] [PLACEHOLDER]
uniform float specular_cutoff : hint_range(0.1, 0.95, 0.01) = 0.65;
// 高光强度（布料 0.08~0.18，金属剑刃 0.45~0.75）。取值 [0.0, 1.5] [PLACEHOLDER]
uniform float specular_strength : hint_range(0.0, 1.5, 0.02) = 0.22;

// 边缘菲涅耳提亮色（帮助 20 人同屏时把角色剪影从深色屋檐/岩石背景抠出）。取值 sRGB 颜色
uniform vec4 rim_color : source_color = vec4(0.95, 0.86, 0.68, 1.0);
// 边缘光强度（低端机降级可置 0.0）。取值 [0.0, 1.0] [PLACEHOLDER · 需团战同屏图验证]
uniform float rim_strength : hint_range(0.0, 1.0, 0.02) = 0.28;
// 边缘光收束指数：越大越贴近剪影边缘。取值 [1.0, 8.0] [PLACEHOLDER]
uniform float rim_power : hint_range(1.0, 8.0, 0.1) = 3.2;

// 阵营/受击自发光叠加（默认 0；交互高亮或必杀蓄力时由代码短时拉高）。取值 sRGB 颜色与 [0.0, 2.0]
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float emission_energy : hint_range(0.0, 2.0, 0.05) = 0.0;

void fragment() {
	vec3 base = albedo_color.rgb;
	if (use_albedo_tex) {
		base *= texture(albedo_tex, UV).rgb;
	}
	ALBEDO = base;
	ROUGHNESS = 0.92;
	METALLIC = 0.0;
	if (emission_energy > 0.001) {
		EMISSION = emission_color.rgb * emission_energy;
	}
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	// 把硬件阴影衰减并入明暗判定：落入建筑阴影时整体转入暗部，而不是灰蒙蒙半明半暗
	float lit_signal = ndl * ATTENUATION;
	float cel_band = smoothstep(
		shadow_threshold - shadow_softness,
		shadow_threshold + shadow_softness,
		lit_signal
	);
	vec3 band_tint = mix(shadow_tint.rgb * (shadow_floor + 0.55), vec3(1.0), cel_band);
	// Godot 在 light() 之后自动将 DIFFUSE_LIGHT 与 ALBEDO 相乘，此处不重复乘 ALBEDO
	DIFFUSE_LIGHT += (LIGHT_COLOR / PI) * band_tint * max(ATTENUATION, shadow_floor);

	if (specular_enabled && specular_strength > 0.001) {
		vec3 half_vec = normalize(LIGHT + VIEW);
		float ndh = max(dot(NORMAL, half_vec), 0.0);
		float spec_raw = pow(ndh, specular_shininess);
		float spec_step = smoothstep(specular_cutoff - 0.04, specular_cutoff + 0.04, spec_raw);
		SPECULAR_LIGHT += (LIGHT_COLOR / PI) * specular_color.rgb * spec_step * specular_strength * cel_band * ATTENUATION;
	}

	if (rim_strength > 0.001) {
		float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
		float rim_mask = smoothstep(0.45, 0.65, fresnel) * smoothstep(-0.2, 0.35, ndl);
		SPECULAR_LIGHT += (LIGHT_COLOR / PI) * rim_color.rgb * rim_mask * rim_strength * max(ATTENUATION, 0.35);
	}
}
