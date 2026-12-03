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
    let distance_m=select(bitcast<f32>(vis.y),70.,miss);
    let vol=flame_volume(frame.eye.xyz,d,distance_m,.5);
    if miss {return vec4f(vol.rgb+vol.w*sky_at(frame.eye.xyz,d),70);}
    let id=vis.x-1u;let mesh=Patches[id];let pack=textureLoad(ForestNormal,q,0);let m=u32(pack.w);
    let depth=bitcast<f32>(vis.y);let p=frame.eye.xyz+d*depth;let eye=-d;
    let chart=textureLoad(ForestChart,q,0);let uv=chart.xy;let n=normalize(pack.xyz);
    if m==WATER {
        let w=water_optics(p);let wn=normalize(vec3f(-w.x,1.,-w.y));let f=water_fresnel(dot(eye,wn));
        let c=mix(refracted_bed(p,refract(d,wn,1./1.333)),creek_radiance(p,reflect(d,wn)),f);
        return vec4f(vol.rgb+vol.w*fog(p,mix(c,vec3f(.77,.82,.80),w.z),depth),depth);
    }
    var finish:ForestFinish;let s=shade_material(id,m,p,n,uv,eye,pixel_angle(f32(frame.size.y))*depth/max(.12,abs(dot(n,eye))),&finish);let sun=normalize(vec3f(-.69,.73,.19));
    let light=vec3f(chart.zw,fract(pack.w)*4.);
    let hemi=.48+.52*s.n.y;
    let upper=vec3f(.55,.64,.74)*hemi+vec3f(.16,.18,.12);
    let back=vec3f(.16,.20,.13)+vec3f(.69,.81,.84)*(1.-hemi);
    var col=surface_sky(s,eye,upper,back,upper)*multi_bounce_ao(.23+.77*light.y,s.body);
    col+=forest_eval(s,finish,eye,sun)*vec3f(2.65,2.32,1.73)*(.09+.91*light.x);
    if light.z>0. {
        let delta=firelight()-p;
        col+=light.z*forest_eval(s,finish,eye,normalize(delta))*vec3f(.376,.143,.025)/max(.009,dot(delta,delta));
    }
    return vec4f(vol.rgb+vol.w*fog(p,col,depth),depth);
}
