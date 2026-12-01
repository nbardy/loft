{{FOG}}
fn lookupDFG(nv:f32,rough:f32)->vec2f {return vec2f(0);}
fn directLobe(s:Surface,v:vec3f,l:vec3f,dfg:vec2f)->vec3f {
    return {{MATERIAL}}(s.n,v,l,s.base,s.rough,s.metal,siteSheen(s),siteLeaf(s),siteFilm(s));
}
fn ambientVisibility(s:Surface,px:vec2i)->vec4f {return vec4f(s.n,nearVisibility(s));}
fn environmentLobe(s:Surface,v:vec3f,dfg:vec2f,ao:vec4f)->vec3f {
    let nv=max(dot(s.n,v),.0001);let alpha=s.rough*s.rough;
    let f0=mix(vec3f(.04),s.base,s.metal);
    let single=mx_ggx_albedo(nv,alpha,vec3f(1),vec3f(1)).x;
    let fresnel=mx_surface_fresnel(1.0,siteFilm(s),s.metal>.5,f0);
    let spec=mx_ggx_albedo(nv,alpha,fresnel,vec3f(1))*(1.0+(fresnel+(1.0-fresnel)/21.0)*(1.0-single)/single);
    var diffuse=vec3f(0);
    if s.metal<1.0 {
        for(var i=0u;i<12u;i++){
            let wi=cosineRay(s.n,i,12u);
            diffuse+=mx_eon(nv,max(dot(s.n,wi),.0001),clamp(dot(v,wi),.0001,1.0),s.rough,s.base)*sky(wi);
        }
        diffuse/=12.0;
        if s.id==2u {diffuse=.5*(diffuse+s.base*ambientAt(-s.n));}
    }
    let layer=(1.0-s.metal)*(1.0-spec)*diffuse+spec*reflectedLight(s,v);
    let fuzz=siteSheen(s)*mx_sheen_dir(nv,s.rough);
    return ao.w*mx_layer(fuzz*ambientAt(s.n),vec3f(1.0-fuzz),layer);
}
