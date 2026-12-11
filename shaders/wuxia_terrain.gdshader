shader_type spatial;
render_mode cull_back;

// 写实 PBR 武侠地形着色器：多层草甸地表肌理 + 车辙夯土碎石路 + 青石板微凹砖缝 + 陡坡岩层法线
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
		p = p * 2.07 + vec2(17.3, 9.2);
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

float terrain_micro_height(vec2 wp, float road_w, float stone_w, float cliff_w) {
	float micro = fbm(wp * 2.4) * 0.45 + noise2d(wp * 7.8) * 0.25;
	float sv;
	float m_groove = flagstone_mortar(wp, sv) * stone_w;
	float pebble = smoothstep(0.70, 0.90, noise2d(wp * 5.2)) * road_w * 0.35;
	float strata = sin(v_world_pos.y * 5.5 + fbm(wp * 1.1) * 3.0) * 0.25 * cliff_w;
	return micro + pebble + strata - m_groove * 0.65;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	float broad = fbm(wp * 0.14);
	float mid = fbm(wp * 0.68);
	float fine = noise2d(wp * 3.4);
	float grain = noise2d(wp * 11.5);

	// 沉稳写实的山地草甸与泥土过渡（基于区块顶点色与细粒度 fbm 混色）
	vec3 grass_base = COLOR.rgb * vec3(0.92, 0.94, 0.90);
	grass_base *= (0.82 + broad * 0.26 + (fine - 0.5) * 0.14 + (grain - 0.5) * 0.08);
	vec3 soil_patch = grass_base * vec3(0.84, 0.78, 0.64);
	vec3 grass_col = mix(soil_patch, grass_base * vec3(1.06, 1.08, 0.94), smoothstep(0.32, 0.72, mid));

	// UV2.x: 乡间夯土路权重; UV2.y: 村口/山门青石板广场权重
	float road_w = clamp(UV2.x, 0.0, 1.0);
	float stone_w = clamp(UV2.y, 0.0, 1.0);

	// 夯土路纹理（碎石子 + 压实泥土）
	vec3 dirt_base = vec3(0.46, 0.39, 0.30) * (0.84 + mid * 0.26 + (fine - 0.5) * 0.16);
	float pebble = smoothstep(0.72, 0.89, noise2d(wp * 5.2));
	dirt_base = mix(dirt_base, vec3(0.42, 0.40, 0.37), pebble * 0.55);

	// 青石板铺装（凿纹石砖 + 浅苔嵌缝）
	float stone_var;
	float mortar = flagstone_mortar(wp, stone_var);
	vec3 flagstone = vec3(0.48, 0.46, 0.43) * (0.84 + stone_var * 0.24 + (grain - 0.5) * 0.10);
	flagstone = mix(flagstone, vec3(0.25, 0.28, 0.22), mortar * 0.82);

	// 陡坡山岩层理
	float slope = 1.0 - clamp(v_world_normal.y, 0.0, 1.0);
	float cliff_w = smoothstep(0.14, 0.36, slope + (broad - 0.5) * 0.12);
	vec3 cliff_col = vec3(0.39, 0.38, 0.36) * (0.78 + mid * 0.36 + (grain - 0.5) * 0.12);

	vec3 col = mix(grass_col, dirt_base, road_w);
	col = mix(col, flagstone, stone_w);
	col = mix(col, cliff_col, cliff_w * 0.88);

	// 解析微表面法线扰动，给石头缝与土路砾石真实光影立体感
	float eps = 0.04;
	float h0 = terrain_micro_height(wp, road_w, stone_w, cliff_w);
	float hx = terrain_micro_height(wp + vec2(eps, 0.0), road_w, stone_w, cliff_w);
	float hz = terrain_micro_height(wp + vec2(0.0, eps), road_w, stone_w, cliff_w);
	float bump_str = mix(0.22, 0.42, clamp(stone_w + cliff_w, 0.0, 1.0));
	vec3 world_n = normalize(v_world_normal + vec3((h0 - hx) / eps * bump_str * 0.08, 0.0, (h0 - hz) / eps * bump_str * 0.08));

	ALBEDO = col;
	NORMAL = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);
	ROUGHNESS = mix(0.95, 0.76, stone_w * (1.0 - mortar));
	SPECULAR = mix(0.16, 0.28, stone_w);
	METALLIC = 0.0;
}
