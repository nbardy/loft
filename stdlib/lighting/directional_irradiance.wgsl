// Equal-area samples on the sphere. Each of 24 sectors contains a symmetric
// pair. Permutations and signs give zero odd moments, E[x²]=1/3, E[x⁴]=1/5
// and E[x²y²]=1/15. This integrates products of the nine SH bases exactly.
fn sector_direction(k:u32,side:f32)->vec3f {
    let b=mix(.474897731,.185,side);
    let d=vec3f(.860376165,b,.659897731-b);
    let octant=k/3u;
    let signs=select(vec3f(1),vec3f(-1),(vec3u(octant)&vec3u(1,4,2))!=vec3u(0));
    return signs*select(select(d,d.zxy,k%3u==1u),d.yzx,k%3u==2u);
}

// Polynomial form of real L2 spherical harmonics. Each RGB coefficient
// already includes the Lambert kernel divided by pi. Over a uniform sphere
// this is the mean of L(w) [1 + 2t + 15/8 (t² - 1/3)], t=dot(n,w).
struct DiffuseSH {
    mean:vec3f, x:vec3f, y:vec3f, z:vec3f,
    xx:vec3f, yy:vec3f, xy:vec3f, yz:vec3f, zx:vec3f
}
fn project_irradiance(sh:ptr<function,DiffuseSH>,w:vec3f,weighted:vec3f) {
    (*sh).mean+=weighted;
    (*sh).x+=2.*w.x*weighted;
    (*sh).y+=2.*w.y*weighted;
    (*sh).z+=2.*w.z*weighted;
    let q=1.875*weighted;
    (*sh).xx+=(w.x*w.x-w.z*w.z)*q;
    (*sh).yy+=(w.y*w.y-w.z*w.z)*q;
    (*sh).xy+=2.*w.x*w.y*q;
    (*sh).yz+=2.*w.y*w.z*q;
    (*sh).zx+=2.*w.z*w.x*q;
}
fn diffuse_irradiance(sh:DiffuseSH,n:vec3f)->vec3f {
    let linear=sh.x*n.x+sh.y*n.y+sh.z*n.z;
    let square=sh.xx*(n.x*n.x-1./3.)+sh.yy*(n.y*n.y-1./3.);
    let cross_terms=sh.xy*n.x*n.y+sh.yz*n.y*n.z+sh.zx*n.z*n.x;
    // Negative sidelobes are possible at a narrow opening. Clamp only
    // after interpolation so opposing signed moments can still cancel.
    return max(vec3f(0),sh.mean+linear+square+cross_terms);
}

// RGB9E5, with a shared exponent chosen after rounding the largest mantissa.
fn pack_radiance(rgb:vec3f)->u32 {
    let c=clamp(rgb,vec3f(0),vec3f(65408));
    let peak=max(c.x,max(c.y,c.z));
    var e=floor(log2(max(peak,1./65536.)))+16.;
    if round(peak*exp2(24.-e))>=512. {e+=1.;}
    let m=vec3u(round(c*exp2(24.-e)));
    return m.x|(m.y<<9u)|(m.z<<18u)|(u32(e)<<27u);
}
fn unpack_radiance(bits:u32)->vec3f {
    let m=(vec3u(bits)>>vec3u(0,9,18))&vec3u(511);
    return vec3f(m)*exp2(f32(bits>>27u)-24.);
}
