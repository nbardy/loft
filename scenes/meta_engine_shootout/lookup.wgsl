@group(1) @binding(0) var ShootDFG:texture_2d<f32>;
fn lookupDFG(nv:f32,rough:f32)->vec2f {
    let hi=vec2i(textureDimensions(ShootDFG))-1;
    let q=clamp(vec2f(nv,rough)*vec2f(hi+1)-.5,vec2f(0),vec2f(hi));
    let i=vec2i(q);let j=min(hi,i+1);let a=fract(q);
    return mix(mix(textureLoad(ShootDFG,i,0).xy,textureLoad(ShootDFG,vec2i(j.x,i.y),0).xy,a.x),
               mix(textureLoad(ShootDFG,vec2i(i.x,j.y),0).xy,textureLoad(ShootDFG,j,0).xy,a.x),a.y);
}
