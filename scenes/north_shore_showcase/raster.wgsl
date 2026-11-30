{{CANOPY}}
{{SITE}}
{{GEOMETRY}}
{{LAYERS}}
{{FOLIAGE}}
{{OPTICS}}
@group(1) @binding(0) var<storage,read> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read> Habitat:array<EcoCell>;
@group(2) @binding(0) var GroveShadow:texture_depth_2d;
struct VertexLight { front:vec4f, back:vec4f }
struct LightPatch { corner:array<VertexLight,4> }
@group(1) @binding(2) var<storage,{{LIGHT_ACCESS}}> PatchLighting:array<LightPatch>;
struct V { @builtin(position) pos:vec4f,@location(0) p:vec3f,@location(1) n:vec3f,@location(2) uv:vec2f,@location(3) @interpolate(flat) tag:f32,@location(4) front_light:vec4f,@location(5) back_light:vec4f }
fn sun_clip(p:vec3f)->vec4f {
    let right=normalize(cross(vec3f(0,1,0),OPENING)); let up=cross(OPENING,right);
    let q=p-vec3f(0,1,-2); return vec4f(dot(q,right)/10.5,dot(q,up)/10.5,0.5-dot(q,OPENING)/42,1);
}
fn corner(vi:u32)->V {
    let i=vi/6u; let j=array<u32,6>(0,1,2,0,2,3)[vi%6u];
    let pos=Patches[i].p[j]; let n=Patches[i].n[j];
    return V(frame.view_proj*vec4f(pos.xyz,1),pos.xyz,n.xyz,unpack_uv(pos.w),n.w,vec4f(0),vec4f(0));
}
@vertex fn camera_vs(@builtin(vertex_index) i:u32)->V {
    var v=corner(i);
    let j=array<u32,6>(0,1,2,0,2,3)[i%6u];
    v.front_light=PatchLighting[i/6u].corner[j].front;
    v.back_light=PatchLighting[i/6u].corner[j].back;
    return v;
}
@vertex fn light_vs(@builtin(vertex_index) i:u32)->V { var v:V;
    if PatchLighting[0].corner[0].back.w>0 {v.pos=vec4f(2,2,1,1);return v;}
    v=corner(i); v.pos=sun_clip(v.p); return v; }
@fragment fn light_fs(v:V) { if leaf_mask(mat_id(v.tag),v.uv,floor(v.tag/16))<0 { discard; } }
fn shadow(p:vec3f,n:vec3f)->f32 {
    let c=sun_clip(p+n*0.006); let uv=c.xy*vec2f(0.5,-0.5)+0.5;
    if any(uv<vec2f(0)) || any(uv>=vec2f(1)) {return 1;}
    let dim=vec2i(textureDimensions(GroveShadow)); let px=vec2i(uv*vec2f(dim));
    var vis=0.0;
    for(var j=0;j<4;j++){
        let o=array<vec2i,4>(vec2i(-1,0),vec2i(1,-1),vec2i(0,1),vec2i(1,1))[j];
        vis+=0.25*f32(c.z-0.00065<=textureLoad(GroveShadow,clamp(px+o,vec2i(0),dim-1),0));
    } return vis;
}
fn incident(p:vec3f,n:vec3f)->VertexLight {
    let eco=Habitat[eco_index(p.xz)];
    let visibility=shadow(p,n); let gap=clamp(eco.hydro.z+0.20*(noise(p.xz*1.4)-0.5),0.015,1.0);
    let canopy=vec3f(0.21,0.43,0.067); var e1=vec3f(0); var e2=vec3f(0);
    for(var i=0;i<4;i++){
        let w=array<vec3f,4>(OPENING,vec3f(0.65,0.74,0.17),vec3f(-0.60,0.46,0.65),vec3f(0.21,0.36,-0.91))[i];
        let access=select(canopy_gap(w.y,(1.2+3.7*(1-eco.hydro.z))*(1+0.36*dot(w.xz,vec2f(sin(p.x),cos(p.z)))),0.85)*(0.11+0.89*visibility),gap*visibility,i==0);
        let sky=canopy_sky(w,ZENITH); e1+=canopy_light_field(n,w,sky,access,canopy,1.57);
        e2+=canopy_light_field(-n,w,sky,access,canopy,1.57);
    }
    return VertexLight(vec4f(e1,visibility),vec4f(e2,1));
}
{{BAKE_LIGHT}}
struct Out { @location(0) hdr:vec4f, @location(1) vis:vec2u }
@fragment fn camera_fs(v:V,@builtin(front_facing) front:bool)->Out {
    let m=mat_id(v.tag); let id=floor(v.tag/16); let mask=leaf_mask(m,v.uv,id);
    let footprint=max(length(dpdx(v.p)),length(dpdy(v.p)));
    if mask<0.0 { discard; }
    let view=normalize(frame.eye.xyz-v.p); let orig=surface_normal(m,v.p,normalize(v.n),v.uv,id);
    let variance=dot(fwidth(orig),fwidth(orig))*0.25;
    let n=select(-orig,orig,dot(orig,view)>=0);
    let eco=Habitat[eco_index(v.p.xz)]; let albedo=base_filtered(m,v.p,n,v.uv,id,eco,footprint);
    let side=dot(n,normalize(v.n))>=0;
    let e1=select(v.back_light.rgb,v.front_light.rgb,side);let e2=select(v.front_light.rgb,v.back_light.rgb,side);
    let visibility=v.front_light.w;let gap=eco.hydro.z;
    let nl=saturate(n.y); let ambient=(0.010+0.023*nl)*vec3f(0.68,0.78,0.43);
    var body=albedo;
    if m==MOSS { body=porous_velvet(albedo,0.22*eco.hydro.y,0.095,0.65,n,view,OPENING); }
    var c=body*(e1+ambient);
    if m==MOSS || m==TURF {
        // Standing shoots see the upper hemisphere even when their supporting
        // stone faces away. Index-matched tissue filters that additional flux.
        let upright=0.18+0.82*saturate(v.n.y+0.16);
        let upper=eco.hydro.z*canopy_sky(vec3f(0,1,0),ZENITH);
        c+=body*(0.56*upper*upright+0.22*e2)*vec3f(0.96,1.0,0.37);
    }
    if thin(m) { let s=slab_at(m,albedo,n,view,v.uv,front); let transmitted=slab_ibl(s,e1+ambient,e2,0.78);
        c=mix(transmitted,s.rho_d*(e1+ambient)+s.tau_d*e2,0.78)+0.18*albedo*e2; }
    if m==STONE || m==CARVED || m==WATER {
        let r=reflect(-view,n); let weight=select(saturate(eco.hydro.x*530.0),1.0,m==WATER);
        let f=dielectric_film(n,view,OPENING,toksvig_roughness(0.27,variance),0.020,weight);
        let fr=0.02+0.98*pow(1-saturate(dot(n,view)),5.0);
        c=c*f.x+vec3f(f.y)*visibility*gap+weight*fr*env_radiance(v.p,r)*canopy_gap(max(r.y,0.1),sky_lai(v.p,r),0.68);
    }
    if m==WATER {
        let foam=whitewater(v.p);
        let flow=fb(vec2f(v.p.x*15.0+0.47*v.p.z,v.p.z*2.0));
        c=mix(c*0.54+vec3f(0.022,0.028,0.019)*(0.65+flow),vec3f(2.9,3.1,2.8)*(0.30+0.70*gap),foam*0.90);
    }
    if m==FIRE { c=albedo; }
    let d=length(frame.eye.xyz-v.p);
    c=mist_color(v.p,-view,d,c);
    if {{NORMAL}}u==1u { c=n*0.5+0.5; }
    return Out(vec4f(c,1),vec2u(u32(v.tag),bitcast<u32>(d)));
}
