{{CACHE}}
@group(3) @binding(0) var ForestNormal:texture_2d<f32>;
@group(3) @binding(1) var ForestChart:texture_2d<f32>;
@group(3) @binding(2) var vis_tex:texture_2d<u32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn resolve(@builtin(position) xy:vec4f)->@location(0) vec4f {
    let q=vec2i(xy.xy);let d=loft_ray(xy.xy);let vis=textureLoad(vis_tex,q,0).xy;
    let miss=vis.x==LOFT_EMPTY || vis.y==0u;
    let depth=select(bitcast<f32>(vis.y),70.,miss);
    let vol=flame_volume(frame.eye.xyz,d,depth,.5);
    let air=creek_air(frame.eye.xyz,d,depth);
    let glow=vol.rgb+vol.w*air.rgb;let trans=vol.w*air.w;
    if miss {return vec4f(glow+trans*sky_at(frame.eye.xyz,d),70);}
    let id=vis.x-1u;let pack=textureLoad(ForestNormal,q,0);let m=u32(pack.w);
    let p=frame.eye.xyz+d*depth;let eye=-d;
    let chart=textureLoad(ForestChart,q,0);let n=oct_normal(pack.xy);
    let light=Incident(vec2f(pack.z,fract(pack.w)*4.),unpack_sky(chart.zw));
    var finish:ForestFinish;
    if m==WATER {
        let w=water_optics(p);let wn=normalize(vec3f(-w.x,1.,-w.y));let f=water_fresnel(dot(eye,wn));
        let c=mix(refracted_bed(p,refract(d,wn,1./1.333)),creek_radiance(p,reflect(d,wn)),f);
        let foam=lit_surface(p,eye,foam_surface(wn),finish,light);
        return vec4f(glow+trans*mix(c,foam,select(0.,w.z,n.y>.5)),depth);
    }
    let footprint=pixel_angle(f32(frame.size.y))*depth/max(.12,abs(dot(n,eye)));
    let s=shade_material(id,m,p,n,chart.xy,eye,footprint,&finish);
    return vec4f(glow+trans*lit_surface(p,eye,s,finish,light),depth);
}
