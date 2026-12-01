{{CACHE}}
@group(3) @binding(0) var ForestNormal:texture_2d<f32>;
@group(3) @binding(1) var ForestChart:texture_2d<f32>;
@group(3) @binding(2) var vis_tex:texture_2d<u32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn resolve(@builtin(position) xy:vec4f)->@location(0) vec4f {
    let q=vec2i(xy.xy);let d=loft_ray(xy.xy);let vis=textureLoad(vis_tex,q,0).xy;
    if vis.x==LOFT_EMPTY || vis.y==0u {return vec4f(sky(d),70);}
    let id=vis.x-1u;let mesh=Patches[id];let m=mat_id(mesh.n[0].w);
    let depth=bitcast<f32>(vis.y);let p=frame.eye.xyz+d*depth;let eye=-d;
    let chart=textureLoad(ForestChart,q,0);let uv=chart.xy;let n=normalize(textureLoad(ForestNormal,q,0).xyz);
    if m==WATER {
        let w=creek_wave(p.xz);let wn=normalize(vec3f(-w.y,1.,-w.z));let f=water_fresnel(dot(eye,wn));
        let c=mix(stream_transmission(p,refract(d,wn,1./1.333)),creek_radiance(p,reflect(d,wn)),f);
        return vec4f(fog(p,mix(c,vec3f(.77,.82,.80),creek_foam(p)*.75),depth),depth);
    }
    if m==FIRE {return vec4f(wick(uv),depth);}
    let s=shade_material(id,p,n,uv,eye);let sun=normalize(vec3f(-.69,.73,.19));
    let corners=Visibility[select(id,u32(mesh.p[1].w),id>=MACRO)];
    let light=mix(mix(corners[0],corners[1],chart.z),mix(corners[3],corners[2],chart.z),chart.w);
    let hemi=.48+.52*s.n.y;
    let upper=vec3f(.63,.69,.76)*hemi+vec3f(.16,.18,.12);
    let back=vec3f(.16,.20,.13)+vec3f(.69,.81,.84)*(1.-hemi);
    var col=surface_sky(s,eye,upper,back,upper)*(.72+.28*light.y);
    col+=surface_eval(s,eye,sun)*vec3f(2.65,2.32,1.73)*(.22+.78*light.x);
    if light.z>0. {
        let delta=vec3f(SHRINE.x-.032,shrine_floor()+.774,SHRINE.z+.062)-p;
        col+=light.z*surface_eval(s,eye,normalize(delta))*vec3f(.185,.071,.014)/max(.009,dot(delta,delta));
    }
    return vec4f(fog(p,col,depth),depth);
}
