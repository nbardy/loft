{{PATH}}
{{LAYOUT}}
@group(1) @binding(0) var<storage,read_write> ProbeHits:array<ProbeSample>;
@group(1) @binding(1) var<storage,read> QuadBvh:array<vec4u>;
@group(1) @binding(2) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(3) @binding(0) var Z:texture_depth_2d;
fn bvhRow(i:u32)->vec4u {return QuadBvh[i];}
{{TRACE}}
fn arc_settings()->vec4f{return {{ARC}}(frame.eye.w);}
fn rest_valves()->vec4f{return {{VALVES}}();}
fn lens_settings()->vec4f{return {{LENS}}();}
fn stop_settings()->vec4f{return {{STOPS}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
{{SCORE}}
{{CAMERA}}
fn raw_clay(ray:vec3f,o:vec3f,h:MeshHit)->vec4f {
    if h.tri==0u {return vec4f(vec3f(.062,.057,.049)*(.91-.46*ray.y),.09);}
    let a=bvhRow(h.tri);
    let p=bitcast<vec3f>(a.xyz);
    let u=bitcast<vec3f>(bvhRow(h.tri+1u).xyz)-p;
    let v=bitcast<vec3f>(bvhRow(h.tri+2u).xyz)-p;
    let n=normalize(cross(v,u));
    let k=key();
    let ground=a.w>=150721u;
    let enamel=a.w>=139057u && !ground;
    let ink=select(select(vec3f(.58,.341,.193),vec3f(.74,.58,.35),enamel),vec3f(.733,.611,.439),ground);
    let cos_l=max(0.,dot(n,k));
    var sun=0.;
    if cos_l>0. {
        let x=o+h.t*ray+.002*n;
        let occ=intersectMesh(x,k,.001,700.,true);
        sun=select(0.,1.,occ.tri==0u);
    }
    let light=sun*cos_l;
    return vec4f(ink*(.087+.061*n.y+.85*light),light);
}
@compute @workgroup_size(128) fn probe(@builtin(global_invocation_id) id:vec3u){
    if {{MODE}}()<20. || {{MODE}}()>=23. {return;}
    let res=frame.size.xy;
    let stride=probe_stride();
    let dim=(res+vec2u(stride-1u))/stride;
    if id.x>=dim.x*dim.y {return;}
    let cell=vec2u(id.x%dim.x,id.x/dim.x);
    let pixel=min(res-1u,cell*stride+vec2u(stride/2u));
    let c=camera();
    let offset=(vec2f(pixel)+.5-.5*vec2f(res))*vec2f(1.,-1.)/f32(res.y);
    let ray=normalize(offset.x*c.right+offset.y*c.up-1.95*c.back);
    let o=c.aim+1.95*c.h*c.back;
    let forward=dot(-c.back,ray);
    let near=.25/forward;
    let far=.25*1.0004/((1.0004-1.)*forward);
    let z=textureLoad(Z,vec2i(pixel),0);
    let raster=select(-1.,near*1.0004/(1.0004-z),z<1.);
    let h=intersectMesh(o,ray,near,far,false);
    ProbeHits[id.x]=ProbeSample(vec4f(o,far),vec4f(ray,raster),
        vec4f(h.t,h.uv,f32(h.tri)),raw_clay(ray,o,h));
}
