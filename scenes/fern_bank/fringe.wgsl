// The four stands recede up the bank. Leave a gap at the arch so its
// silhouette and the reflected sand remain visible from the stream.
const FIRST_GRASS=153088u;
const FIRST_LITTER=153208u;
const BAMBOO=5409792u;
const REEDS=5686272u;
const LITTER=6239232u;

fn bamboo(i:u32)->BankVertex {
    if Controls[0].w<2.5 {return gone();}
    let j=i/BMB_VERTICES;
    let k=tuft_key(153892u+j);
    let stand=j/5u;
    let origins=array<vec2f,4>(vec2f(3.573,-1.184),vec2f(3.884,-.526),
        vec2f(2.78,-6.34),vec2f(-1.931,-4.58));
    let off=polar(2.39996323*f32(j)+.36*rand(k))*sqrt(.013+.141*rand(k+3u));
    let xz=origins[stand]+off;
    let base=horizontal(xz,on_bar(xz)-.061);
    let h=3.726+2.36*rand(k+4u);
    let lean=vec2f(select(-1.,1.,stand==3u)*(.294+.912*rand(k+5u)),1.073*(rand(k+6u)-.5));
    let v=river_bamboo_vertex(i%BMB_VERTICES,k,base,lean+off*1.237,h,clock_s());
    return point(v.p,v.n,v.uv,plant_code(u32(v.kind),v.age,v.tone));
}

fn streambed_site(xz:vec2f)->Root {
    let cell=floor_grid(xz);
    let uv=clamp(cell,vec2f(0.),vec2f(127.999,159.999));
    let key=677376u+6u*(u32(uv.x)+128u*u32(uv.y));
    return anchor(key,fract(uv));
}

fn reed_site(j:u32,k:u32)->Root {
    if Controls[0].w<1.5 {return empty_root();}
    let id=j/8u;
    let stands=array<vec2f,15>(
        vec2f(1.617,2.171),vec2f(1.536,.512),vec2f(1.693,-.296),vec2f(.981,-1.71),
        vec2f(-.086,-.795),vec2f(-.529,-2.385),vec2f(-.821,-3.592),vec2f(-.149,-5.17),
        vec2f(.236,-6.137),vec2f(-1.871,-6.72),vec2f(-1.78,-8.104),vec2f(.471,-7.703),
        vec2f(-.211,-8.99),vec2f(-1.797,-9.637),vec2f(1.64,3.342));
    let turn=polar(2.39996323*f32(j)+.448*rand(k+1u));
    let xz=stands[id]+turn*vec2f(.326,.581)*sqrt(.069+.922*rand(k+7u));
    var r=streambed_site(xz);
    let depth=level()-r.pos.y;
    if depth<.171 {return empty_root();}
    let broad=(j%8u==1u || j%8u==6u || (rand(k+31u)>.72 && depth>.73));
    let size=(.323+.647*rand(k+13u))*select(1.,1.16,broad);
    r.pos.w=min(.9*depth,size);
    r.axis.w=f32(broad);
    return r;
}
fn reeds(i:u32)->BankVertex {
    let index=FIRST_GRASS+i/ribbon_grass_vertices;
    let r=Sites[index];
    if r.pos.w<=0. {return gone();}
    let v=ribbon_grass_vertex(i%ribbon_grass_vertices,tuft_key(index),
        r.pos.xyz,r.axis.xyz,r.pos.w,clock_s(),r.axis.w>.5);
    return point(v.p,v.n,v.uv,plant_code(17u+u32(r.axis.w),v.age,v.tone));
}

// Debris collects at the toes of stones and along high-water contours.
// A few leaves follow recirculating eddies instead of the gravel bar.
fn litter_site(j:u32,k:u32)->Root {
    if j>=384u || Controls[0].w<3.5 {return empty_root();}
    let a=rand(k+63u);
    let b=rand(k+9u);
    let span=.049+.119*pow(rand(k+8u),1.38);
    if j<28u {
        let phase=a*TURN+clock_s()*(.169+.216*rand(k+2u));
        let z=.61-9.96*(f32(j)+b)/28.;
        let lateral=vec2f(.379,.453)*polar(phase);
        let xz=vec2f(.38+.83*cos(.309*z)+.63*(a-.5),z)+lateral;
        if on_bar(xz)>level()-.053 {return empty_root();}
        let wave=ripple_surface(xz,.021,clock_s(),true);
        let p=horizontal(xz,level()+wave.x+.0027);
        return Root(vec4f(p,span*.631),vec4f(normalize(horizontal(-wave.yz,1.)),1.));
    }
    if j<99u {
        let host=select(1u,2u+(j%8u),j>=56u);
        var r=rock_site(host,0u,vec2f(.014+.955*a,.079+.87*b));
        if r.axis.y<.513 || r.pos.y<level() {return empty_root();}
        r.pos=vec4f(r.pos.xyz+r.axis.xyz*(.002+.012*r.axis.w),span*.81);
        r.axis.w=0.;
        return r;
    }
    let family=(j-99u)/5u;
    let donor=tuft_key(154311u+family);
    let z=-4.51+4.093*rand(donor);
    var centre=vec2f(bar_line(z)+.129+1.683*pow(rand(donor+2u),.731),z);
    if family%3u==0u {centre=stone(10u+family%32u).centre.xz;}
    let xz=centre+polar(TURN*a)*(.036+.37*b);
    var r=streambed_site(xz);
    if r.pos.y<level()-.157 {return empty_root();}
    r.pos=vec4f(r.pos.xyz+r.axis.xyz*.0016,span);
    r.axis.w=f32(r.pos.y<level()+.082);
    return r;
}
fn litter(i:u32)->BankVertex {
    let j=i/WL_VERTICES;
    let index=FIRST_LITTER+j;
    let r=Sites[index];
    if r.pos.w<=0. {return gone();}
    let k=tuft_key(index);
    let yaw=TURN*rand(k+261u)+select(0.,.31*sin(clock_s()*.962+f32(j)),j<28u);
    let v=washed_leaf_vertex(i%WL_VERTICES,k,r.pos.xyz,r.axis.xyz,horizontal(polar(yaw),0.),r.pos.w,r.axis.w);
    return point(v.p,v.n,v.uv,plant_code(22u+u32(r.axis.w),v.age,v.tone));
}
