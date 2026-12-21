{{NOISE_SRC}}
{{FOLDS}}
{{RELIEF}}
fn phase()->vec3f {return {{MOTION}}();}
fn bosses(q:vec3f,mask:f32)->f32 {
    // Drive a single cosine lobe with distance to a jittered cell nucleus.
    // Its slope vanishes at the outer limit, avoiding repeated rows of studs.
    let cell=cells(q*vec3f(21.,24.,20.));
    let radial=min(.5,cell.y*(.97+.42*cell.z));
    let cluster=smoothstep(.21,.66,grain3(10.*q));
    return {{TUBERCLE}}(vec3f(radial,0,0),mask,1.,(.002+.005*cluster)*(.54+.46*cell.z));
}
fn walk()->vec4f {return {{GAIT_CONTROL}}();}
{{GAIT_MATH}}
{{STRIDE_SRC}}
{{MANTLE_SRC}}
fn footControls()->vec3f {return {{DIGITS}}();}
{{FEET_SRC}}
{{ANATOMY}}
{{FACE}}
{{TACK}}
fn localDir(w:vec3f)->vec3f {return vec3f(-w.z,w.y,w.x);}
fn localPoint(w:vec3f)->vec3f {return localDir(w)-vec3f(.36,0,0);}
fn dustColor()->vec3f {return {{PIGMENT}}();}
fn inspectMode()->i32 {return i32({{DIAGNOSTIC}}());}
fn rayCount()->i32 {return i32({{RAYS}}());}
const normalView = {{NORMALS}}u == 1u;
fn strain(x:vec3f,u:vec3f,v:vec3f,h:f32)->vec4f {return {{METRIC}}(x,u,v,h);}
{{SHADOW_PCF}}
fn rigLight()->vec4f {return {{LIGHT_CONTROLS}}();}
fn mappedSun(p:vec3f,n:vec3f,soft:f32)->f32 {
    let w=worldDir(p+vec3f(.36,0,0));
    let px=(frame.view_proj*vec4f(w,1));
    // Widen the penumbra on the upper limb. Keep buckle and toe contact sharp.
    let limb=smoothstep(.18,.54,p.y)*(1.-smoothstep(.76,1.04,p.y))
        *smoothstep(.22,.47,abs(p.z));
    return vol_shadow_map_pcf(w,worldDir(n),normalize(frame.sun.xyz),.004,
                              floor(px.xy/px.w*vec2f(frame.size.xy)*.5),soft+4.6*limb+1.7*groove(p.x+1.91,.24)*groove(p.y-1.29,.17));
}
{{HIDE}}
{{TERRAIN}}
{{ENGINE}}

fn worldDir(q:vec3f)->vec3f {return vec3f(q.z,q.y,-q.x);}
fn localEye()->vec3f {return localPoint(frame.eye.xyz);}
fn background(ro:vec3f,rd:vec3f,l:vec3f,uv:vec2f)->vec3f {
    if inspectMode()!=0 {return vec3f(.019,.024,.036);}
    let back=normalize(ro-vec3f(-.36,1.24,0));
    let side=normalize(cross(vec3f(0,1,0),back));
    return stems(plain(ro,rd,l,back,side,uv),back,side,ro,rd);
}
