@group(1) @binding(0) var FlowSurface:texture_2d<f32>;
@group(1) @binding(1) var LavaRelief:texture_2d<f32>;
@group(1) @binding(2) var Steam:texture_2d<f32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn noise3(q:vec3f)->f32 {
    let base=vec3u(vec3i(floor(q)));let f=fract(q);let t=f*f*(3.-2.*f);
    let h=dot(base,vec3u(1597334677u,3812015801u,2798796415u));
    var v=vec2f(0);
    for(var i=0u;i<2u;i++){
        var k=h+i*2798796415u+vec4u(0u,1597334677u,3812015801u,1114383182u);
        k=(k^(k>>vec4u(16u)))*vec4u(2246822519u);k^=k>>vec4u(13u);
        let a=vec4f(k)/4294967296.;
        v[i]=mix(mix(a.x,a.y,t.x),mix(a.z,a.w,t.x),t.y);
    }
    return mix(v.x,v.y,t.z);
}
fn gas_column(p:vec3f,source:vec2f,strength:f32)->f32 {
    let h=p.y-.08;
    let drift=vec2f(.75,.26)*h+vec2f(.12*sin(h*8.+source.y),.08*cos(h*7.));
    let side=p.xz-source-drift;
    let r=.085+.36*h;
    let d2=dot(side,side)/(r*r);
    if h<0. || h>1.22 || d2>4.5 {return 0.;}
    let t=frame.eye.w;
    let coord=vec3f(p.x-.09*t,p.y-.22*t,p.z-.03*t);
    let swirl=noise3(coord*4.5);
    let billow=.63*swirl+.30*noise3(coord*11.+2.2*swirl)+.07*noise3(coord*26.);
    return strength*exp(-1.1*d2)*smoothstep(.33,.72,billow)*smoothstep(0.,.12,h)
           *(1.-smoothstep(.64,1.22,h));
}
@fragment fn steam(@builtin(position) px:vec4f)->@location(0) vec4f {
    let size=vec2f(textureDimensions(FlowSurface));
    let fine=clamp(vec2i(px.xy*2.),vec2i(0),vec2i(size)-1);
    let limit=textureLoad(FlowSurface,fine,0).w;
    let eye={{EYE_AT}}();let f=normalize({{FOCUS}}()-eye);
    let right=normalize(cross(f,vec3f(0,1,0)));let up=cross(right,f);
    let film=(vec2f(fine)+.5-size*.5)/size.y;
    let ray=normalize(f+.64*(film.x*right-film.y*up));
    let near=max(0.,(1.32-eye.y)/ray.y);
    let far=min(limit,(.08-eye.y)/ray.y);
    if far<=near {return vec4f(0,0,0,1);}
    var L=vec3f(0);var tr=1.;
    let ds=(far-near)/20.;
    for(var j=0u;j<20u;j++){
        let p=eye+ray*(near+(f32(j)+.5)*ds);
        let rho=gas_column(p,vec2f(1.87,2.98),8.5)+gas_column(p,vec2f(2.46,.74),.65);
        if rho<.001 {continue;}
        let kelvin=textureLoad(LavaRelief,vec2i(fract(p.xz*.25)*1024.),0).y;
        let light=vec3f(.14,.20,.29)+vec3f(.55,.17,.033)*exp(-3.4*p.y)*smoothstep(820.,1350.,kelvin);
        let absorb=1.-exp(-rho*ds);
        L+=tr*absorb*light;
        tr*=1.-absorb;
    }
    return vec4f(L,tr);
}
@fragment fn composite(@builtin(position) px:vec4f)->@location(0) vec4f {
    let size=vec2i(textureDimensions(Steam));
    let q=px.xy*.5-.5;let i=vec2i(floor(q));let f=fract(q);
    let g=mix(mix(textureLoad(Steam,clamp(i,vec2i(0),size-1),0),
                  textureLoad(Steam,clamp(i+vec2i(1,0),vec2i(0),size-1),0),f.x),
              mix(textureLoad(Steam,clamp(i+vec2i(0,1),vec2i(0),size-1),0),
                  textureLoad(Steam,clamp(i+1,vec2i(0),size-1),0),f.x),f.y);
    return vec4f(g.rgb+g.a*textureLoad(FlowSurface,vec2i(px.xy),0).rgb,1);
}
