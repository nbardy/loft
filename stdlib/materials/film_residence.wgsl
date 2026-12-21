// A unit patch can be wet, dry or bare. Continuous exchange replaces
// either kind with fresh material. Dry grains last three drying times.
fn film_step(before:vec2f,exchange:f32,seconds:f32,drying:f32)->vec2f {
    let r=1./drying;
    let loss=exchange+vec2f(r,r/3.);
    let wet=exchange/loss.x;
    let fixed_point=vec2f(wet,r*wet/loss.y);
    let response=exp(-seconds*loss);
    let offset=before-fixed_point;
    let tail=1.5*(response.y-response.x)*offset.x;
    return fixed_point+response*offset+vec2f(0,tail);
}
