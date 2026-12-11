shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley;

// 苍梧山植被顶点风摆着色器：兼容 MultiMesh 实例偏移相位与 Mobile / GLES3。

uniform vec3 base_color : source_color = vec3(0.24, 0.38, 0.19);
uniform vec3 tip_color : source_color = vec3(0.45, 0.48, 0.23);
uniform float wind_strength : hint_range(0.0, 0.5) = 0.09;
uniform float wind_speed : hint_range(0.1, 4.0) = 1.45;
uniform float height_scale : hint_range(0.2, 8.0) = 0.8;

varying float v_height_t;

void vertex() {
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_height_t = clamp(VERTEX.y / height_scale, 0.0, 1.0);
	float phase = world_pos.x * 0.37 + world_pos.z * 0.29;
	float gust = sin(TIME * wind_speed + phase) + 0.45 * cos(TIME * wind_speed * 1.73 + phase * 1.4);
	float sway = gust * wind_strength * v_height_t * v_height_t;
	VERTEX.x += sway;
	VERTEX.z += sway * 0.55;
}

void fragment() {
	ALBEDO = mix(base_color, tip_color, v_height_t);
	ROUGHNESS = 0.84;
	SPECULAR = 0.18;
	METALLIC = 0.0;
}
