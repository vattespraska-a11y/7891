shader_type spatial;
render_mode cull_front, unshaded, depth_draw_opaque, shadows_disabled;

// ============================================================================
// 《山河剑行》3D 卡通角色墨线描边着色器（作为主材质的 next_pass 使用）
// 原理：背面剔除改为剔除正面（cull_front），顶点沿法线外扩形成稳定轮廓墨线。
// 距离衰减：近距特写收窄防止粗笨，中远距按世界宽度温和补偿以防断线，超远距封顶防糊成黑块。
// 渲染器兼容：Forward+ / Mobile / GL Compatibility 100% 行为一致（零贴图、纯 unshaded）。
// Mobile/低端机降级：可将 outline_scale 调为 0.75 或在远距 LOD (>35m) 清空 next_pass 省一遍几何 DrawCall。
//
// 未处理、需后续补齐项：
// 1. 极薄单面布片（如发带/披风）需改用双面壳体或停用此 next_pass，否则背面外扩会穿帮
// 2. 硬边模型（如剑柄棱角）需美术在 Blender 把平滑法线烘焙到顶点色并打开 use_vertex_color_normals
// ============================================================================

// 墨线颜色：严格对齐风格锚点 v1 阴影色墨黑 #2C2D29（L*18.2，禁止纯黑 #000000）。取值 sRGB 颜色
uniform vec4 outline_color : source_color = vec4(0.173, 0.176, 0.161, 1.0);
// 近距（特写镜头）描边世界宽度（米）。取值 [0.002, 0.05] [PLACEHOLDER · 需 1080p 与手机小屏实测]
uniform float near_width : hint_range(0.002, 0.05, 0.001) = 0.014;
// 远距（常规 42° 俯视及拉远镜头）描边世界宽度（米）。取值 [0.005, 0.12] [PLACEHOLDER · 需 20 人同屏图验证]
uniform float far_width : hint_range(0.005, 0.12, 0.001) = 0.036;
// 开始按距离放宽描边的起始相机距离（米）。取值 [1.0, 20.0] [PLACEHOLDER]
uniform float near_distance : hint_range(1.0, 20.0, 0.5) = 6.0;
// 达到最大描边宽度的相机距离（米）；超出后钳制为 far_width 防止糊成黑团。取值 [10.0, 80.0] [PLACEHOLDER]
uniform float far_distance : hint_range(10.0, 80.0, 1.0) = 28.0;
// 衰减曲线幂次：<1 偏早加粗，>1 偏远才加粗，1.0 线性。取值 [0.3, 3.0] [PLACEHOLDER]
uniform float distance_curve : hint_range(0.3, 3.0, 0.05) = 0.85;
// 全局倍率（可用于低端机缩放或剧情聚焦局部加粗）。取值 [0.0, 2.5]
uniform float outline_scale : hint_range(0.0, 2.5, 0.05) = 1.0;
// 远距完全淡出裁切阈值（超过此距离宽度归 0，避免极远背景小人变成黑点）。取值 [20.0, 120.0] [PLACEHOLDER]
uniform float max_visible_distance : hint_range(20.0, 120.0, 1.0) = 55.0;
// 若美术已将平滑法线烘焙到顶点色 RGB（0..1 -> -1..1），开启可消除硬边裂口
uniform bool use_vertex_color_normals = false;

void vertex() {
	vec3 view_pos = (VIEW_MATRIX * MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float dist = length(view_pos);
	float t = clamp((dist - near_distance) / max(0.001, far_distance - near_distance), 0.0, 1.0);
	float fade = 1.0 - smoothstep(max_visible_distance * 0.85, max_visible_distance, dist);
	float width = mix(near_width, far_width, pow(t, distance_curve)) * outline_scale * fade;
	vec3 dir = use_vertex_color_normals ? normalize(COLOR.rgb * 2.0 - vec3(1.0)) : normalize(NORMAL);
	VERTEX += dir * width;
}

void fragment() {
	ALBEDO = outline_color.rgb;
}
