{{APEX_BRDF}}
{{FIL_ENV}}
@group(1) @binding(1) var ShootFiltered:texture_2d<f32>;
@group(1) @binding(2) var ShootMist:texture_2d<f32>;
@group(1) @binding(3) var ShootGeom:texture_2d<f32>;
fn ambientVisibility(s:Surface,px:vec2i)->vec4f {
    let ao=textureLoad(ShootFiltered,px,0);
    return vec4f(normalize(mix(s.n,ao.xyz,.78)),ao.w);
}
fn directLobe(s:Surface,v:vec3f,l:vec3f,dfg:vec2f)->vec3f {return apexDirect(s,v,l,dfg);}
fn participatingAir(ro:vec3f,rd:vec3f,t:f32,pixel:vec2u)->vec4f {
    let full=vec2i(textureDimensions(ShootGeom));let halfSize=vec2i(textureDimensions(ShootMist));
    let center=(vec2f(pixel)+.5)*vec2f(halfSize)/vec2f(full)-.5;
    // Only distances inside the mist bank affect the integral. Rays ending
    // behind it can share samples even when they hit different backdrop depths.
    let bounds=sphereRange(ro,rd,LIGHT_POS,vec3f(2.5));
    if bounds.y<=max(bounds.x,0.0) || t<bounds.x {return vec4f(0,0,0,1);}
    let depth=min(bounds.y,t);
    var sum=vec4f(0);var weight=0.0;
    for(var y=-2;y<=2;y++){for(var x=-2;x<=2;x++){
        let tap=clamp(vec2i(round(center))+vec2i(x,y),vec2i(0),halfSize-1);
        let q=min(vec2i((vec2f(tap)+.5)/vec2f(halfSize)*vec2f(full)),full-1);
        let z=textureLoad(ShootGeom,q,0).w;
        let delta=vec2f(tap)-center;
        let w=exp(-.35*dot(delta,delta)-18.0*abs(depth-min(bounds.y,select(z,FAR_T,z==0.0))));
        sum+=w*textureLoad(ShootMist,tap,0);weight+=w;
    }}
    if weight<.00001 {return textureLoad(ShootMist,clamp(vec2i(round(center)),vec2i(0),halfSize-1),0);}
    return sum/weight;
}
