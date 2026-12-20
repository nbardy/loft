@group(3) @binding(0) var SunMap:texture_depth_2d;
fn visibility(p:vec3f,n:vec3f)->f32 {
    let q=key_clip(p+.085*n);
    let xy=vec2i((vec2f(.5,-.5)*q.xy+.5)*vec2f(textureDimensions(SunMap)));
    var v=0.;
    for(var i=-1;i<=1;i++){for(var j=-1;j<=1;j++){
        v+=step(q.z-.00035,textureLoad(SunMap,xy+vec2i(i,j),0));
    }}
    return v/9.;
}
@fragment fn shade(f:Fragment)->@location(0) vec4f {
    let c=camera();
    let view=normalize(c.aim+c.back*c.h*1.95-f.pos.xyz);
    let n=faceForward(normalize(f.normal),-view,normalize(f.normal));
    let vis=visibility(f.pos.xyz,n);
    let ao=mix(1.,.14,smoothstep(0.,12.,f.uv.z)*smoothstep(0.,.5,-f.pos.w));
    let light=.09+.14*(.5+.5*n.y)+.72*max(0.,dot(n,key()))*vis;
    let clay=vec3f(.71,.63,.55)*light*ao+.04*pow(1.-saturate(dot(n,view)),3.);
    return vec4f(select(clay,.5+.5*n,channel_id()==3.),1);
}
