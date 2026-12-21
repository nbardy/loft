@group(1) @binding(2) var<storage,read> LayerLight:array<vec4f>;
@group(1) @binding(3) var<storage,read> Pebbles:array<u32>;
fn layer_settings()->vec4f{return {{LAYER}}();}
{{BOX}}
{{LOW}}
fn plume()->vec4f {return {{PLUME}}();}
fn outer_cloud()->vec4f {return {{OUTER}}(frame.eye.w);}
{{GRID}}
@group(1) @binding(0) var<storage,read_write> HazeField:array<vec2u>;
@group(1) @binding(1) var<storage,read> DustDensity:array<u32>;
@group(3) @binding(0) var SunMap:texture_depth_2d;
fn rest_valves()->vec4f{return {{VALVES}}();}
fn stop_settings()->vec4f{return {{STOPS}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
{{SCORE}}
{{SUN}}
{{NOISE}}
{{UPPER}}
fn raw_density(i:vec3i,layer:u32)->f32 {
    if !voxel_in(i) {return 0.;}
    return f32(DustDensity[layer*CLOUD_CELLS+voxel_id(i)])/1048576.;
}
fn density(i:vec3i,layer:u32)->vec2f {
    if !voxel_in(i) {return vec2f(0.);}
    let j=voxel_id(i);
    let coarse=f32(Pebbles[layer*CLOUD_CELLS+j]);
    return vec2f(f32(DustDensity[layer*CLOUD_CELLS+j]),coarse)/1048576.;
}
fn filtered_density(i:vec3i,layer:u32)->vec2f {
    let x=vec3i(1,0,0);
    let y=vec3i(0,1,0);
    let z=vec3i(0,0,1);
    return .4*density(i,layer)+.1*(density(i+x,layer)+density(i-x,layer)
        +density(i+y,layer)+density(i-y,layer)+density(i+z,layer)+density(i-z,layer));
}
{{SUNLIGHT}}
@compute @workgroup_size(128) fn illuminate(@builtin(global_invocation_id) id:vec3u){
    let j=id.x;
    let ctrl={{CLOUDS}}();
    let st=stage_settings();
    let t=event_time();
    let layer=j/CLOUD_CELLS;
    let off=st.x<.5 || st.y<=0. || st.z<=0. || t<1. || t>spray_end({{INTAKE}}().x) || ctrl.x==0.;
    let flags=vec2u(DustDensity[2u*CLOUD_CELLS],DustDensity[2u*CLOUD_CELLS+1u]);
    if j==0u {HazeField[2u*CLOUD_CELLS]=select(flags,vec2u(0),off);}
    if off || flags[layer]==0u {
        HazeField[j]=vec2u(0u,bitcast<u32>(1.));
        return;
    }
    let i=vec3i(i32(j%96u),i32((j/96u)%64u),i32((j/6144u)%80u));
    let box=cloud_box(layer);
    let p=box.xyz+box.w*(vec3f(i)+.5);
    let uptake=select(smoothstep(6.84,7.34,t),0.,diving() || layer==0u);
    let opacity=ctrl.y/(box.w*box.w*box.w)*mix(1.,{{FEEDING}}().w,uptake);
    let counts=filtered_density(i,layer);
    let sigma=opacity*max(0.,counts.x-counts.y);
    let l=key();
    // The tap at the origin contributes half the optical path. Finish
    // outside the cell so that the receiver never shadows itself twice.
    var tau=.5*(opacity*counts.x)*box.w;
    let step_m=1.45;
    for(var k=0;k<44;k++){
        let q=vec3f(i)+.5+l*(1.17+step_m*f32(k));
        let cell=vec3i(floor(q));
        if !voxel_in(cell) || tau*st.z>6.2 {break;}
        tau+=box.w*step_m*opacity*raw_density(cell,layer);
    }
    let beam=exp(-st.z*tau);
    var light=0.;
    if sigma>0. {light=sigma*sun_coverage(p)*beam*floor_transmittance(p)*high_beam(p);}
    // A rational curve gives extra codes to the thin edge of the cloud.
    // It also avoids relying on the optional half-float packing feature.
    let pair=vec2f(sigma,light);
    let levels=min(vec2u(65534u),vec2u(round(65535.*pair/(pair+.125))));
    HazeField[j]=vec2u(levels.x|(levels.y<<16u),bitcast<u32>(beam));
}
