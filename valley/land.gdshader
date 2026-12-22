shader_type spatial;
render_mode cull_back;
uniform sampler2D meadow : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bank : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cliff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D highland : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D meadow_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D bank_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D cliff_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D meadow_arm : filter_linear_mipmap, repeat_enable;
uniform sampler2D bank_arm : filter_linear_mipmap, repeat_enable;
varying vec3 pos;
varying vec3 wn;
void vertex(){
 pos=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
 wn=(MODEL_NORMAL_MATRIX*NORMAL);
}
void fragment(){
 if(CAMERA_POSITION_WORLD.y<0. && pos.y<.02){discard;}
 vec3 n=normalize(wn);
 float slope=1.0-abs(n.y);
 vec2 uv=pos.xz;
 float distance_m=length(pos-CAMERA_POSITION_WORLD);
 vec3 aerial=texture(highland,uv*.027).rgb;
 float dry=smoothstep(.24,1.08,pos.y+aerial.r*.95+.12*sin(uv.x*.77+uv.y*.35));
 float wall=smoothstep(.10,.36,slope+.11*aerial.r);
 float peaks=smoothstep(43.,96.,pos.y+15.*aerial.r);
 float rock=max(wall,peaks*.85);
 vec3 w=pow(abs(n),vec3(4.));
 w/=dot(w,vec3(1.0));
 vec3 p=pos*.175;
 vec3 stone=w.x*texture(cliff,p.zy).rgb+w.y*texture(cliff,p.xz).rgb+w.z*texture(cliff,p.xy).rgb;
 vec3 soil=texture(bank,uv*.41).rgb;
 vec3 sod=texture(meadow,uv*.38).rgb;
 vec3 tundra=mix(sod*vec3(.64,.82,.58),aerial*vec3(.26,.48,.24),smoothstep(7.,70.,distance_m));
 vec3 ground=mix(soil,tundra,dry);
 vec3 albedo=mix(ground,stone*vec3(.59,.68,.74)*(.49+aerial*.57),rock);
 float wet=1.-smoothstep(-.06,.31,pos.y);
 vec2 material=mix(texture(bank_arm,uv*.41).rg,texture(meadow_arm,uv*.38).rg,dry);
 ALBEDO=albedo*mix(.96,.46,wet)*(.69+material.r*.31);
 SPECULAR=.075;
 ROUGHNESS=mix(mix(material.g,.87,rock),.26,wet);
 vec3 perturbed=mix(texture(bank_n,uv*.41).xyz,texture(meadow_n,uv*.38).xyz,dry);
 vec3 cn=w.x*texture(cliff_n,p.zy).rgb+w.y*texture(cliff_n,p.xz).rgb+w.z*texture(cliff_n,p.xy).rgb;
 vec2 xy=mix(perturbed.xy,cn.xy,rock)*2.-1.;
 vec3 u=normalize(cross(n,abs(n.z)<.92?vec3(0,0,1):vec3(0,1,0)));
 NORMAL=normalize((VIEW_MATRIX*vec4(normalize(n+.64*(xy.x*u+xy.y*cross(u,n))),0.)).xyz);
}
