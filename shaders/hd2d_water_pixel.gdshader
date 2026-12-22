shader_type spatial;
render_mode depth_draw_opaque, cull_back;
// 青溪河渠。叠加三组非平行波，用解析法线产生连续的天光反射。
uniform float flow_speed : hint_range(0.1, 2.0) = 1.0;
varying vec3 point;
void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
}

void fragment() {
	vec2 p = point.xz;
	float time_of_flow = TIME * flow_speed;
	float a = p.y * 13.1 + p.x * 2.27 + time_of_flow * 1.8 + sin(p.x * 3.4 + time_of_flow);
	float b = p.x * 6.43 - p.y * 18.77 + time_of_flow * 1.39;
	float c = p.y * 3.29 + sin(p.x * 1.93) + time_of_flow * 0.54;
	vec3 slope = normalize(vec3(0.036*cos(b)+0.015*sin(a),1.0,0.036*sin(a)+0.029*sin(b)+0.034*sin(c)));
	NORMAL = normalize(mat3(VIEW_MATRIX)*slope);
	float fresnel = pow(1.0-clamp(dot(VIEW,NORMAL),0.,1.),4.);
	vec3 water = mix(vec3(.016,.075,.072),vec3(.047,.163,.142),.5+.21*cos(c)+.14*sin(a)+.15*sin(b));
	ALBEDO = mix(water,vec3(.24,.36,.415),fresnel);
	ROUGHNESS = .22;
	METALLIC = .16;
}
