// Radiance and extinction of sand in suspension, collocated with the
// solar column integral. The eye sees all the media in front-to-back
// order and stops at the first actual surface.
@group(1) @binding(0) var<storage,read_write> IntakeLight:array<vec2u>;
@group(1) @binding(1) var<storage,read> ColumnArea:array<u32>;
@group(1) @binding(2) var<storage,read> SandDepth:array<f32>;
@group(1) @binding(3) var<storage,read> ViewFrame:array<vec4f>;
@group(1) @binding(4) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(5) var<storage,read> FineDust:array<f32>;
@group(1) @binding(6) var<storage,read> LayerLight:array<vec4f>;
@group(1) @binding(7) var<storage,read> HazeField:array<vec2u>;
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
{{THROUGH_SAND}}
{{STRAND_LIGHT}}
{{PROJECTION}}
{{CAMERA}}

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

// Integral of exp(-k*x) over one optical interval divided by
// its length. The two short branches avoid cancellation at the rim.
fn mean_beam(q:vec3f)->vec3f {
    return select((1.-exp(-q))/max(vec3f(1.e-6),q),
                  1.-q*(.5-q*(1./6.-q/24.)),q<vec3f(.05));
}

// Use the exact optical average of the two-stream solution within
// a voxel. A midpoint beam misses nearly all light in a thick cell.
fn slab_return(a:f32,d:f32,total:f32,mu:f32)->vec3f {
    if d<.03 {return column_return(a+.5*d,total,mu);}
    let front=exp(-SAND_K*a)*mean_beam(SAND_K*d);
    let back=exp(-SAND_K*max(0.,total-a-d))*mean_beam(SAND_K*d);
    let beam=exp(-a)*mean_beam(vec3f(d)).x;
    let both=exp(-SAND_K*total);
    let et=exp(-total);
    let r=SAND_R*both;
    let f=beam_mode(total,et,both);
    let h=SAND_H/(1.+SAND_K);
    let h0=h*(1.-et*both);
    let w=SAND_R/(1.-r*r);
    let u=front*w*(r*f-h0)+SAND_F*(front-beam)/(1.-SAND_K);
    let v=back*w*(r*h0-f)+h*(beam-et*back);
    let down=max(vec3f(0.),u+SAND_R*v);
    let up=max(vec3f(0.),v+SAND_R*u);
    let lobe=.76+.96*pow(saturate(.5+.5*mu),3.);
    return lobe*beam+1.73205081*(down+up)+.432*mu*(down-up);
}

@compute @workgroup_size(128) fn radiance(@builtin(global_invocation_id) id:vec3u) {
    let share={{VOLUME_SHARE}}();
    if share<=0. || frame.eye.w>=6.625 {return;}
    let i=id.x;
    let w=ColumnArea[i];
    if w==0u {IntakeLight[i]=vec2u(0);return;}
    let depth=f32(w)/65536.;
    let start=max(0.,SandDepth[i]-.5*depth);
    let last=(i%16384u)+127u*16384u;
    let total=max(start+depth,SandDepth[last]+f32(ColumnArea[last])/131072.);
    let sun=key();
    let side=normalize(cross(vec3f(0,1,0),sun));
    let q=.25*(vec3f(f32(i%128u),f32(i/128u%128u),f32(i/16384u))-63.5);
    let p=vec3f(-27.,{{CLIFF}}().x-4.,0.)+side*q.x+cross(sun,side)*q.y-sun*q.z;
    let direction=normalize(p-camera_origin(camera()));
    let mu=dot(direction,sun);
    let sky=dust_visibility(p,vec3f(0,1,0),1.);
    let outdoor=unblocked(p)*high_beam(p)*floor_transmittance(p)*mix(1.,light_at(p).z,{{CLOUDS}}().x);
    let direct=dust_visibility(p,sun,outdoor);
    let flux=slab_return(start,depth,total,mu);
    let source=SAND_OMEGA*(sky*vec3f(.181,.107,.061)+.25*vec3f(2.97,2.23,1.51)*direct*flux);
    let sigma=4.*depth*share;
    // Keep the extinction word lossless. A shared white of 0.35
    // gives fine resolution in the occluded spectrum without relying
    // on optional half-float packing support in the compute runner.
    let r=max(source,vec3f(0.));
    let c=vec3u(round(vec3f(2048.,2048.,1024.)*r/(r+.35)));
    let code=min(c,vec3u(2047u,2047u,1023u));
    IntakeLight[i]=vec2u(code.x|(code.y<<11u)|(code.z<<22u),bitcast<u32>(sigma));
}
