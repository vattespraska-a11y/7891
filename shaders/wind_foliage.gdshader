shader_type spatial;
render_mode cull_disabled;

// 随风摇曳的 3D 植被着色器（草叶、竹叶、松针冠、野花）
uniform vec4 base_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float wind_strength : hint_range(0.0, 0.4) = 0.08;
uniform float wind_speed : hint_range(0.2, 4.0) = 1.65;
uniform float height_scale : hint_range(0.2, 4.0) = 1.0;

varying float v_tip;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_tip = clamp(VERTEX.y / max(height_scale, 0.1), 0.0, 1.0);
	float gust = sin(TIME * wind_speed + wp.x * 0.45 + wp.z * 0.38)
		+ 0.45 * cos(TIME * wind_speed * 1.7 + wp.z * 0.72);
	float sway = gust * wind_strength * v_tip * v_tip;
	VERTEX.x += sway;
	VERTEX.z += sway * 0.6;
}

void fragment() {
	vec3 col = COLOR.rgb * base_tint.rgb;
	// 根部略暗环境遮蔽，叶梢受天光略亮，增加立体层次
	float ao = mix(0.68, 1.14, smoothstep(0.0, 0.85, v_tip));
	ALBEDO = col * ao;
	ROUGHNESS = 0.88;
	SPECULAR = 0.04;
	METALLIC = 0.0;
}

void light() {
	float ndl = abs(dot(NORMAL, LIGHT));
	float band = smoothstep(0.05, 0.55, ndl);
	vec3 shadow_col = vec3(0.56, 0.62, 0.64);
	vec3 lit_col = vec3(1.08, 1.04, 0.92);
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * ATTENUATION * mix(shadow_col, lit_col, band) * 0.86;
}
