shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 苍梧山·断魂谷地形着色器：顶点色 RGBA Splatmap（R草 G岩 B泥 A青石）
// + 陡坡 world-space triplanar 岩层 + 青石板砖缝 + 微表面法线扰动。
// 兼容 Mobile (Vulkan) 与 Compatibility (GLES3 / opengl3)，无桌面专属 SSR/SDFGI 依赖。

uniform vec3 grass_a : source_color = vec3(0.24, 0.36, 0.19);
uniform vec3 grass_b : source_color = vec3(0.36, 0.43, 0.22);
uniform vec3 rock_a : source_color = vec3(0.26, 0.29, 0.31);
uniform vec3 rock_b : source_color = vec3(0.39, 0.42, 0.43);
uniform vec3 dirt_a : source_color = vec3(0.46, 0.38, 0.27);
uniform vec3 dirt_b : source_color = vec3(0.56, 0.47, 0.34);
uniform vec3 stone_a : source_color = vec3(0.36, 0.38, 0.39);
uniform vec3 stone_b : source_color = vec3(0.47, 0.49, 0.48);
uniform float triplanar_scale : hint_range(0.05, 1.0) = 0.22;
uniform float steep_threshold : hint_range(0.1, 0.95) = 0.68;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 3; i++) {
		v += amp * noise2d(p);
		p = p * 2.07 + vec2(13.1, 7.7);
		amp *= 0.5;
	}
	return v;
}

float flagstone_mortar(vec2 wp, out float stone_var) {
	vec2 tile_uv = wp * 0.72;
	float row_id = floor(tile_uv.y);
	tile_uv.x += mod(row_id, 2.0) * 0.5;
	vec2 f_uv = fract(tile_uv);
	float mx = smoothstep(0.06, 0.015, f_uv.x) + smoothstep(0.94, 0.985, f_uv.x);
	float my = smoothstep(0.06, 0.015, f_uv.y) + smoothstep(0.94, 0.985, f_uv.y);
	stone_var = hash21(floor(tile_uv));
	return clamp(mx + my, 0.0, 1.0);
}

float triplanar_rock(vec3 wp, vec3 wn) {
	vec3 bw = abs(wn);
	bw = pow(bw, vec3(3.0));
	bw /= max(bw.x + bw.y + bw.z, 0.0001);
	float nx = noise2d(wp.zy * triplanar_scale * 2.1 + vec2(0.0, wp.y * 0.45));
	float ny = noise2d(wp.xz * triplanar_scale * 1.6);
	float nz = noise2d(wp.xy * triplanar_scale * 2.1 + vec2(0.0, wp.y * 0.45));
	float strata = 0.5 + 0.5 * sin(wp.y * 1.4 + nx * 2.5 + nz * 2.5);
	return clamp((nx * bw.x + ny * bw.y + nz * bw.z) * 0.65 + strata * 0.35, 0.0, 1.0);
}

float micro_height(vec2 wp, float dirt_w, float stone_w, float steep_w) {
	float base_n = fbm(wp * 2.4) * 0.45 + noise2d(wp * 7.8) * 0.25;
	float sv;
	float mortar = flagstone_mortar(wp, sv) * stone_w;
	float pebble = smoothstep(0.70, 0.90, noise2d(wp * 5.2)) * dirt_w * 0.35;
	float strata = sin(v_world_pos.y * 5.2 + fbm(wp * 1.1) * 3.0) * 0.25 * steep_w;
	return base_n + pebble + strata - mortar * 0.65;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec4 splat = COLOR;
	float sum_w = max(splat.r + splat.g + splat.b + splat.a, 0.0001);
	splat /= sum_w;

	float up_dot = clamp(v_world_normal.y, 0.0, 1.0);
	float steep_w = 1.0 - smoothstep(steep_threshold - 0.14, steep_threshold + 0.08, up_dot);
	float tri = triplanar_rock(v_world_pos, v_world_normal);

	vec2 wp = v_world_pos.xz;
	float macro_n = fbm(wp * 0.12);
	float micro_n = noise2d(wp * 1.65);
	float grain_n = noise2d(wp * 9.5);

	vec3 c_grass = mix(grass_a, grass_b, macro_n * 0.62 + micro_n * 0.38) * (0.90 + (grain_n - 0.5) * 0.14);
	vec3 c_rock = mix(rock_a, rock_b, tri) * (0.88 + (grain_n - 0.5) * 0.16);
	vec3 c_dirt = mix(dirt_a, dirt_b, micro_n * 0.58 + macro_n * 0.42);
	float pebble = smoothstep(0.72, 0.89, noise2d(wp * 5.2));
	c_dirt = mix(c_dirt, vec3(0.41, 0.39, 0.36), pebble * 0.52);

	float stone_var;
	float mortar = flagstone_mortar(wp, stone_var);
	vec3 c_stone = mix(stone_a, stone_b, stone_var * 0.65 + grain_n * 0.35);
	c_stone = mix(c_stone, vec3(0.22, 0.26, 0.21), mortar * 0.78);

	vec3 base_col = c_grass * splat.r + c_rock * splat.g + c_dirt * splat.b + c_stone * splat.a;
	vec3 final_col = mix(base_col, c_rock, steep_w * 0.85);

	// 解析微表面法线扰动（兼容 Mobile / GLES3）
	float eps = 0.04;
	float h0 = micro_height(wp, splat.b, splat.a, steep_w);
	float hx = micro_height(wp + vec2(eps, 0.0), splat.b, splat.a, steep_w);
	float hz = micro_height(wp + vec2(0.0, eps), splat.b, splat.a, steep_w);
	float bump_str = mix(0.20, 0.42, clamp(splat.a + steep_w, 0.0, 1.0));
	vec3 world_n = normalize(v_world_normal + vec3((h0 - hx) / eps * bump_str * 0.08, 0.0, (h0 - hz) / eps * bump_str * 0.08));

	ALBEDO = final_col;
	NORMAL = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);
	ROUGHNESS = mix(0.94, 0.78, splat.a * (1.0 - mortar) + steep_w * 0.22);
	SPECULAR = mix(0.18, 0.30, splat.a);
	METALLIC = 0.0;
}
