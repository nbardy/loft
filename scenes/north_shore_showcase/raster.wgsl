{{CANOPY}}
{{WATER}}
{{SITE}}
{{GEOMETRY}}
{{BOTANY}}
{{LAYERS}}
{{VOLUME}}
{{SURFACE}}
{{OPTICS}}
{{ATMOSPHERE}}
{{RAYS}}
{{FLAME}}
struct VertexLight { front:vec4f, back:vec4f, lamp:vec4f, moment:vec4f, beam:vec4f }
struct LightPatch { corner:array<VertexLight,4> }
@group(1) @binding(0) var<storage,read> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read> Habitat:array<EcoCell>;
@group(1) @binding(2) var<storage,{{LIGHT_ACCESS}}> PatchLighting:array<LightPatch>;
@group(1) @binding(3) var<storage,read> Nodes:array<Node>;
struct BedSample { radiance_depth:vec4f, valid:vec4f }
@group(1) @binding(4) var<storage,{{LIGHT_ACCESS}}> CreekBed:array<BedSample>;
struct V {@builtin(position) pos:vec4f,@location(0) p:vec3f,@location(1) uv:vec2f,
    @location(2) @interpolate(flat) tag:f32,@location(3) @interpolate(flat) primitive:u32,@location(4) bary:vec2f}
fn patch_corner(vi:u32)->u32{return array<u32,6>(0,1,2,0,2,3)[vi%6u];}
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
@group(2) @binding(0) var FacetBary:texture_2d<f32>;
@group(2) @binding(1) var vis_tex:texture_2d<u32>;
@vertex fn fullscreen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
{{POOL_RESOLVE}}
fn reflected_hit(p:vec3f,d:vec3f)->vec4f {
    let h=intersect(p+d*.005,d,65.0,false);
    if h.id==0xffffffffu {return vec4f(incoming_sky(p,d),80);}
    let facet=Patches[h.id];let tag=facet.n[0].w;let m=mat_id(tag);let q=p+d*h.t;
    let eco=Habitat[eco_index(q.xz)];let front=dot(interface_normal(facet,h.tri,h.n),-d)>0;
    let surface=forest_surface(m,q,h.n,facet.p[1].xyz-facet.p[0].xyz,h.uv,u32(tag)/16u,eco,front,.028,-d);
    if m==FIRE {return vec4f(flame(h.uv),h.t);}
    let j=h.tri+1u;let k=j+1u;
    let axis=facet.p[j].xyz-facet.p[0].xyz;let second=facet.p[k].xyz-facet.p[0].xyz;
    let cr=cross(axis,second);let den=max(dot(cr,cr),1e-19);let rel=q-facet.p[0].xyz;
    let u=dot(cross(rel,second),cr)/den;let v=dot(cross(axis,rel),cr)/den;let w=1-u-v;
    let cache=PatchLighting[h.id];let e0=cache.corner[0];let e1=cache.corner[j];let e2=cache.corner[k];
    let E=select(e0.back.rgb*w+e1.back.rgb*u+e2.back.rgb*v,e0.front.rgb*w+e1.front.rgb*u+e2.front.rgb*v,front);
    let other=select(e0.front.rgb*w+e1.front.rgb*u+e2.front.rgb*v,e0.back.rgb*w+e1.back.rgb*u+e2.back.rgb*v,front);
    return vec4f(surface_sky(surface.bsdf,-d,E,other,E),h.t);
}
{{PROBE_BAKE}}
@fragment fn resolve(@builtin(position) pixel:vec4f)->@location(0) vec4f {
    let xy=vec2i(pixel.xy);let vis=textureLoad(vis_tex,xy,0).xy;
    if vis.y==0u || vis.x==LOFT_EMPTY {return vec4f(0);}
    let primitive=vis.x-1u;let i=primitive/2u;let j=1u+(primitive&1u);let k=j+1u;
    let mesh=Patches[i];let bary=textureLoad(FacetBary,xy,0).xy;let w=1-bary.x-bary.y;
    let uv=unpack_uv(mesh.p[0].w)*w+unpack_uv(mesh.p[j].w)*bary.x+unpack_uv(mesh.p[k].w)*bary.y;
    let view=-loft_ray(pixel.xy);let depth=bitcast<f32>(vis.y);let p=frame.eye.xyz-view*depth;
    let raw=safeunit(mesh.n[0].xyz*w+mesh.n[j].xyz*bary.x+mesh.n[k].xyz*bary.y);
    let front=dot(interface_normal(mesh,primitive&1u,raw),view)>=0;let tag=mesh.n[0].w;let m=mat_id(tag);let id=u32(tag)/16u;
    let across=mesh.p[1].xyz-mesh.p[0].xyz;
    let a=PatchLighting[i].corner[0];let b=PatchLighting[i].corner[j];let c0=PatchLighting[i].corner[k];
    let front_light=a.front*w+b.front*bary.x+c0.front*bary.y;
    let back_light=a.back*w+b.back*bary.x+c0.back*bary.y;
    let e1=select(back_light.rgb,front_light.rgb,front);let e2=select(front_light.rgb,back_light.rgb,front);
    // These two interfaces have closed-form transport and no opaque closure.
    if m==WATER || m==FIRE {
        if {{NORMAL}}u==1u {
            let n=select(-raw,raw,front);
            return vec4f(.5+.5*normalize(n+view*max(0.,.045-dot(n,view))),f32(m));
        }
        if m==FIRE {return vec4f(flame(uv),f32(m));}
        let wv=creek_wave(p.xz);let wn=normalize(vec3f(-wv.y,1.,-wv.z));let f=water_fresnel(dot(wn,view));
        let bed=stream_transmission(p,refract(-view,wn,1./1.333));
        let c=mix(mix(bed,creek_radiance(p,reflect(-view,wn)),f),vec3f(.73,.76,.69)*e1,creek_foam(p));
        return vec4f(c,f32(m));
    }
    let foot=.79*depth/f32(frame.size.y);
    let eco=Habitat[eco_index(p.xz)];
    let surface=forest_surface(m,p,raw,across,uv,id,eco,front,foot,view);
    let bsdf=surface.bsdf;let n=bsdf.n;
    let broad=select(-raw,raw,front);
    let moment=a.moment.xyz*w+b.moment.xyz*bary.x+c0.moment.xyz*bary.y;
    let y=vec3f(.2126,.7152,.0722);
    let turn=.5*dot(n-broad,moment);
    // E(n)-E(-n) is the first angular moment projected onto n. Rotate that
    // measured component and retain the even-order part of the corner cache.
    let ratio=clamp(1.+turn/max(.15,dot(e1,y)),.45,2.2);
    let reverse=clamp(1.-turn/max(.15,dot(e2,y)),.45,2.2);
    var micro=1.;
    if surface.amount>.004 {
        let direction=normalize(broad+moment/max(.001,2*length(moment)));
        micro=mix(.82,1.,forest_shadow(surface,p,broad,direction,foot));
    }
    let reflection=e1*(.83+.34*front_light.w);
    var c=surface_sky(bsdf,view,e1*ratio*micro,e2*reverse,reflection);
    let flux=a.lamp.rgb*w+b.lamp.rgb*bary.x+c0.lamp.rgb*bary.y;
    if max(flux.x,max(flux.y,flux.z))>.0001 {
        let beam=a.beam.xyz*w+b.beam.xyz*bary.x+c0.beam.xyz*bary.y;
        let wi=beam/max(length(beam),1e-7);var vis_micro=1.;
        if surface.amount>.004 {vis_micro=forest_shadow(surface,p,broad,wi,foot);}
        c+=surface_eval(bsdf,view,wi)*flux*min(1.,length(beam))*vis_micro;
    }
    if {{NORMAL}}u==1u {c=.5+.5*n;}
    return vec4f(c,f32(m+16u*select(0u,id,m==CARVED)));
}
