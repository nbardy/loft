fn castSettings()->vec4f {return {{CASTING}}();}
fn anatomySettings()->vec4f {return {{ANATOMY}}();}
fn flexJoin(a:f32,b:f32,w:f32)->f32 {return {{FLEX}}(a,b,w,.063,.014,anatomySettings().y,.105,2.);}
fn plateFold(d:f32,seam:f32)->f32 {return {{STEP_FOLD}}(d,seam,.009,.018);}
fn garment()->vec4f {return {{COSTUME}}();}
fn cinch(d:f32,u:f32)->f32 {return {{PINCH}}(d,u,.007,.004,.023);}
fn pleat(d:f32,u:f32,h:f32)->f32 {return {{DRAPE}}(d,u,h,.041);}
{{QUILT}}
{{CURVES}}
{{BASE_SRC}}
{{KIT_SRC}}
{{ROBE_SRC}}
{{ENGINE}}
{{SHADOW_PCF}}
const normalView={{NORMALS}}u==1u;
fn localEye()->vec3f {return frame.eye.xyz;}
fn rayCount()->i32 {return i32(castSettings().w);}
fn mappedSun(p:vec3f,n:vec3f,soft:f32)->f32 {
    let px=frame.view_proj*vec4f(p,1);
    return vol_shadow_map_pcf(p,n,normalize(frame.sun.xyz),.004,floor(px.xy/px.w*vec2f(frame.size.xy)*.5),soft*.74);
}
fn dye(id:i32)->vec3f {
    let coat=array<vec3f,7>(vec3f(.31,.26,.218),vec3f(.68,.36,.147),vec3f(.68,.372,.139),vec3f(.182,.104,.063),vec3f(.806,.644,.414),vec3f(.68,.65,.604),vec3f(.049,.036,.029));
    if id<20 {return coat[id%10-1]*select(1.,select(.52,1.12,id==16),id>10);}
    return array<vec3f,13>(
       vec3f(.744,.609,.444),vec3f(.022,.012,.009),vec3f(1.,.46,.054),
       vec3f(.036,.059,.151),vec3f(.169,.076,.039),vec3f(.529,.307,.113),
       vec3f(.117,.239,.194),vec3f(.439,.344,.253),vec3f(.039,.107,.342),
       vec3f(3.7,.537,.029),vec3f(.87,.839,.794),vec3f(.043,.036,.047),vec3f(.483,.227,.066))[id-20];
}
fn finishSettings()->vec3f {return {{FINISH}}();}
fn lightRig()->vec4f {return {{LIGHTING}}();}
{{NOISE_SRC}}
{{HAIR_SRC}}
{{FIBERS}}
fn relief(p:vec3f,h:f32)->vec2f {
    let e=vec2f(h,0);
    return {{CURVATURE}}(dist(p),dist(p+e.xyy),dist(p-e.xyy),dist(p+e.yxy),dist(p-e.yxy),dist(p+e.yyx),dist(p-e.yyx),h);
}
{{MATERIALS}}
fn background(ro:vec3f,rd:vec3f,l:vec3f,uv:vec2f)->vec3f {
    let halo=exp(-3.8*dot(uv,uv));
    let wall=mix(vec3f(.216,.205,.206),vec3f(.593,.522,.451),saturate(.51-uv.y+.21*halo))+
        lightRig().w*halo*vec3f(.52,.48,.43);
    if rd.y>=0. {return wall;}
    let p=ro-rd*(ro.y/rd.y);
    let near=1.-smoothstep(.55,3.4,abs(dot(p.xz,normalize(ro.xz))));
    let n=vec3f(0,1,0);
    // The empty-space bound outside each slot is not a contact distance.
    let settings=castSettings();
    let axis=vec2f(cos(settings.y*.5235987756),-sin(settings.y*.5235987756));
    let slot=select(1.18*clamp(round(dot(p.xz,axis)/1.18),-3.,3.),0.,settings.x>.5);
    let zoom=select(1.,1.58,settings.x>.5 && round(settings.x)!=5.);
    let local=abs((p.xz-slot*axis)/zoom);
    let fade=smoothstep(.37,.54,max(local.x,local.y));
    let contact=mix(smoothstep(0.,.147*zoom,dist(p+.071*n)),1.,fade);
    let sun=mappedSun(p,n,5.);
    return mix(wall,vec3f(.666,.583,.492)*(.32+.68*sun)*(.53+.47*contact),near);
}
