// Split 2N ordered release events between two N-packet sectors. The
// first sector takes round(N*(u+b*u*(1-u))) by mass fraction u.
// |b| <= 1 ensures a count can advance by at most one per event.
// Always form the partner as the remainder, including at a half tie.
fn paired_departure(local:u32,count:u32,bias:f32,partner:bool)->u32 {
    let total=2u*count;
    var l=0u;
    var h=total;
    while h-l>1u {
        let j=(l+h)/2u;
        let delta=.5*clamp(bias,-1.,1.)*f32(j)*(1.-f32(j)/f32(total));
        let primary=u32(floor(.5*f32(j)+delta+.5));
        let rank=select(primary,j-primary,partner);
        if rank<=local {l=j;} else {h=j;}
    }
    return l;
}
