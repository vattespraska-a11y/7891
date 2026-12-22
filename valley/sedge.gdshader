shader_type spatial;
render_mode cull_disabled;
uniform float wind_strength : hint_range(0.0, 0.3) = 0.077;
varying float tint;
varying vec3 foliage_normal;
void vertex(){
 vec3 q=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
 float wave=sin(TIME*2.8+q.x*1.12+q.z*1.76)+.48*sin(TIME*3.3+q.z*3.5);
 VERTEX.x+=UV.y*UV.y*wind_strength*wave;
 tint=sin(MODEL_MATRIX[3].x*2.6+MODEL_MATRIX[3].z*.93)*.5+.5;
 foliage_normal=normalize(MODEL_NORMAL_MATRIX*NORMAL);
}
void fragment(){
 vec3 col=mix(vec3(.033,.081,.018),vec3(.36,.47,.13),pow(UV.y,.75));
 ALBEDO=col*mix(vec3(.63,.79,.74),vec3(1.22,1.02,.71),tint);
 ROUGHNESS=.86;
 NORMAL=normalize((VIEW_MATRIX*vec4(foliage_normal*.46+vec3(0,1,0),0.)).xyz);
 BACKLIGHT=col*.18;
}
