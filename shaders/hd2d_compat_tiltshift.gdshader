shader_type canvas_item;

// ============================================================================
// 《山河剑行》GL Compatibility 移轴景深替代后处理（CanvasItem 屏幕层）
// 适用范围：仅在 Compatibility 渲染器（不支持 CameraAttributesPractical 硬件景深）时启用；
// Forward+ / Mobile 启用原生硬件景深时由 Hd2dCameraRig 自动隐藏本层，防止双重模糊。
// 性能：5-tap 轻量采样 + 焦带内 0 模糊分支，中低端手机/Web 均可稳帧。
// ============================================================================

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
// 清晰焦带中心屏幕纵向位置（0=顶，1=底；主角偏屏幕中下取 0.54）。取值 [0.2, 0.8] [PLACEHOLDER]
uniform float focus_y : hint_range(0.2, 0.8, 0.01) = 0.54;
// 清晰焦带半宽（此范围内 100% 锐利，绝不糊主角与 UI 下层主体）。取值 [0.05, 0.45] [PLACEHOLDER]
uniform float focus_band : hint_range(0.05, 0.45, 0.01) = 0.22;
// 远景（屏幕上缘）与近景（屏幕下缘）柔化过渡宽度。取值 [0.05, 0.45] [PLACEHOLDER]
uniform float blur_feather : hint_range(0.05, 0.45, 0.01) = 0.20;
// 最大模糊像素半径（5-tap 偏移量）。取值 [0.0, 5.0] [PLACEHOLDER · 需真机检查边缘重影]
uniform float max_blur_px : hint_range(0.0, 5.0, 0.1) = 2.2;
// 风格锚点 v1 硬约束：画面四边与中心一样亮，不做镜头暗角（默认 0.0，仅保留上下边缘轻微移轴模糊）
uniform float vignette_strength : hint_range(0.0, 0.5, 0.02) = 0.0;
// 暗角主色调（仅当外部显式开启暗角时生效，对齐深蓝灰 #3A464A）。取值 sRGB 颜色
uniform vec4 vignette_color : source_color = vec4(0.227, 0.275, 0.290, 1.0);

void fragment() {
	vec2 uv = SCREEN_UV;
	float dist_y = abs(uv.y - focus_y);
	float blur_amt = smoothstep(focus_band, focus_band + blur_feather, dist_y);

	vec4 col = texture(screen_tex, uv);
	if (blur_amt > 0.01 && max_blur_px > 0.01) {
		vec2 px = SCREEN_PIXEL_SIZE * max_blur_px * blur_amt;
		vec4 acc = col * 0.36;
		acc += texture(screen_tex, uv + vec2(px.x, px.y)) * 0.16;
		acc += texture(screen_tex, uv + vec2(-px.x, px.y)) * 0.16;
		acc += texture(screen_tex, uv + vec2(px.x, -px.y)) * 0.16;
		acc += texture(screen_tex, uv + vec2(-px.x, -px.y)) * 0.16;
		col = acc;
	}

	vec2 centered = (uv - vec2(0.5)) * vec2(1.0, 1.15);
	float vig = smoothstep(0.45, 0.92, length(centered)) * vignette_strength;
	col.rgb = mix(col.rgb, vignette_color.rgb, vig);
	COLOR = col;
}
