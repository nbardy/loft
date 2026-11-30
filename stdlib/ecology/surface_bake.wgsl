// One finite-volume chart tile. The caller supplies its site, tile-completion
// lookup and output store. Film cannot cross the edge of a no-flow tile.
struct SurfaceSite {
    height:f32, up:f32, sky:f32, cell_width:f32,
    flood:f32, rain:f32, dt:f32, flow_area_scale:f32,
    initial:vec4f,
}
var<workgroup> bed:array<f32,256>;
var<workgroup> state:array<vec4f,256>;
var<workgroup> outflow:array<vec4f,256>;

@compute @workgroup_size(16,16) fn bake_surface_fields(@builtin(global_invocation_id) gid:vec3u,@builtin(local_invocation_index) i:u32) {
    if surface_tile_done((gid.xy/16u)*16u) {return;}
    let site=surface_site(gid.xy);
    let ix=i%16u; let iz=i/16u;
    let ids=vec4u(i-min(1u,ix),i+min(1u,15u-ix),i-min(1u,iz)*16u,i+min(1u,15u-iz)*16u);
    bed[i]=site.height; state[i]=site.initial;
    workgroupBarrier();
    var fields:SurfaceFields;
    for(var s=0u;s<{{STEPS}}u;s++){
        let a=state[i]; let heads=vec4f(bed[ids.x]+state[ids.x].x,bed[ids.y]+state[ids.y].x,bed[ids.z]+state[ids.z].x,bed[ids.w]+state[ids.w].x);
        outflow[i]=a.x*runoff_fraction(site.height+a.x,heads,a.x,site.cell_width,site.dt);
        workgroupBarrier();
        let incoming=outflow[ids.x].y*f32(ix>0u)+outflow[ids.y].x*f32(ix<15u)
                    +outflow[ids.z].w*f32(iz>0u)+outflow[ids.w].z*f32(iz<15u);
        let lap=state[ids.x].z+state[ids.y].z+state[ids.z].z+state[ids.w].z-4*a.z;
        fields={{STEP}}(a,incoming-dot(outflow[i],vec4f(1)),lap,site.up,site.sky,1+incoming*site.flow_area_scale,site.height,site.flood,site.rain,site.dt);
        workgroupBarrier();
        state[i]=vec4f(fields.wet_film,fields.pore_water,fields.biomass,fields.tannin_stain);
        workgroupBarrier();
    }
    publish_surface(gid.xy,site,fields);
}
