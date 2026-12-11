shader_type spatial;
// 山涧溪水：真实 PBR 法线波纹反射 + 岸边浅滩泡沫 + 天光镜面折射
render_mode cull_disabled, blend_mix;

uniform vec4 shallow_color : source_color = vec4(0.22, 0.42, 0.46, 0.72);
uniform vec4 deep_color : source_color = vec4(0.10, 0.25, 0.31, 0.86);
uniform vec4 foam_color : source_color = vec4(0.84, 0.90, 0.88, 0.82);
uniform float flow_speed : hint_range(0.0, 2.0) = 0.46;

void fragment() {
	float t = TIME * flow_speed;
	float w1 = sin(UV.x * 28.0 + UV.y * 44.0 - t * 3.6);
	float w2 = cos(UV.x * 21.0 - UV.y * 36.0 + t * 2.7);
	float ripple = 0.5 + 0.5 * (w1 * 0.55 + w2 * 0.45);

	float n_dx = cos(UV.x * 28.0 + UV.y * 44.0 - t * 3.6) * 0.55 - sin(UV.x * 21.0 - UV.y * 36.0 + t * 2.7) * 0.45;
	float n_dy = cos(UV.x * 28.0 + UV.y * 44.0 - t * 3.6) * 0.72 + sin(UV.x * 21.0 - UV.y * 36.0 + t * 2.7) * 0.52;
	NORMAL = normalize(NORMAL + TANGENT * (n_dx * 0.16) + BINORMAL * (n_dy * 0.16));

	float bank_dist = abs(UV.x - 0.5) * 2.0;
	float center_mask = 1.0 - smoothstep(0.0, 0.86, bank_dist);
	vec4 water = mix(shallow_color, deep_color, center_mask * 0.72 + ripple * 0.16);

	float shore_noise = 0.5 + 0.5 * sin(UV.y * 58.0 - t * 4.2 + sin(UV.x * 18.0) * 1.6);
	float edge = smoothstep(0.74, 0.98, bank_dist + (shore_noise - 0.5) * 0.10);

	ALBEDO = mix(water.rgb, foam_color.rgb, edge * 0.58);
	ROUGHNESS = mix(0.09, 0.28, edge);
	SPECULAR = 0.68;
	METALLIC = 0.08;
	ALPHA = clamp(mix(water.a, foam_color.a, edge * 0.52), 0.0, 1.0);
}
