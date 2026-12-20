{{PATH}}
fn plume()->vec4f {return {{PLUME}}();}
{{GRID}}
@group(1) @binding(0) var<storage,read_write> HazeField:array<vec2u>;
@group(1) @binding(1) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(2) var<storage,read> DustDensity:array<u32>;
@group(3) @binding(0) var SunMap:texture_depth_2d;
fn arc_settings()->vec4f{return {{ARC}}(frame.eye.w);}
fn rest_valves()->vec4f{return {{VALVES}}();}
fn lens_settings()->vec4f{return {{LENS}}();}
fn stop_settings()->vec4f{return {{STOPS}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
{{SCORE}}
{{CAMERA}}
fn raw_density(i:vec3i)->f32 {
    if !voxel_in(i) {return 0.;}
    return f32(DustDensity[voxel_id(i)])/1048576.;
}
fn filtered_density(i:vec3i)->f32 {
    let x=vec3i(1,0,0);
    let y=vec3i(0,1,0);
    let z=vec3i(0,0,1);
    return .4*raw_density(i)+.1*(raw_density(i+x)+raw_density(i-x)
        +raw_density(i+y)+raw_density(i-y)+raw_density(i+z)+raw_density(i-z));
}
fn sun_coverage(p:vec3f)->f32 {
    let q=key_clip(p);
    if max(abs(q.x),abs(q.y))>.98 {return 1.;}
    let uv=(vec2f(.5,-.5)*q.xy+.5)*vec2f(textureDimensions(SunMap));
    var result=0.;
    for(var k=0u;k<4u;k++){
        let d=13.*(vec2f(f32(k%2u),f32(k/2u))-.5);
        result+=.25*step(q.z-.00067,textureLoad(SunMap,vec2i(uv+d),0));
    }
    return result;
}
@compute @workgroup_size(128) fn illuminate(@builtin(global_invocation_id) id:vec3u){
    let j=id.x;
    let ctrl={{CLOUDS}}();
    let st=stage_settings();
    let t=event_time();
    if st.x<.5 || st.y<=0. || st.z<=0. || t<1. || t>spray_end() || ctrl.x==0. {
        HazeField[j]=vec2u(0u,bitcast<u32>(1.));
        return;
    }
    let i=vec3i(i32(j%96u),i32((j/96u)%64u),i32(j/6144u));
    let box=cloud_box();
    let p=box.xyz+box.w*(vec3f(i)+.5);
    let uptake=select(smoothstep(6.84,7.34,t),0.,diving());
    let opacity=ctrl.y/(box.w*box.w*box.w)*mix(1.,{{FEEDING}}().w,uptake);
    let sigma=opacity*filtered_density(i);
    let l=key();
    // The tap at the origin contributes half the optical path. Finish
    // outside the cell so that the receiver never shadows itself twice.
    var tau=.5*sigma*box.w;
    let step_m=1.45;
    for(var k=0;k<44;k++){
        let q=vec3f(i)+.5+l*(1.17+step_m*f32(k));
        let cell=vec3i(floor(q));
        if !voxel_in(cell) || tau*st.z>6.2 {break;}
        tau+=box.w*step_m*opacity*raw_density(cell);
    }
    let beam=exp(-st.z*tau);
    var light=0.;
    if sigma>0. {light=sigma*sun_coverage(p)*beam;}
    // A rational curve gives extra codes to the thin edge of the cloud.
    // It also avoids relying on the optional half-float packing feature.
    let pair=vec2f(sigma,light);
    let levels=min(vec2u(65534u),vec2u(round(65535.*pair/(pair+.125))));
    HazeField[j]=vec2u(levels.x|(levels.y<<16u),bitcast<u32>(beam));
}
