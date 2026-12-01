// For measured textures, store the scalar marginal's forward CDF in R and
// its inverse in G in one N-by-1 texture, sampled uniformly including both
// endpoints. Apply channel-wise in a decorrelated basis for colour textures.
fn tb_transfer(lut: texture_2d<f32>, x: f32) -> vec2f {
    let last = i32(textureDimensions(lut).x)-1;
    let q = clamp(x,0.,1.)*f32(last);
    let i = i32(q);
    return mix(textureLoad(lut,vec2i(i,0),0).xy,
               textureLoad(lut,vec2i(min(i+1,last),0),0).xy,fract(q));
}
fn histogram_blend(a: f32,b: f32,t: f32,lut: texture_2d<f32>) -> f32 {
    let rank = {{BLEND_RANK}}(tb_transfer(lut,a).x,tb_transfer(lut,b).x,t);
    return tb_transfer(lut,rank).y;
}
