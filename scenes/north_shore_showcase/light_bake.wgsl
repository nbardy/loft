{{SOBOL}}
{{BOUNCES}}
// Both integrators use the same surface transport. The cache integrates this
// incident radiance over a sphere once, retaining both diffuse hemispheres.
fn baked_corner(p:vec3f,n:vec3f)->VertexLight {
    var up=vec3f(0);var down=vec3f(0);var visibility=0.0;
    let wet=p.y<creek_wave(p.xz).x-.018 && abs(p.x-creek(p.z))<2.6;
    let basis=leaf_basis(n);let key=419721u;
    for(var i=0u;i<80u;i++){
        let z=2*sobol(i,0u,key)-1;let az=TURN*sobol(i,1u,key);let r=sqrt(1-z*z);
        let w=basis*vec3f(r*cos(az),r*sin(az),z);
        var rho=vec3f(0);var geometry=vec4f(0);
        let origin=p+select(-n,n,z>=0)*.004;
        let L=trace_radiance(origin,w,i,key,false,wet,.005,&rho,&geometry);
        up+=L*max(z,0);down+=L*max(-z,0);
        if z>0 && intersect(origin,w,55,true).id==0xffffffffu {visibility+=.025;}
    }
    return VertexLight(vec4f(up*.05,visibility),vec4f(down*.05,1));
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
            CreekBed[i]=vec4f(baked_corner(point,normal).front.rgb,point.y);
        }
    }
    let facet=Patches[i];var out:LightPatch;
    for(var j=0u;j<4u;j++){
        out.corner[j]=baked_corner(facet.p[j].xyz,facet.n[j].xyz);
    }
    PatchLighting[i]=out;
}
