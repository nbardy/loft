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
    let origins=array<vec2f,4>(vec2f(3.628,-1.124),vec2f(3.957,-.631),
        vec2f(3.283,-6.47),vec2f(3.293,-3.551));
    let off=polar(2.39996323*f32(j)+.36*rand(k))*sqrt(.005+.046*rand(k+3u));
    // Move the two closest clumps up the slope. Only the tips of the
    // leaning canes emerge from the fern skirt beside the sand.
    let thicket=array<vec2f,4>(vec2f(4.595,-.523),vec2f(4.302,.138),
        vec2f(3.59,-6.683),vec2f(3.986,-3.255));
    let t=bend().x;
    let xz=origins[stand]+off+t*(thicket[stand]-origins[stand]);
    let base=horizontal(xz,on_bar(xz)-.061);
    let h=3.726+2.36*rand(k+4u);
    // Rhizomes spread laterally. Older outside culms bow over the
    // stream while the younger stems reach up through the middle.
    let rim=smoothstep(-.124,.194,-off.x);
    let lean=vec2f(-(.547+1.171*rand(k+5u)+1.138*rim),1.349*(rand(k+6u)-.5));
    let height=h*(1.-t*select(.236,.419,stand<2u));
    let arc=(lean+off*2.522)*(1.-t*select(.429,.581,stand<2u));
    let v=river_bamboo_vertex(i%BMB_VERTICES,k,base,arc,height,clock_s());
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
        vec2f(1.617,2.171),vec2f(1.536,.512),vec2f(1.573,-.196),vec2f(1.127,-1.776),
        vec2f(-.237,-.635),vec2f(-.48,-2.261),vec2f(-.821,-3.592),vec2f(-.149,-5.17),
        vec2f(.236,-6.137),vec2f(-1.871,-6.72),vec2f(-1.78,-8.104),vec2f(.471,-7.703),
        vec2f(-.211,-8.99),vec2f(-1.797,-9.637),vec2f(1.64,3.342));
    let turn=polar(2.39996323*f32(j)+.448*rand(k+1u));
    let xz=stands[id]+turn*vec2f(.326,.581)*sqrt(.069+.922*rand(k+7u));
    var r=streambed_site(xz);
    let depth=level()-r.pos.y;
    if depth<.171 {return empty_root();}
    let broad=(j%8u==1u || j%8u==6u || (rand(k+31u)>.72 && depth>.73));
    let size=(.612+.914*rand(k+13u))*select(1.,.794,broad);
    r.pos.w=min(.964*depth,size);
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
        let wave=Controls[8].y*ripple_surface(xz,.021,clock_s(),true);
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
    if family%7u==4u {
        centre=vec2f(1.66+1.184*rand(donor+17u),-4.116-1.631*rand(donor+31u));
    }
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

const FIRST_RIM=153600u;
const RIM_FANS=6386688u;
const STRAPS=276480u;
const FEATHERS=387072u;
fn rim_site(j:u32,k:u32)->Root {
    if Controls[0].w<1.5 || j>=66u {return empty_root();}
    let a=rand(k+39u);
    let b=rand(k+7u);
    var span=.363+.518*rand(k+11u);
    var r:Root;
    var family=0.;
    if j<14u || j>=62u {
        let id=120u+((j*3u+1u)%8u);
        let face=select(1u,0u,j%3u==2u || j>=62u);
        r=shelf_site(id,face,vec2f(.17+.61*a,.401+.547*b));
        span*=select(.647,.81,j>=62u);
    } else if j<30u || j>=42u {
        let n=select(j-14u,j-42u,j>=42u);
        let id=132u+(5u*n+2u)%12u;
        if n<12u {
            r=shelf_site(id,select(1u,0u,a>.47),vec2f(.152+.697*b,.36+.52*a));
        } else {
            let x=LIP.x+select(1.,-1.,n%2u==0u)*(.573+.484*a);
            let y=1.198+.571*f32(n-12u)+.341*b;
            r=cliff_site(183u,(vec2f(x,y)+vec2f(7.2,1.51))/vec2f(14.4,12.72));
        }
        span*=1.077;
        let room=abs(r.pos.x-LIP.x)-.301;
        span=min(span,1.192*room);
        if span<.164 {return empty_root();}
        family=f32(b>.76);
    } else {
        let p=vec2f(3.319+.763*a,-1.37+1.024*b);
        r=streambed_site(p);
        span=.533+.403*rand(k+101u);
        family=f32(j%6u!=0u);
    }
    if r.pos.y<level()-.136 || r.axis.y<-.46 {return empty_root();}
    r.pos.w=span;
    r.axis.w=family;
    return r;
}
fn rim_plant(i:u32)->BankVertex {
    if i>=FEATHERS {return short_fern(i-FEATHERS,FIRST_RIM+62u+(i-FEATHERS)/SHORT_CROWN);}
    let strap=i>=STRAPS;
    let j=select(i/9216u,30u+(i-STRAPS)/3456u,strap);
    let r=Sites[FIRST_RIM+j];
    if r.pos.w<=0. {return gone();}
    let key=tuft_key(FIRST_RIM+j);
    if strap {
        let v=epiphyte_vertex((i-STRAPS)%3456u,u32(r.axis.w),key,r.pos.xyz,r.axis.xyz,r.pos.w,clock_s());
        return point(v.p,v.n,v.uv,plant_code(u32(v.kind),v.age,v.tone));
    }
    let v=maidenhair_vertex(i%9216u,key,r.pos.xyz,r.axis.xyz,r.pos.w,clock_s());
    return point(v.p,v.n,v.uv,plant_code(u32(v.kind),v.age,v.tone));
}

// Three small groups hold station against the flow. A shared surge
// arrives first at the leader, then each lower rank. The fish correct
// laterally in their own time with an independent tailbeat.
const FISH_START=6870528u;
fn dace(i:u32)->BankVertex {
    if Controls[8].z<.5 || Controls[0].w<3.5 {return gone();}
    let j=i/DACE_VERTICES;
    let k=tuft_key(j+285321u);
    let group=j/9u;
    let rank=j%9u;
    let centres=array<vec2f,3>(vec2f(.431,-1.219),vec2f(.892,1.029),vec2f(-.581,-8.478));
    let positions=array<vec3f,9>(vec3f(-.119,.014,-.341),vec3f(.086,.101,-.268),
        vec3f(.18,-.084,-.19),vec3f(-.01,-.022,-.092),vec3f(-.157,.079,.033),
        vec3f(.241,.067,.071),vec3f(.127,-.078,.158),vec3f(-.074,.023,.239),
        vec3f(.042,.139,.317));
    let lane=positions[rank];
    let t=clock_s();
    let drift=1.674*t-2.313*lane.z+f32(group);
    let turn=1.37*t+rand(k+1u)*TURN;
    let xz=centres[group]+lane.xz+vec2f(.046*sin(drift)+.026*cos(turn),
        .073*cos(drift)+.044*sin(turn));
    let min_y=on_bar(xz)+.157;
    if min_y>level()-.134 {return gone();}
    let y=max(min_y,level()-.421+lane.y+.019*sin(turn+.37)+.021*cos(drift));
    let heading=normalize(vec3f(.251*cos(drift)-.164*sin(turn),.126*cos(turn+.37)-.121*sin(drift),-1.));
    let across=normalize(cross(UP,heading));
    let angle=(.119+.094*rand(k+6u))*sin(turn-.42);
    let side=across*cos(angle)+cross(heading,across)*sin(angle);
    let orientation=mat3x3f(side,cross(heading,side),heading);
    let phase=TURN*(rand(k+2u)+t*(3.04+.772*rand(k+3u)))-.61*cos(drift);
    let span=.089+.053*rand(k+5u);
    let v=river_dace_vertex(i%DACE_VERTICES,k,span,phase);
    let p=horizontal(xz,y)+orientation*v.p;
    return point(p,orientation*v.n,v.uv,plant_code(u32(v.kind)+1u,v.age,v.tone));
}
