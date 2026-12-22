shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform sampler2D reflection: filter_linear,repeat_disable;
uniform sampler2D depthmap: hint_depth_texture,filter_nearest,repeat_disable;
uniform sampler2D ripple: hint_normal,filter_linear_mipmap,repeat_enable;
varying vec3 pos;
void vertex(){pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;}
void fragment(){
 vec2 flow=vec2(.018,-.08)*TIME;
 vec2 a=texture(ripple,pos.xz*vec2(.20,.29)+flow).xy-.5;
 vec2 b=texture(ripple,pos.zx*vec2(.97,.64)+flow.yx*.47).xy-.5;
 vec2 wind=a*.012+b*.004+vec2(.001,.004)*sin(9.*pos.z+.67*sin(4.*pos.x)+TIME*1.96);
 vec3 rd=normalize(CAMERA_POSITION_WORLD-pos);
 float fresnel=.09+.9*pow(1.-clamp(rd.y+wind.y,0.,1.),3.75);
 float depth=textureLod(depthmap,SCREEN_UV,0.).r;
 #if CURRENT_RENDERER == RENDERER_COMPATIBILITY
 vec3 ndc=vec3(SCREEN_UV,depth)*2.-1.;
 #else
 vec3 ndc=vec3(SCREEN_UV*2.-1.,depth);
 #endif
 vec4 farpoint=INV_PROJECTION_MATRIX*vec4(ndc,1.);
 float distance_m=max(0.,VERTEX.z-farpoint.z/farpoint.w);
 float opacity=1.-exp(-distance_m*.57);
 vec2 uv=vec2(SCREEN_UV.x,1.-SCREEN_UV.y)+wind*vec2(.42,1.)*smoothstep(0.,.24,distance_m);
 vec3 reflected=texture(reflection,clamp(uv,vec2(.001),vec2(.999))).rgb;
 vec3 river=mix(vec3(.073,.245,.202),vec3(.025,.152,.16),opacity);
 ALBEDO=mix(river,reflected,clamp(fresnel+.21,.0,.94));
 ALPHA=clamp(opacity+.53*fresnel,.12,.97)*smoothstep(.0,.074,distance_m);
}
