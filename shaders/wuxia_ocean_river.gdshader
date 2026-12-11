shader_type spatial;
// 东海沧江双端水面着色器：顶点柔波 + 解析双层法线波纹 + 天光菲涅尔反射 + 岸际浪花（Mobile/GLES3 兼容，无 SSR）
render_mode cull_disabled, blend_mix;

uniform vec4 shallow_color : source_color = vec4(0.14, 0.44, 0.48, 0.80);
uniform vec4 deep_color : source_color = vec4(0.05, 0.20, 0.30, 0.93);
uniform vec4 sky_tint : source_color = vec4(0.62, 0.78, 0.88, 1.0);
uniform vec4 foam_color : source_color = vec4(0.90, 0.94, 0.95, 0.88);
uniform float wave_amp : hint_range(0.0, 0.5) = 0.085;
uniform float wave_freq : hint_range(0.05, 2.0) = 0.32;
uniform float flow_speed : hint_range(0.0, 2.0) = 0.65;
uniform float foam_scale : hint_range(0.0, 1.5) = 0.55;

varying vec3 v_world_pos;
varying float v_crest;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * flow_speed;
	float w1 = sin(wp.x * wave_freq + wp.z * wave_freq * 0.72 + t * 1.9);
	float w2 = cos(wp.x * wave_freq * 0.65 - wp.z * wave_freq * 1.15 - t * 1.45);
	float disp = (w1 * 0.60 + w2 * 0.40) * wave_amp;
	VERTEX.y += disp;
	v_crest = clamp(0.5 + 0.5 * (w1 * 0.60 + w2 * 0.40), 0.0, 1.0);
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float t = TIME * flow_speed;
	vec2 p = v_world_pos.xz;

	// 多尺度解析法线微扰：不依赖屏空反射与大法线贴图，Mobile/GLES3 均可保持高清波光
	float r1 = sin(p.x * 0.95 + p.y * 1.35 + t * 2.4);
	float r2 = cos(p.x * 1.65 - p.y * 1.10 - t * 1.95);
	float r3 = sin(p.x * 3.10 + p.y * 2.75 + t * 3.4);
	float nx = cos(p.x * 0.95 + p.y * 1.35 + t * 2.4) * 0.14
	         - sin(p.x * 1.65 - p.y * 1.10 - t * 1.95) * 0.11
	         + cos(p.x * 3.10 + p.y * 2.75 + t * 3.4) * 0.06;
	float nz = cos(p.x * 0.95 + p.y * 1.35 + t * 2.4) * 0.18
	         + sin(p.x * 1.65 - p.y * 1.10 - t * 1.95) * 0.10
	         + cos(p.x * 3.10 + p.y * 2.75 + t * 3.4) * 0.05;
	NORMAL = normalize(NORMAL + TANGENT * nx + BINORMAL * nz);

	float ripple = 0.5 + 0.5 * (r1 * 0.45 + r2 * 0.35 + r3 * 0.20);
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, 3.2);

	vec3 base_col = mix(deep_color.rgb, shallow_color.rgb, clamp(ripple * 0.45 + v_crest * 0.35, 0.0, 1.0));
	vec3 reflected = mix(base_col, sky_tint.rgb, fresnel * 0.62);

	// 浪峰细碎白沫
	float crest_foam = smoothstep(0.76, 0.96, v_crest * 0.68 + ripple * 0.42) * foam_scale;
	ALBEDO = mix(reflected, foam_color.rgb, crest_foam);
	ROUGHNESS = mix(0.08, 0.34, crest_foam);
	SPECULAR = 0.78;
	METALLIC = 0.14;
	ALPHA = clamp(mix(deep_color.a, foam_color.a, fresnel * 0.35 + crest_foam), 0.72, 0.96);
}
