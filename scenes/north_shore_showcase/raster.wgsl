{{CANOPY}}
{{WATER}}
{{SITE}}
{{GEOMETRY}}
{{BOTANY}}
{{LAYERS}}
{{FOLIAGE}}
{{OPTICS}}
{{RAYS}}
struct VertexLight { front:vec4f, back:vec4f }
struct LightPatch { corner:array<VertexLight,4> }
@group(1) @binding(0) var<storage,read> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read> Habitat:array<EcoCell>;
@group(1) @binding(2) var<storage,{{LIGHT_ACCESS}}> PatchLighting:array<LightPatch>;
@group(1) @binding(3) var<storage,read> Nodes:array<Node>;
@group(1) @binding(4) var<storage,{{LIGHT_ACCESS}}> CreekBed:array<vec4f>;
struct V {@builtin(position) pos:vec4f,@location(0) p:vec3f,@location(1) uv:vec2f,
    @location(2) @interpolate(flat) tag:f32,@location(3) @interpolate(flat) primitive:u32,@location(4) bary:vec2f}
fn patch_corner(vi:u32)->u32{return array<u32,6>(0,1,2,0,2,3)[vi%6u];}
@vertex fn pool_vs(@builtin(vertex_index) vi:u32)->@builtin(position) vec4f {
    let p=Patches[59448u+vi/6u].p[patch_corner(vi)];
    return frame.view_proj*vec4f(p.xyz,1);
}
@vertex fn camera_vs(@builtin(vertex_index) vi:u32)->V {
    let corner=patch_corner(vi);
    let p=Patches[vi/6u].p[corner];let bary=array<vec2f,3>(vec2f(0),vec2f(1,0),vec2f(0,1))[vi%3u];
    return V(frame.view_proj*vec4f(p.xyz,1),p.xyz,unpack_uv(p.w),Patches[vi/6u].n[0].w,vi/3u,bary);
}
struct Coverage {@location(0) bary:vec4f,@location(1) vis:vec2u}
@fragment fn coverage(v:V)->Coverage {
    if leaf_mask(mat_id(v.tag),v.uv,floor(v.tag/16))<0 {discard;}
    return Coverage(vec4f(v.bary,f32(mat_id(v.tag)),1),vec2u(v.primitive+1u,bitcast<u32>(distance(frame.eye.xyz,v.p))));
}
{{BAKE_LIGHT}}
fn reflected_hit(p:vec3f,d:vec3f,bed:bool)->vec3f {
    let h=intersect(p+d*.005,d,65.0,false);
    if h.id==0xffffffffu {return incoming_sky(p,d);}
    let facet=Patches[h.id];let tag=facet.n[0].w;let m=mat_id(tag);let q=p+d*h.t;
    let eco=Habitat[eco_index(q.xz)];let front=dot(h.n,-d)>0;
    let a=material_at(m,q,h.n,h.uv,u32(tag)/16u,eco,front,.009,-d);
    if m==FIRE {return a.albedo;}
    let j=h.tri+1u;let k=j+1u;
    let axis=facet.p[j].xyz-facet.p[0].xyz;let second=facet.p[k].xyz-facet.p[0].xyz;
    let cr=cross(axis,second);let den=max(dot(cr,cr),1e-19);let rel=q-facet.p[0].xyz;
    let u=dot(cross(rel,second),cr)/den;let v=dot(cross(axis,rel),cr)/den;let w=1-u-v;
    let cache=PatchLighting[h.id];let e0=cache.corner[0];let e1=cache.corner[j];let e2=cache.corner[k];
    let E=select(e0.back.rgb*w+e1.back.rgb*u+e2.back.rgb*v,e0.front.rgb*w+e1.front.rgb*u+e2.front.rgb*v,front);
    var L=tissue(a)*E;
    if thin(m) {
        let normal=mapped_normal(a,h.n,facet.p[1].xyz-facet.p[0].xyz,-d);
        let slab=botanical_slab(a,normal,front,-d);
        let other=select(e0.front.rgb*w+e1.front.rgb*u+e2.front.rgb*v,e0.back.rgb*w+e1.back.rgb*u+e2.back.rgb*v,front);
        L=slab_ibl(slab,E,other,a.cavity_ao);
    }
    if bed && m==SOIL {
        let chart=vec2f((q.x-creek(q.z))/5.3+.5,(q.z+19)/25.5)*vec2f(128,256)-.5;
        let base=vec2i(floor(chart));let f=fract(chart);var light=vec3f(0);var norm=0.0;
        for(var y=0;y<2;y++){for(var x=0;x<2;x++){
            let c=clamp(base+vec2i(x,y),vec2i(0),vec2i(127,255));
            let sample=CreekBed[c.y*128+c.x];let w=select(1-f.x,f.x,x==1)*select(1-f.y,f.y,y==1)*exp(-8*abs(sample.w-q.y));
            light+=w*sample.rgb;norm+=w;
        }}
        if norm>.001 {L=tissue(a)*light/norm;}
    }
    if bed {L*=tannin_transmittance(h.t);}
    return L;
}
@group(2) @binding(0) var FacetBary:texture_2d<f32>;
@group(2) @binding(1) var vis_tex:texture_2d<u32>;
@vertex fn fullscreen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
// Trace only the projected creek ribbon. Search the pixel footprint at banks.
@fragment fn trace_pool(@builtin(position) pixel:vec4f)->@location(0) vec4f {
    let base=vec2i(pixel.xy)*4;let hi=vec2i(frame.size.xy)-1;
    for(var j=0u;j<16u;j++){
        let k=(j+10u)%16u;
        let q=min(base+vec2i(vec2u(k%4u,k/4u)),hi);
        if u32(textureLoad(FacetBary,q,0).z)!=WATER {continue;}
        let h=textureLoad(vis_tex,q,0).xy;
        let z=bitcast<f32>(h.y);let rd=loft_ray(vec2f(q)+.5);let p=frame.eye.xyz+rd*z;
        let w=creek_wave(p.xz);let n=normalize(vec3f(-w.y,1,-w.z));let f=water_fresnel(dot(n,-rd));
        return vec4f(mix(reflected_hit(p,refract(rd,n,1.0/1.333),true),reflected_hit(p,reflect(rd,n),false),f),z);
    }
    return vec4f(0);
}
@group(2) @binding(2) var PoolOptics:texture_2d<f32>;
fn creek_radiance(pixel:vec2i,depth:f32)->vec3f {
    let q=(vec2f(pixel)+.5)*.25-.5;let base=vec2i(floor(q));let hi=vec2i(textureDimensions(PoolOptics))-1;
    var color=vec3f(0);var sum=0.0;
    for(var y=0;y<=1;y++){for(var x=0;x<=1;x++){
        let c=base+vec2i(x,y);let tap=textureLoad(PoolOptics,clamp(c,vec2i(0),hi),0);
        if tap.w<=0 {continue;}
        let f=1-abs(q-vec2f(c));let weight=f.x*f.y*exp(-abs(tap.w-depth)/(.018+.012*depth));
        color+=weight*tap.rgb;sum+=weight;
    }}
    if sum<.00001 {return textureLoad(PoolOptics,clamp(pixel/4,vec2i(0),hi),0).rgb;}
    return color/sum;
}
@fragment fn resolve(@builtin(position) pixel:vec4f)->@location(0) vec4f {
    let xy=vec2i(pixel.xy);let vis=textureLoad(vis_tex,xy,0).xy;
    if vis.y==0u || vis.x==LOFT_EMPTY {return vec4f(0);}
    let primitive=vis.x-1u;let i=primitive/2u;let j=1u+(primitive&1u);let k=j+1u;
    let mesh=Patches[i];let bary=textureLoad(FacetBary,xy,0).xy;let w=1-bary.x-bary.y;
    let uv=unpack_uv(mesh.p[0].w)*w+unpack_uv(mesh.p[j].w)*bary.x+unpack_uv(mesh.p[k].w)*bary.y;
    let view=-loft_ray(pixel.xy);let depth=bitcast<f32>(vis.y);let p=frame.eye.xyz-view*depth;
    let raw=safeunit(mesh.n[0].xyz*w+mesh.n[j].xyz*bary.x+mesh.n[k].xyz*bary.y);
    let front=dot(raw,view)>=0;let tag=mesh.n[0].w;let m=mat_id(tag);let id=u32(tag)/16u;
    let across=mesh.p[1].xyz-mesh.p[0].xyz;
    let l=PatchLighting[i];
    let front_light=l.corner[0].front*w+l.corner[j].front*bary.x+l.corner[k].front*bary.y;
    let back_light=l.corner[0].back*w+l.corner[j].back*bary.x+l.corner[k].back*bary.y;
    let foot=.79*depth/f32(frame.size.y);
    let eco=Habitat[eco_index(p.xz)];
    let a=material_at(m,p,raw,uv,id,eco,front,foot,view);var n=mapped_normal(a,raw,across,view);
    let e1=select(back_light.rgb,front_light.rgb,front);let e2=select(front_light.rgb,back_light.rgb,front);
    let body=tissue(a);
    // The wrapped sky projected on a tilted tangent frame. Its vertical
    // component is known from the CIE distribution even below the canopy.
    let cos_ratio=clamp((.52+.48*n.y)/max(.14,.52+.48*select(-raw.y,raw.y,front)),.55,2.4);
    var c=body*e1*cos_ratio;
    if thin(m) {
        let slab=botanical_slab(a,n,front,view);
        let budget=leaf_body_budget(leaf_fresnel(slab.n_dot_v),slab.coat_weight);
        // Project diffuse irradiance onto the two normalized wrapped lobes;
        // a flat half-space retains (1+2*w)/(1+w)^2 of the full lobe.
        let trans=.71*(1+2*.35)/pow(1+.35,2);
        let refl=budget*(1+2*.25)/pow(1+.25,2);
        c=slab.rho_d*e1*refl*multi_bounce_ao(a.cavity_ao,slab.rho_d)+slab.tau_d*e2*budget*trans
            +leaf_fresnel(slab.n_dot_v)*e1*.44;
        // The two irradiance hemispheres approximate a low-frequency incident field.
        let north=normalize(vec3f(-.28,.90,-.31));let scatter=lateral_slab(slab,view,north,a.thickness)*PI;
        c=mix(c,scatter*select(e2,e1,dot(n,north)>0),.19*(1-a.thickness));
    }
    if m==WATER {
        c=mix(creek_radiance(xy,depth),vec3f(.73,.76,.69)*e1,creek_foam(p));
    } else if m==STONE || m==CARVED || m==BRONZE {
        let r=reflect(-view,n);let film=1-dielectric_film(n,view,reflect(-view,n),a.roughness,.021,1-a.roughness).x;
        c=mix(c,incoming_sky(p,r)*front_light.w,film);
    }
    if m==FIRE {c=a.albedo;}
    if {{NORMAL}}u==1u {c=.5+.5*n;}
    return vec4f(c,f32(m+16u*select(0u,id,m==CARVED)));
}
