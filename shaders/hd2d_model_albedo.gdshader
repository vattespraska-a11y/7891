shader_type spatial;
render_mode depth_draw_opaque, cull_back;

// ============================================================================
// 《山河剑行》模型自带 albedo 贴图着色器（512 px/m 手绘贴图口径）
// 与 hd2d_world_pixel 共用同一套受光响应，但：
// - 按模型 UV 采样（UV 以米为单位、贴图密度 512 px/m）；
// - filter_linear_mipmap：512px/m 贴图在 42° 俯视中属于高密度，必须靠 mipmap 防闪烁/摩尔纹；
// - 不再走世界空间主轴投影（模型自己有正确 UV 与平铺）。
// 渲染器兼容：Forward+ / Mobile / GL Compatibility。
// ============================================================================

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec2 uv_scale = vec2(1.0, 1.0);

uniform vec4 shadow_tint : source_color = vec4(0.36, 0.45, 0.58, 1.0);
uniform float shade_softness : hint_range(0.02, 0.4, 0.01) = 0.12;
uniform float ambient_floor : hint_range(0.1, 0.7, 0.02) = 0.22;
uniform float slope_darken : hint_range(0.0, 0.5, 0.02) = 0.06;

global uniform float snow_cover;
varying vec3 v_world_normal;

void vertex() {
	v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 texel = texture(albedo_tex, UV * uv_scale).rgb * tint_color.rgb;
	// 轻微按法线竖直分量区分顶面与立面明度，保持低模块面体积感（手绘贴图比点阵材质略轻）
	float vertical_boost = mix(1.0 - slope_darken, 1.0, clamp(abs(v_world_normal.y), 0.0, 1.0));
	float cover = snow_cover * smoothstep(0.36, 0.96, v_world_normal.y);
	ALBEDO = mix(texel * vertical_boost, vec3(0.81,0.89,0.96), cover);
	ROUGHNESS = 0.92;
	METALLIC = 0.0;
}

void light() {
	float ndl = max(dot(NORMAL, LIGHT), 0.0);
	float band = smoothstep(0.06, 0.06 + shade_softness, ndl * ATTENUATION) * 0.72
		+ smoothstep(0.48, 0.48 + shade_softness, ndl * ATTENUATION) * 0.28;
	vec3 col_light = mix(shadow_tint.rgb * (ambient_floor + 0.45), vec3(1.0), band);
	DIFFUSE_LIGHT += (LIGHT_COLOR / PI) * col_light * max(ATTENUATION, ambient_floor);
}
