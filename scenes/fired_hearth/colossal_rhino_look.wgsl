fn mount()->vec3f {return {{DECK}}();}
fn strideSettings()->vec3f {return {{GAIT}}();}
fn wristJoin(a:f32,b:f32,m:f32)->f32 {return {{JOINT}}(a,b,m,.33,.14,.009,.51,4.);}
fn bevel(d:f32,plane:f32)->f32 {return {{PLANE}}(d,plane,.063,1.,.1);}
{{PLEATS}}
fn expressionSettings()->vec3f {return {{EXPRESSION}}();}
{{FACE}}
{{BODY}}
fn rigShape()->vec3f {return {{RIG_SHAPE}}();}
fn processionSettings()->vec3f {return {{PROCESSION}}();}
{{RANK_HEAD}}
{{RANK}}
{{RIG}}
{{SHADOW_PCF}}
{{DERMIS}}
{{NOISE_SRC}}
{{SILT}}
fn sandHaze()->f32 {return select(0.,{{RIDE}}(),carriesRider);}
fn morning()->f32 {return select(0.,sandHaze(),inspectionMode()<.5);}
fn lightSettings()->vec4f {return {{DAYLIGHT}}();}
{{AIR}}
{{FINISH}}
{{SPRAY}}
const normalView = {{NORMALS}}u == 1u;
fn rayCount()->i32 {return i32({{RAYS}}());}
fn worldDir(q:vec3f)->vec3f {return vec3f(q.z,q.y,-q.x);}
fn localEye()->vec3f {return localPoint(frame.eye.xyz);}
fn mappedSun(p:vec3f,n:vec3f,soft:f32)->f32 {
    let w=worldDir(p+travel());
    let px=frame.view_proj*vec4f(w,1);
    return vol_shadow_map_pcf(w,worldDir(n),normalize(frame.sun.xyz),.012,
        floor(px.xy/px.w*vec2f(frame.size.xy)*.5),soft*(1.35+.48*smoothstep(.2,3.7,p.y)));
}
{{ENGINE}}

// At a folded edge we measured up to 882 steps to the far bank.
// Keep the other portraits on their original 384-step budget.
@fragment fn trace_hide(@builtin(position) px:vec4f)->CreaturePixel {
    return resolveCreatureWithLimit(px,1024,true);
}
