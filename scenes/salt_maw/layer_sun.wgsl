@group(1) @binding(0) var<storage,read_write> LayerLight:array<vec4f>;
@group(1) @binding(1) var<storage,read> FloorDust:array<f32>;
@group(3) @binding(0) var SunMap:texture_depth_2d;
fn stop_settings()->vec4f{return {{STOPS}}();}
{{SUN}}
{{NOISE}}
{{UPPER}}
{{BOX}}
{{SUNLIGHT}}
fn extinction_at(cell:vec3i)->f32 {return FloorDust[low_index(cell)];}
{{INTEGRAL}}
@compute @workgroup_size(128) fn illuminate_air(@builtin(global_invocation_id) id:vec3u){
    let j=id.x;
    if j>=344064u || {{LAYER}}().x<=0. {return;}
    let i=vec3i(i32(j%128u),i32((j/128u)%24u),i32(j/3072u));
    let sigma=FloorDust[j];
    let optical=voxel_depth(i,key(),vec3f(LOW_PITCH),LOW_CELLS);
    let beam=exp(-{{STAGE}}().z*optical);
    let fraction=sun_coverage(low_point(i));
    // Z remains the local opacity. A ray from the spray starts below
    // this deck and applies its own column once at its own location.
    LayerLight[j]=vec4f(sigma,sigma*beam*fraction*high_beam(low_point(i)),1.-beam,fraction);
}
