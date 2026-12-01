// One workgroup integrates a static spherical visibility probe. The caller
// supplies reflected_hit(origin, direction) returning RGB and first-hit range.
var<workgroup> probe_ready:u32;
@compute @workgroup_size(64) fn bake_probes(@builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) lane:u32){
    let cell=vec2i(i32(group.x)%PROBE_GRID.x,i32(group.x)/PROBE_GRID.x);
    let base=probe_index(cell);
    if lane==0u {probe_ready=select(0u,1u,PoolOptics[base+PROBE_TEXELS].w>0);}
    if workgroupUniformLoad(&probe_ready)!=0u {return;}
    let p=probe_origin(cell);
    if lane==0u {PoolOptics[base+PROBE_TEXELS]=vec4f(p,1); }
    for(var i=i32(lane);i<PROBE_TEXELS;i+=64){
        let q=(vec2f(f32(i%PROBE_WIDTH),f32(i/PROBE_WIDTH))+.5)*(2./f32(PROBE_WIDTH))-1;
        let y=1-abs(q.x)-abs(q.y);let xz=select(oct_fold(q),q,y>=0);
        PoolOptics[base+i]=reflected_hit(p,normalize(vec3f(xz.x,y,xz.y)));
    }
}
