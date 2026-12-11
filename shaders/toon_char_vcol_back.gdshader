shader_type spatial;
// 合并 surface 的第二遍（cull front，无光照）：盖住 TripoSR 扫描网格的洞，
// 避免洞后露出灰色背面。纯色顶点直接输出顶点色。
render_mode cull_front, unshaded, shadows_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform vec4 albedo_tint : source_color = vec4(1.0);
uniform vec3 fill_color : source_color = vec3(0.86, 0.86, 0.88);
uniform float albedo_gain : hint_range(0.5, 3.0) = 1.0;
uniform float hole_grow : hint_range(0.0, 0.03) = 0.006;
uniform float gutter_enabled : hint_range(0.0, 1.0) = 1.0;

void vertex() {
	VERTEX += NORMAL * hole_grow;
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	bool is_flat = COLOR.a < 0.5;
	vec3 c = is_flat ? COLOR.rgb : tex.rgb * albedo_gain;
	float alpha = is_flat ? 1.0 : tex.a;
	if (alpha < 0.5) {
		discard;
	}
	c *= albedo_tint.rgb;
	if (!is_flat && gutter_enabled > 0.5) {
		float lum = dot(c, vec3(0.299, 0.587, 0.114));
		float chroma = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
		bool skin = lum > 0.28 && c.r >= c.g - 0.03 && c.r > c.b
			&& (c.r > c.b + 0.018 || (lum > 0.48 && c.r > c.b + 0.006));
		bool trim = c.b > c.r + 0.07 && c.b > c.g + 0.04 && chroma > 0.10;
		if (!skin && !trim && lum >= 0.16 && lum < 0.78 && chroma < 0.22) {
			c = fill_color;
		}
	}
	ALBEDO = c;
}
