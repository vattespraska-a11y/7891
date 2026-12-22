shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform sampler2D leaf : source_color,filter_linear_mipmap,repeat_enable;
uniform sampler2D coverage : filter_linear_mipmap,repeat_enable;
uniform float breeze;
uniform float cutoff;
uniform vec3 hue=vec3(1.);
varying float light;
varying vec3 normal_ws;
void vertex(){
 vec3 base=MODEL_MATRIX[3].xyz;
 vec3 q=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
 float phase=TIME*1.8+dot(q.xz,vec2(.46,.37));
 VERTEX.x+=breeze*max(0.,VERTEX.y)*(sin(phase)+.45*sin(phase*2.8+base.z));
 light=.88+.19*sin(base.x*7.95+base.z*5.17);
 normal_ws=normalize(MODEL_NORMAL_MATRIX*NORMAL);
}
void fragment(){
 float mask=texture(coverage,UV).r;
 if(mask<cutoff){discard;}
 vec3 color=texture(leaf,UV).rgb*hue*light;
 ALBEDO=color*vec3(.76,.81,.79);
 ROUGHNESS=.91;
 SPECULAR=.06;
 vec3 n=normalize(normal_ws);
 n.y=abs(n.y)+.43;
 NORMAL=normalize((VIEW_MATRIX*vec4(normalize(n),0.)).xyz);
 BACKLIGHT=color*.04;
}
