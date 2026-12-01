{{SOBOL}}
{{BOUNCES}}
{{PROBE}}
fn baked_corner(p:vec3f,n:vec3f)->VertexLight {
    let wet=p.y<creek_wave(p.xz).x-.018 && abs(p.x-creek(p.z))<2.6;
    return vertex_irradiance(p,n,wet,distance(p,flame_center())<5.,256u);
}
var<workgroup> ready:u32;
@compute @workgroup_size(64) fn cache_light(@builtin(global_invocation_id) gid:vec3u,@builtin(local_invocation_index) lane:u32){
    let i=gid.x;
    // Only the group owner reads retained state. Broadcast before any writer
    // publishes its corner row, including on the first frame.
    if lane==0u {ready=select(0u,1u,i>=ACTIVE_PATCHES || PatchLighting[i].corner[0].back.w>0);}
    if workgroupUniformLoad(&ready)!=0u || i>=ACTIVE_PATCHES {return;}
    if i<32768u {
        let uv=(vec2f(f32(i%128u),f32(i/128u))+.5)/vec2f(128,256);
        let z=mix(-19.0,6.5,uv.y);let x=creek(z)+(2*uv.x-1)*2.65;
        // Land vertices can be buried in cobbles. Resolve the actual visible
        // substrate at centimetre spacing from just inside the free surface.
        let o=vec3f(x,creek_wave(vec2f(x,z)).x-.013,z);let down=vec3f(0,-1,0);
        let h=intersect(o,down,3,false);
        if h.id!=0xffffffffu {
            let point=o+down*h.t;let normal=select(-h.n,h.n,h.n.y>=0);
            let light=baked_corner(point,normal);let mesh=Patches[h.id];let tag=u32(mesh.n[0].w);
            let s=forest_surface(tag%16u,point,h.n,mesh.p[1].xyz-mesh.p[0].xyz,h.uv,tag/16u,
                Habitat[eco_index(point.xz)],h.n.y>=0,.013,-down);
            let c=surface_sky(s.bsdf,-down,light.front.rgb,light.back.rgb,light.front.rgb);
            CreekBed[i]=BedSample(vec4f(c,point.y),vec4f(1,0,0,0));
        }
    }
    let facet=Patches[i];var out:LightPatch;
    for(var j=0u;j<4u;j++){
        out.corner[j]=baked_corner(facet.p[j].xyz,facet.n[j].xyz);
    }
    PatchLighting[i]=out;
}
