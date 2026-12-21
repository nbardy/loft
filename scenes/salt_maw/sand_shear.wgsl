{{SWEPT}}
{{NOISE}}
{{DEPOSIT}}
{{SCARP}}
struct Impulse { units:atomic<u32>,east:atomic<u32>,south:atomic<u32>,lift:atomic<u32> }
@group(1) @binding(0) var<storage,read_write> Shove:array<Impulse>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> SkinTrace:array<vec4f>;
fn paint(i:u32,amount:u32,v:vec3f){
    if amount==0u {return;}
    let impulse=bitcast<vec3u>(vec3i(round(v*f32(amount)*16.)));
    atomicAdd(&Shove[i].units,amount);
    atomicAdd(&Shove[i].east,impulse.x);
    atomicAdd(&Shove[i].south,impulse.z);
    atomicAdd(&Shove[i].lift,impulse.y);
}
fn panel(i:u32,j:u32)->mat4x3f {
    return mat4x3f(SkinTrace[i].xyz,SkinTrace[i+80u].xyz,SkinTrace[j+80u].xyz,SkinTrace[j].xyz);
}
@compute @workgroup_size(128) fn sweep_skin(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=2496000u || FlightStamp[9].x<.5 || FlightStamp[3].w<4.5 {return;}
    let tick=i/8000u;
    let idx=tick*8080u+i%8000u;
    let next=idx+1u-select(0u,80u,i%80u==79u);
    let f=swept_face(panel(idx,next),panel(idx+8080u,next+8080u),12.);
    if f.volume<.0001 {return;}
    let centre=f.centre.xz;
    let p=FlightStamp[0];
    let g=(centre-p.xy)/p.z+vec2f(31.5,23.5);
    if any(g<vec2f(0.)) || any(g>=vec2f(63.,47.)) {return;}
    let depth=face_level(centre,FlightStamp[39].x,sand_base(centre))-f.centre.y;
    // Shallow, mobile skin above the compacted tunnel. A deep section
    // still pays for cutting but its sand cannot reach the surface.
    let contact=smoothstep(-.09,.47,depth)*(1.-smoothstep(2.55,5.6,depth));
    if contact<=0. {return;}
    let crown=.25*(SkinTrace[idx].w+SkinTrace[next].w+SkinTrace[idx+80u].w+SkinTrace[next+80u].w);
    let settings=FlightStamp[40];
    let v=contact_velocity(f,FlightStamp[41].z*(.58+.79*crown));
    let speed=min(35.,length(v));
    // Redirect the part that cannot penetrate the solid bed towards
    // the nearest free flank. The sign of the tangential throw is kept.
    let lateral=tanh(.38*centre.y+1.33*f.normal.z);
    let rise=max(0.,v.y)+.61*max(0.,-v.y);
    let pulse=vec3f(v.x*.68,.76*rise+.42*speed,v.z*.65+.32*lateral*speed);
    let units=u32(round(4096.*f.volume*contact*settings.z*(.96+.34*crown)));
    let cell=3072u*(tick+1u)+u32(g.x)+64u*u32(g.y);
    let h=fract(g);
    let a=u32(round(f32(units)*(1.-h.y)));
    let b=units-a;
    let left=u32(round(f32(a)*(1.-h.x)));
    let lower=u32(round(f32(b)*(1.-h.x)));
    paint(cell,left,pulse);
    paint(cell+1u,a-left,pulse);
    paint(cell+64u,lower,pulse);
    paint(cell+65u,b-lower,pulse);
}
