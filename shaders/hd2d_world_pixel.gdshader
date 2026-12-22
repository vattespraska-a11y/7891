shader_type spatial;
render_mode depth_draw_opaque, cull_back;

// ============================================================================
// 《山河剑行》HD-2D 场景建筑/地面/山石点阵贴图着色器
// 核心目标：
// 1. 强制 filter_nearest（无线性滤波、无 mipmap 模糊），保住点阵颗粒锐度；
// 2. 世界空间主轴投影（Hard Axis Triplanar）按统一 texels_per_meter=32 映射 UV，
//    从根源消除不同缩放的岩石/墙面/地面像素块大小不一的 mixels 穿帮；
// 3. 受光响应与角色 toon_character 保持同色温（暖主光 + 冷阴影色移），消除场景/角色割裂。
// 渲染器兼容：Forward+ / Mobile / GL Compatibility 全部原样成立。
// ============================================================================

// 点阵贴图（必须为 4 的倍数尺寸，推荐 64x64 对应 2m x 2m 模块，即 32 px/m）。强制最近邻无 mipmap
uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_enable;
// 材质色相微调（可用于不同区域微调青石/草坡冷暖而不增加新贴图）。取值 sRGB 颜色
uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
// true：按世界空间统一像素密度投影（消除不同尺寸 Box/山石/墙面的 mixels）；false：用模型自有 UV
uniform bool use_world_texel_density = true;
// 世界空间统一像素密度（像素/米）。64px 贴图配 32 px/m => 每 2 米平铺 1 次。[PLACEHOLDER · 需 1080p 与手机实机验证]
uniform float texels_per_meter : hint_range(8.0, 64.0, 1.0) = 32.0;
// 贴图单边像素尺寸（用于由 texels_per_meter 推算平铺周期）。取值 [16.0, 512.0]
uniform float texture_size_px : hint_range(16.0, 512.0, 16.0) = 64.0;
// 模型 UV 模式下的平铺倍率（仅 use_world_texel_density=false 时生效）。取值 [0.25, 16.0]
uniform vec2 uv_scale = vec2(1.0, 1.0);

// 暗部冷色偏移（呼应“暖夕照 + 冷环境光”基调）。取值 sRGB 颜色 [PLACEHOLDER]
uniform vec4 shadow_tint : source_color = vec4(0.36, 0.45, 0.58, 1.0);
// 场景光照步进软度（略比角色柔和，避免大面积地形阶梯生硬）。取值 [0.02, 0.4] [PLACEHOLDER]
uniform float shade_softness : hint_range(0.02, 0.4, 0.01) = 0.12;
// 暗部下限提亮（兼顾 Compatibility 暗部层次与夕照投影反差）。取值 [0.1, 0.7] [PLACEHOLDER]
uniform float ambient_floor : hint_range(0.1, 0.7, 0.02) = 0.22;
// 微弱像素化边缘压暗（增强 3D 低模转角体积感，解决武当/演武场评审中的体积/质感统一问题）。取值 [0.0, 0.5]
uniform float slope_darken : hint_range(0.0, 0.5, 0.02) = 0.12;

varying vec3 v_world_pos;
global uniform float snow_cover;
varying vec3 v_world_normal;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec2 sample_uv = UV * uv_scale;
	if (use_world_texel_density) {
		float meters_per_tile = max(0.25, texture_size_px / max(1.0, texels_per_meter));
		vec3 an = abs(v_world_normal);
		// 硬选主轴而非混合三平面，避免斜角处像素重影模糊
		if (an.y >= an.x && an.y >= an.z) {
			sample_uv = v_world_pos.xz / meters_per_tile;
		} else if (an.x >= an.z) {
			sample_uv = vec2(v_world_pos.z, -v_world_pos.y) / meters_per_tile;
		} else {
			sample_uv = vec2(v_world_pos.x, -v_world_pos.y) / meters_per_tile;
		}
	}
	vec3 texel = texture(albedo_tex, sample_uv).rgb * tint_color.rgb;
	// 轻微按法线竖直分量区分顶面与立面明度，强化低模块面立体感
	float vertical_boost = mix(1.0 - slope_darken, 1.0, clamp(abs(v_world_normal.y), 0.0, 1.0));
	float cover = snow_cover * smoothstep(0.36, 0.96, v_world_normal.y);
	ALBEDO = mix(texel * vertical_boost, vec3(0.81,0.89,0.96), cover);
	ROUGHNESS = 0.92;
	METALLIC = 0.0;
}

void light() {
	float ndl = max(dot(NORMAL, LIGHT), 0.0);
	// 三阶柔化 HD-2D 光阶：既呼应角色两段卡通，又保留建筑屋脊与石桥的层次过渡
	float band = smoothstep(0.06, 0.06 + shade_softness, ndl * ATTENUATION) * 0.72
		+ smoothstep(0.48, 0.48 + shade_softness, ndl * ATTENUATION) * 0.28;
	vec3 col_light = mix(shadow_tint.rgb * (ambient_floor + 0.45), vec3(1.0), band);
	DIFFUSE_LIGHT += (LIGHT_COLOR / PI) * col_light * max(ATTENUATION, ambient_floor);
}
