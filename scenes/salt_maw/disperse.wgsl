// Exactly two groups of 128 per clod. Each shear has an inverse even
// at the seam. 73 and 192 are coprime, and 173 is odd, so every count
// from zero to the whole chamber is represented without replacing a row.
fn release_rank(i:u32)->u32 {
    let a=i%384u;
    let b=(i/384u+u32(15.+9.*sin(f32(a)*.11453723)+5.*cos(f32(a)*.17998708)))%128u;
    let x=(a+u32(21.+13.*sin(f32(b)*.14726216)+6.*cos(f32(b)*.3436117)))%384u;
    let block=(x>>4u)+24u*(b>>4u);
    let order=(73u*block+61u)%192u;
    let cell=(173u*((x&15u)+16u*(b&15u))+hash_u(block+1251u))&255u;
    return ((cell>>7u)*192u+order)*128u+(cell&127u);
}
fn split_age(i:u32,kind:f32,up:f32)->vec2f {
    if kind!=5. {return vec2f(0);}
    let k=hash_u(i+11723u);
    let tau=(.881+.238*rnd(k))*separation().y/9.81;
    let strength=.057+.837*rnd(k+1u);
    let b=tau*strength*(.55+.45*min(1.,16./max(.1,up)));
    return vec2f(b,tau);
}
