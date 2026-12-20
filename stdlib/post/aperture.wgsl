// Equal-area rings with antipodal pairs. Inputs are a zero-based sample,
// count, pupil diameter in millimetres and a fraction of a pixel. Outputs
// are a shift of the entrance pupil in metres and a shift on the sensor
// in pixels. A central sample completes an odd count.
fn aperture_sample(index:u32,count:u32,diameter:f32,jitter:f32)->vec4f {
    let i=index/2u;
    if i>=count/2u {return vec4f(0.);}
    let r=.0005*diameter*sqrt(f32(2u*i+1u+count%2u)/f32(count));
    let angle=1.94161104*f32(i);
    let pixel=fract(.5+vec2f(.754877666,.569840296)*(f32(i)+.5))-.5;
    let side=select(1.,-1.,index%2u==1u);
    return side*vec4f(r*vec2f(cos(angle),sin(angle)),pixel*jitter);
}
