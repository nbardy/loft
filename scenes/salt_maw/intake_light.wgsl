// Store the incident fields and the optical coordinate. Scattering
// is evaluated at the actual camera intersection with the medium.
@group(1) @binding(0) var<storage,read_write> IntakeLight:array<vec2u>;
@group(1) @binding(1) var<storage,read> ColumnArea:array<u32>;
@group(1) @binding(2) var<storage,read> SandDepth:array<f32>;
@group(1) @binding(3) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(4) var<storage,read> FineDust:array<f32>;
@group(1) @binding(5) var<storage,read> LayerLight:array<vec4f>;
@group(1) @binding(6) var<storage,read> HazeField:array<vec2u>;
@group(3) @binding(0) var SunMap:texture_depth_2d;

fn stop_settings()->vec4f{return {{STOPS}}();}
fn layer_settings()->vec4f{return {{LAYER}}();}
fn plume()->vec4f {return {{PLUME}}();}
fn outer_cloud()->vec4f {return {{OUTER}}(frame.eye.w);}
{{BOX}}
{{LOW}}
{{GRID}}
{{VOLUME}}
{{NOISE}}
{{SUN}}
{{UPPER}}
{{FINE_FOLD}}
{{DEPTH}}

fn unblocked(p:vec3f)->f32 {
    let s=key_clip(p);
    if max(abs(s.x),abs(s.y))>.99 {return 1.;}
    let uv=(s.xy*vec2f(.5,-.5)+.5)*vec2f(textureDimensions(SunMap))-.5;
    let i=vec2i(floor(uv));
    let t=fract(uv);
    var tr=0.;
    for(var j=0u;j<4u;j++){
        let k=vec2i(i32(j&1u),i32(j>>1u));
        let w=select(1.-t,t,k==vec2i(1));
        tr+=w.x*w.y*step(s.z-.0004,textureLoad(SunMap,i+k,0));
    }
    return tr;
}

@compute @workgroup_size(128) fn radiance(@builtin(global_invocation_id) id:vec3u) {
    let share={{VOLUME_SHARE}}();
    if share<=0. || frame.eye.w>=6.625 {return;}
    let i=id.x;
    // A gap still carries a prefix. Retain it so interpolation
    // through two separated curtains cannot lose the first shadow.
    // Nonnegative depth spans 2^-17 to 2^23. Keep six exponent
    // bits and ten mantissa bits without optional fp16 operations.
    // The rebased exponent starts at -24. Code zero is empty.
    let bits=bitcast<u32>(SandDepth[i])+4096u;
    let prefix=((max(bits,0x33800000u)-0x33800000u)>>13u)<<16u;
    let w=ColumnArea[i];
    if w==0u {IntakeLight[i]=vec2u(prefix,0u);return;}
    let sigma=f32(w)/16384.*share;
    let sun=key();
    let side=normalize(cross(vec3f(0,1,0),sun));
    let q=.25*(vec3f(f32(i%128u),f32(i/128u%128u),f32(i/16384u))-63.5);
    let p=vec3f(-27.,{{CLIFF}}().x-4.,0.)+side*q.x+cross(sun,side)*q.y-sun*q.z;
    let sky=dust_visibility(p,vec3f(0,1,0),1.);
    let outdoor=unblocked(p)*high_beam(p)*floor_transmittance(p)*mix(1.,light_at(p).z,{{CLOUDS}}().x);
    let direct=dust_visibility(p,sun,outdoor);
    let incident=pack4x8unorm(vec4f(direct,sky,0.,0.));
    IntakeLight[i]=vec2u(prefix|incident,bitcast<u32>(sigma));
}
