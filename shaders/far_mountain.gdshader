shader_type spatial;
render_mode cull_back;

// 远山写实大气消光着色器：山脚融于 Sky3D 暮霭，山脊柔光过渡
uniform vec3 base_mist_color : source_color = vec3(0.80, 0.76, 0.72);
uniform vec3 ridge_color : source_color = vec3(0.42, 0.48, 0.49);
uniform vec3 peak_color : source_color = vec3(0.30, 0.36, 0.40);
uniform float min_y = -2.0;
uniform float max_y = 20.0;

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float h = clamp((v_world_pos.y - min_y) / max(max_y - min_y, 1.0), 0.0, 1.0);
	vec3 col = mix(base_mist_color, ridge_color, smoothstep(0.05, 0.55, h));
	col = mix(col, peak_color, smoothstep(0.55, 0.96, h));
	ALBEDO = col;
	ROUGHNESS = 0.96;
	SPECULAR = 0.02;
}
