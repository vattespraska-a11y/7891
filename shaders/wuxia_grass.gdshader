shader_type spatial;
render_mode skip_vertex_transform, cull_disabled, blend_mix, diffuse_burley, specular_schlick_ggx;

// 写实《燕云十六声》风吹野草 GPU 粒子着色器：细长微垂草叶、根部遮蔽、日照次表面透光、平滑风浪。
uniform vec2 wind_direction = vec2(0.85, 0.52);
uniform vec3 root_color : source_color = vec3(0.14, 0.19, 0.08);
uniform vec3 mid_color : source_color = vec3(0.28, 0.36, 0.16);
uniform vec3 tip_color : source_color = vec3(0.46, 0.44, 0.22);

varying vec4 data;

void vertex() {
	float tip = clamp(VERTEX.y + 0.50, 0.0, 1.0);
	float tip2 = tip * tip;
	data[2] = tip;

	// Taper ribbon width smoothly into a fine natural grass tip
	VERTEX.xz *= (1.12 - tip * 0.96);

	// Preserve terrain colormap & shade base slightly darker for ambient grounding
	COLOR *= (INSTANCE_CUSTOM[3] < 0.30) ? 1.0 : mix(0.68, 1.08, smoothstep(0.0, 0.85, tip));
	data.rg = INSTANCE_CUSTOM.rg;

	// Natural gentle arch droop (non-cone silhouette)
	vec3 w_vertex = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float scale = pow(max(INSTANCE_CUSTOM[3] * INSTANCE_CUSTOM[3], 0.001), 0.707);
	float force = INSTANCE_CUSTOM[2] * tip2 * scale;
	force -= fract(force * 256.0) * force * 0.04;
	force = pow(max(force, 0.0), 0.72);

	float lateral_wobble = sin(TIME * 2.1 * (1.0 + data.r + data.g) + w_vertex.x * 0.5) * 0.24 * (1.0 - INSTANCE_CUSTOM[2]);
	vec2 dir = normalize(wind_direction);
	vec2 perp = vec2(-dir.y, dir.x);
	float droop = tip2 * 0.28 * scale;
	w_vertex.xz -= (perp * lateral_wobble + dir) * force - vec2(sin(data.r * 6.283), cos(data.g * 6.283)) * droop;
	w_vertex.y -= INSTANCE_CUSTOM[2] * force * tip2 * 0.85;

	data[3] = force;
	VERTEX = (VIEW_MATRIX * vec4(w_vertex, 1.0)).xyz;
	NORMAL = normalize(mix(MODELVIEW_NORMAL_MATRIX * NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, 0.45));
	BINORMAL = MODELVIEW_NORMAL_MATRIX * BINORMAL;
	TANGENT = MODELVIEW_NORMAL_MATRIX * TANGENT;
}

void fragment() {
	float t = data[2];
	vec3 grad = mix(root_color, mid_color, smoothstep(0.05, 0.55, t));
	grad = mix(grad, tip_color, smoothstep(0.55, 0.96, t));
	// Warm/cool dry-straw & moss variation per blade
	grad.r *= mix(0.88, 1.16, data.r);
	grad.g *= mix(0.90, 1.08, data.g);
	ALBEDO = clamp(grad * pow(COLOR.rgb, vec3(2.2)) * 1.15, vec3(0.0), vec3(1.0));
	ROUGHNESS = mix(0.88, 0.62, max(t * 0.75, data[3] * 0.5));
	SPECULAR = 0.16;
	METALLIC = 0.0;
	BACKLIGHT = vec3(0.24, 0.27, 0.13) * smoothstep(0.2, 0.9, t);
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	ALBEDO = pow(ALBEDO, vec3(0.45));
	#endif
}
