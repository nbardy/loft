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

// One grain film on a patch passing through a surface. Negative gap
// wets the patch. Split a linear crossing before applying either rate.
// Reversing the two legs changes the answer even for equal durations.
fn contact_film(before:f32,gap:vec2f,seconds:f32,load_s:f32,release_s:f32)->f32 {
    let enters=gap.x>0.;
    let crosses=enters!=(gap.y>0.);
    let first=select(seconds,seconds*gap.x/select(1.,gap.x-gap.y,crosses),crosses);
    let immersed=select(first,seconds-first,enters);
    let clear=seconds-immersed;
    let deposit=exp(-immersed/load_s);
    let dry=exp(-clear/release_s);
    return saturate(before*deposit*dry+(1.-deposit)*select(dry,1.,enters));
}
