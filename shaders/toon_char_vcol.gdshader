shader_type spatial;
// Merged single-surface character shader upgraded to full PBR (Burley diffuse + GGX specular + Normal Map + ORM).
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform float has_normal_tex = 0.0;
uniform float normal_scale : hint_range(0.0, 2.0) = 1.0;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic;
uniform float has_orm_tex = 0.0;

uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform float self_light : hint_range(0.0, 1.0) = 0.02;
uniform vec3 fill_color : source_color = vec3(0.86, 0.86, 0.88);
uniform float albedo_gain : hint_range(0.5, 3.0) = 1.0;
uniform float gutter_enabled : hint_range(0.0, 1.0) = 1.0;
uniform float rim_strength : hint_range(0.0, 1.0) = 0.05;
uniform vec3 rim_color : source_color = vec3(0.96, 0.91, 0.84);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec3 flash_color : source_color = vec3(1.0, 0.96, 0.88);
uniform float skin_warmth : hint_range(0.0, 1.0) = 0.35;

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	bool is_flat = COLOR.a < 0.5;
	vec3 c = is_flat ? COLOR.rgb : tex.rgb * albedo_gain;
	float alpha = is_flat ? 1.0 : tex.a;
	if (alpha < 0.5) {
		discard;
	}
	c *= albedo_tint.rgb;
	float light = self_light;
	if (!is_flat && gutter_enabled > 0.5) {
		float lum = dot(c, vec3(0.299, 0.587, 0.114));
		float chroma = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
		bool uv_edge = UV.x < 0.012 || UV.x > 0.988 || UV.y < 0.012 || UV.y > 0.988;
		bool skin = lum > 0.28 && c.r >= c.g - 0.03 && c.r > c.b
			&& (c.r > c.b + 0.018 || (lum > 0.48 && c.r > c.b + 0.006));
		bool trim = c.b > c.r + 0.07 && c.b > c.g + 0.04 && chroma > 0.10;
		bool gutter = !skin && !trim && lum >= 0.18 && lum < 0.62 && chroma < 0.14 && (uv_edge || lum < 0.56);
		if (gutter) {
			c = fill_color;
			light = 0.35;
		}
	}

	float metal_val = 0.0;
	if (!is_flat && has_orm_tex > 0.5) {
		vec3 orm = texture(orm_tex, UV).rgb;
		AO = mix(1.0, orm.r, 0.78);
		ROUGHNESS = clamp(orm.g, 0.14, 0.96);
		metal_val = orm.b;
		METALLIC = metal_val;
		SPECULAR = 0.50;
	} else {
		AO = 1.0;
		ROUGHNESS = 0.68;
		METALLIC = 0.0;
		SPECULAR = 0.40;
	}

	// 识别自然暖肤色并排除金属件：适度压低烘焙法线噪斑，微提次表面暖感与柔和皮肤高光。
	bool is_skin = (!is_flat && c.r > 0.20 && c.r > c.g * 1.04 && c.g > c.b * 1.04 && (c.r - c.b) < 0.45 && metal_val < 0.15);
	if (!is_flat && has_normal_tex > 0.5) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale * (is_skin ? mix(1.0, 0.35, skin_warmth) : 1.0);
	}
	if (is_skin) {
		ROUGHNESS = mix(ROUGHNESS, clamp(ROUGHNESS, 0.42, 0.62), skin_warmth * 0.6);
	}

	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float rim = pow(1.0 - ndv, 3.6) * rim_strength;
	vec3 sss_lift = is_skin ? (vec3(0.11, 0.055, 0.035) * skin_warmth * c) : vec3(0.0);
	ALBEDO = mix(c, flash_color, flash_amount);
	EMISSION = c * light + sss_lift + rim_color * rim + flash_color * flash_amount * 1.4;
}
