shader_type spatial;
// 山涧飞瀑着色器：竖向双层流速纹理 + 撞石白沫飞溅（Mobile/GLES3 兼容）
render_mode cull_disabled, blend_mix;

uniform vec4 water_tint : source_color = vec4(0.62, 0.80, 0.84, 0.78);
uniform vec4 foam_tint : source_color = vec4(0.95, 0.97, 0.98, 0.95);
uniform float fall_speed : hint_range(0.5, 4.0) = 2.1;

void fragment() {
	float t = TIME * fall_speed;
	float s1 = 0.5 + 0.5 * sin(UV.x * 26.0 + sin(UV.y * 8.0 - t * 2.2) * 1.4);
	float s2 = 0.5 + 0.5 * cos(UV.x * 42.0 - UV.y * 14.0 + t * 5.8);
	float streak = smoothstep(0.32, 0.88, s1 * 0.55 + s2 * 0.45);

	// 顶口入水处与底潭飞溅区加浓白沫
	float crest_splash = 1.0 - smoothstep(0.0, 0.16, UV.y);
	float pool_splash = smoothstep(0.78, 1.0, UV.y);
	float side_fade = smoothstep(0.0, 0.16, UV.x) * (1.0 - smoothstep(0.84, 1.0, UV.x));

	float foam = clamp(streak * 0.62 + crest_splash * 0.55 + pool_splash * 0.75, 0.0, 1.0);
	ALBEDO = mix(water_tint.rgb, foam_tint.rgb, foam);
	EMISSION = foam_tint.rgb * foam * 0.22;
	ROUGHNESS = 0.24;
	SPECULAR = 0.55;
	ALPHA = clamp(mix(water_tint.a, foam_tint.a, foam) * side_fade, 0.0, 0.95);
}
