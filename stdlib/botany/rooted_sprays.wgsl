//@import "../noise/value3.wgsl"
// Metres, +Y up. Corners 00,10,11,01 form 012 and 023. Only limb stations are world space.
struct FloraVertex { p:vec3f, tag:u32, normal_oct:u32, axis_oct:u32, uv16:u32, attr:u32 }
struct RsPoint { p:vec3f, n:vec3f, uv:vec2f }
struct RsBlade { root:vec3f, tip:vec3f, wing:vec3f, up:vec3f, len:f32, width:f32 }
struct RsBranchEnd { center:vec3f, axis:vec3f, seam:vec3f, radius:f32, arc:f32 }
struct RsBent { p:vec3f, n:vec3f, axis:vec3f }
const RS_Y = vec3f(0,1,0);
const RS_PI = 3.14159265;
const RS_TAU = 6.28318531;

fn rs_unit(v:vec3f) -> vec3f {
    let d=dot(v,v); return select(RS_Y,v*inverseSqrt(max(d,1e-12)),d>=1e-12);
}
fn rs_side(t:vec3f, hint:vec3f) -> vec3f {
    let a=abs(t); let yz=select(vec3f(0,0,1),RS_Y,a.y<=a.z);
    let least=select(yz,vec3f(1,0,0),a.x<=min(a.y,a.z));
    let b=select(hint,least,dot(t,hint)*dot(t,hint)>=.9604*dot(hint,hint));
    return rs_unit(b-t*dot(t,b));
}
fn rs_turn(side:vec3f,normal:vec3f,a:f32) -> vec3f { return side*cos(a)+normal*sin(a); }
fn rs_across(up:vec3f,d:vec3f) -> vec3f {
    let v=cross(up,d); return select(rs_side(d,up),rs_unit(v),dot(v,v)>=1e-12);
}
fn rs_hand(k:u32) -> f32 { return select(1.,-1.,(k&1u)!=0u); }
fn rs_corner(c:vec2f) -> u32 { return u32(select(c.x,3.-c.x,c.y>.5)); }
fn rs_oct_pack(n:vec3f) -> u32 {
    let q=n/max(1e-12,dot(abs(n),vec3f(1)));
    let fold=(1.-abs(q.yx))*select(vec2f(-1),vec2f(1),q.xy>=vec2f(0));
    return pack2x16snorm(select(q.xy,fold,q.z<0.));
}
fn rs_oct_unpack(packed:u32) -> vec3f {
    let q=unpack2x16snorm(packed); let z=1.-abs(q.x)-abs(q.y);
    return rs_unit(vec3f(q+max(0.,-z)*select(vec2f(1),vec2f(-1),q>=vec2f(0)),z));
}
fn rs_pack_tag(organ:u32,key16:u32,hi8:u32) -> u32 {
    return (organ&255u) | ((key16&65535u)<<8u) | (hi8<<24u);
}
fn rs_pack(pt:RsPoint,axis:vec3f,tag:u32,params:vec4f) -> FloraVertex {
    return FloraVertex(pt.p,tag,rs_oct_pack(pt.n),rs_oct_pack(axis),pack2x16unorm(pt.uv),pack4x8unorm(params));
}
fn rs_empty_vertex() -> FloraVertex { return FloraVertex(vec3f(0),0u,0u,0u,0u,0u); }
fn rs_bent(p:vec3f,n:vec3f,axis:vec3f,amplitude:f32,seconds:f32) -> RsBent {
    let k=vec3f(.73,.21,.43); let b=vec3f(.9,.12,.4); let phase=dot(k,p)-2.2*seconds;
    let a=.041*amplitude; let v=k*(a*cos(phase));
    return RsBent(p+b*(a*sin(phase)),rs_unit(n-v*(dot(b,n)/(1.+dot(v,b)))),rs_unit(axis+b*dot(v,axis)));
}

// Two patches MOWE and MEZO. Cross products sum incident triangle areas before normalization.
fn rs_fold(b:RsBlade,side:u32,corner:u32) -> RsPoint {
    let d=b.tip-b.root; let q=mix(b.root,b.tip,.48); let h=.10*b.len*b.up; let w=b.width*b.wing;
    let hand=rs_hand(side);
    if corner==0u { return RsPoint(q+h,rs_unit(cross(d,b.wing)),vec2f(.5,.48)); }
    if corner==2u { return RsPoint(q+hand*w,rs_unit(cross(d,w-hand*h)),vec2f(.5+.5*hand,.48)); }
    let tip=(corner==3u)!=(side==1u);
    let along=select(.48*d+h,.52*d-h,tip);
    return RsPoint(select(b.root,b.tip,tip),rs_unit(cross(along,b.wing)),vec2f(.5,f32(tip)));
}
fn rs_diamond(root:vec3f,tip:vec3f,wing:vec3f,up:vec3f,width:f32,lift:f32,corner:u32) -> RsPoint {
    let d=tip-root; let x=select(0.,2.-f32(corner),(corner&1u)!=0u);
    let s=select(.48,.5*f32(corner),x==0.); let b=width*wing+x*lift*up;
    return RsPoint(mix(root,tip,s)+x*b,rs_unit(cross(rs_unit(d),b)),vec2f(.5+.5*x,s));
}
fn rs_tube(p:vec3f,axis:vec3f,wing:vec3f,r:f32,t:f32,cell:u32,c:vec2f) -> RsPoint {
    let d=rs_unit(axis); let b=rs_side(d,wing); let u=(f32(cell%3u)+c.x)/3.;
    let n=rs_turn(b,cross(b,d),RS_TAU*fract(u));
    return RsPoint(p+r*n,n,vec2f(u,t));
}
fn rs_limb(a:RsBranchEnd,b:RsBranchEnd,face:u32,corner:vec2f) -> RsPoint {
    let t=rs_unit(a.axis); let d=rs_unit(b.axis); let v=cross(t,d); let old=rs_side(t,a.seam);
    let transported=old+cross(v,old)+cross(v,cross(v,old))/max(1e-8,1.+dot(t,d));
    // A stored Bishop seam takes precedence so adjacent spans share exactly the same station.
    var end=a;
    if corner.y>.5 { end=b; end.seam=select(transported,b.seam,dot(b.seam,b.seam)>1e-12); }
    let axis=rs_unit(end.axis); let seam=rs_side(axis,end.seam);
    let k=face+u32(corner.x); let n=rs_hand(k/2u)*select(seam,cross(seam,axis),(k&1u)!=0u);
    return RsPoint(end.center+end.radius*n,n,vec2f(.25*f32(k),end.arc/32.));
}
// Use six faces for primary boughs. Face zero supplies the same transported
// seam as rs_limb, including when only the starting station has a stored seam.
fn rs_limb_n(a:RsBranchEnd,b:RsBranchEnd,face:u32,sides:u32,corner:vec2f) -> RsPoint {
    if sides==4u { return rs_limb(a,b,face,corner); }
    let seam=rs_limb(a,b,0u,vec2f(0,corner.y));
    var station=a;
    if corner.y>.5 { station=b; }
    let u=(f32(face)+corner.x)/f32(max(3u,sides));
    let n=rs_turn(seam.n,cross(seam.n,rs_unit(station.axis)),RS_TAU*fract(u));
    return RsPoint(station.center+station.radius*n,n,vec2f(u,seam.uv.y));
}

// Rectangular grids keep a finite end section. Local rib foot is exactly the sampled support.
fn rs_litter_section(len:f32,seed:u32,x:f32,s:f32) -> vec2f {
    let wear=.88+.24*rnd(seed+select(2u,3u,x>0.));
    let w=max(min(.00035,.0048*len),.32*len*wear*pow(max(0.,sin(RS_PI*s)),.72));
    let roll=.18*x*sin(5.89*s+RS_TAU*rnd(seed))+(.09+.19*rnd(seed+1u))*x*x;
    return vec2f(w*x,len*(.032*pow(1.-s,5.)+.05*pow(s,6.))+w*roll);
}
fn rs_grid_pos(b:RsBlade,organ:u32,shape:vec2f,seed:u32,uv:vec2f) -> vec3f {
    let x=2.*uv.x-1.; let s=uv.y; let d=b.tip-b.root; let floor_w=min(.00035,.015*b.width);
    if organ==16u {
        let r=rs_litter_section(b.len,seed,x,s);
        return b.root+d*s+b.wing*r.x+b.up*r.y;
    }
    if organ==3u {
        let w=max(floor_w,b.width*(.53+.47*max(0.,sin(RS_PI*pow(s,.68))))*(1.-pow(s,1.7)));
        let rib=w*(.23*(1.-abs(x))-.12*x*x)-.23*(b.width*.53);
        return d*(s-.18*x*x*pow(1.-s,3.))+b.len*(.27*s-.55*s*s)*RS_Y+w*x*b.wing+rib*b.up;
    }
    let nest=organ==2u; let salal=organ==4u;
    let ex=select(select(vec2f(.83,.81),vec2f(.85,.86),salal),vec2f(.82,.65),nest);
    let rim=select(select(1.,1.+.085*sin(7.*RS_PI*s+RS_TAU*rnd(seed)),nest),
                   1.-.31*(.5+.5*cos(25.13274*s))*abs(x),organ==1u);
    let w=max(floor_w,b.width*rim*pow(max(0.,sin(RS_PI*pow(s,ex.x))),ex.y));
    let a=shape.y*(s-.2); let across=rs_turn(b.wing,b.up,a); let crown=rs_turn(b.up,-b.wing,a);
    let ridge=select(vec2f(.26,.19),vec2f(.18,.13),salal);
    let foot=ridge.x*floor_w*rs_turn(b.up,-b.wing,-.2*shape.y);
    var spine=d*s-b.len*shape.x*s*s*RS_Y;
    if nest { spine=d*((.22+.73*shape.x)*s)+b.len*((1.14-.32*shape.x)*s-(.28+.65*shape.x)*s*s)*RS_Y; }
    let camber=crown*(ridge.x*(1.-abs(x))-ridge.y*x*x);
    let notch=select(0.,.14*(1.-rim),organ==1u);
    return b.root+spine+(w*(x*across+camber)-foot)+select((.11*w*x*x+b.width*notch)*rs_unit(d),vec3f(0),salal);
}
fn rs_grid(b:RsBlade,organ:u32,shape:vec2f,seed:u32,uv:vec2f,rows:f32) -> RsPoint {
    // A half-blade chord averages away the local midrib camber. Keep taro's own spacing.
    let u=clamp(uv,vec2f(0),vec2f(1)); let dx=vec2f(select(.04,.25,organ==3u),0); let dy=vec2f(0,1./rows);
    let along=rs_grid_pos(b,organ,shape,seed,min(u+dy,vec2f(1)))-rs_grid_pos(b,organ,shape,seed,max(u-dy,vec2f(0)));
    let across=rs_grid_pos(b,organ,shape,seed,min(u+dx,vec2f(1)))-rs_grid_pos(b,organ,shape,seed,max(u-dx,vec2f(0)));
    let n=cross(rs_unit(along),rs_unit(across));
    return RsPoint(rs_grid_pos(b,organ,shape,seed,u),select(b.up,rs_unit(n),dot(n,n)>1e-12),u);
}
fn rs_nest(axis:vec3f,wing:vec3f,len:f32,age:f32,seed:u32,uv:vec2f) -> RsPoint {
    let d=rs_unit(axis); let b=rs_side(d,wing);
    return rs_grid(RsBlade(vec3f(0),len*d,b,cross(d,b),len,.088*len),2u,vec2f(age,1.12*(rnd(seed+1u)-.5)),seed,uv,8.);
}
fn rs_taro(axis:vec3f,wing:vec3f,len:f32,uv:vec2f) -> RsPoint {
    let d=rs_unit(axis); let b=rs_side(d,wing);
    return rs_grid(RsBlade(vec3f(0),len*d,b,cross(d,b),len,.44*len),3u,vec2f(0),0u,uv,6.);
}
fn rs_curled_leaf(up_n:vec3f,tangent:vec3f,len:f32,seed:u32,uv:vec2f) -> RsPoint {
    let n=rs_unit(up_n); let t=rs_side(n,tangent); var low=len;
    for(var i=0u;i<15u;i++) { low=min(low,rs_litter_section(len,seed,f32(i%3u)-1.,f32(i/3u)*.25).y); }
    let root=(.00045-low)*n;
    return rs_grid(RsBlade(root,root+len*t,cross(n,t),n,len,.32*len),16u,vec2f(0),seed,uv,4.);
}

fn rs_spine(d:vec3f,b:vec3f,len:f32,age:f32,seed:u32,t:f32) -> vec3f {
    let ds=t/8.; var theta=1.40-.72*age; var reach=vec2f(0);
    for(var i=0u;i<8u;i++) {
        let u=(f32(i)+.5)*ds; let turn=-(1.7+4.*age)*(1.-u)*(1.-u)*max(.35,cos(theta))*ds;
        let a=theta+.5*turn; reach+=ds*vec2f(cos(a),sin(a)); theta+=turn;
    }
    return len*(d*reach.x+cross(d,b)*reach.y+b*(.44*.17*(rnd(seed)-.5)*sin(RS_PI*t)));
}
fn rs_sword(axis:vec3f,wing:vec3f,len:f32,age:f32,seed:u32,cell:u32,c:vec2f,mid:bool) -> RsPoint {
    let d=rs_unit(axis); let b=rs_side(d,wing); let y=cross(d,b);
    let count=select(24u,12u,mid); let rows=f32(count/3u);
    if cell<count {
        let t=(f32(cell/3u)+c.y)/rows; let p=rs_spine(d,b,len,age,seed,t);
        let dir=rs_spine(d,b,len,age,seed,min(1.,t+1./rows))-rs_spine(d,b,len,age,seed,max(0.,t-1./rows));
        return rs_tube(p,dir,b,len*.0052*(1.-.72*t),t,cell,c);
    }
    let stride=select(6u,2u,mid); let k=(cell-count)/stride; let local=(cell-count)%stride;
    let h=hash_u(seed+131u*k); let hand=rs_hand(k);
    let t=.061+.87*(f32(k/2u)+.46+.31*hand+.25*rnd(h))/(.5*f32(count));
    let j=min(floor(rows*t),rows-1.); let a=rs_spine(d,b,len,age,seed,j/rows);
    let end=rs_spine(d,b,len,age,seed,(j+1.)/rows); let root=mix(a,end,rows*t-j);
    let stem=rs_unit(end-a); let side=rs_across(y,stem); let n=cross(stem,side);
    let rho=.28+.56*sin(3.4*t+6.*rnd(seed+582u));
    let dir=rs_unit(hand*rs_turn(side,n,rho)+(.46+.50*t)*stem+(.22*rnd(h+1u)-.14)*n);
    let w=rs_side(dir,cross(n,dir)+.78*(rnd(h+2u)-.5)*n); let up=cross(dir,w);
    let spread=pow(max(.0001,sin(RS_PI*pow(t,.72))),.58)*(1.-.32*t);
    let l=len*(.148+.061*rnd(seed+551u))*(.86+.25*rnd(h+3u))*spread;
    if mid { return rs_fold(RsBlade(root,root+l*(dir-.22*y),w,up,l,.21*l),local,rs_corner(c)); }
    let uv=(vec2f(f32(local%2u),f32(local/2u))+c)/vec2f(2,3);
    let leaf=RsBlade(root,root+l*dir,w,up,l,l*(.155+.052*rnd(h+4u)));
    return rs_grid(leaf,1u,vec2f(.16+.22*rnd(h+5u),1.4*(rnd(h+6u)-.5)),h,uv,3.);
}
fn rs_frond(axis:vec3f,wing:vec3f,len:f32,age:f32,seed:u32,cell:u32,corner:vec2f) -> RsPoint {
    return rs_sword(axis,wing,len,age,seed,cell,corner,false);
}
fn rs_mid_frond(axis:vec3f,wing:vec3f,len:f32,age:f32,seed:u32,cell:u32,corner:vec2f) -> RsPoint {
    return rs_sword(axis,wing,len,age,seed,cell,corner,true);
}

// A quadratic sampled at thirds differs from its chord by q*f*(1-f)/9.
fn rs_chord(v:vec3f,q:vec3f,t:f32) -> vec3f {
    let f=fract(3.*t); return v*t+q*(t*t+f*(1.-f)/9.);
}
fn rs_stalk(v:vec3f,q:vec3f,wing:vec3f,r:vec2f,cell:u32,c:vec2f) -> RsPoint {
    let t=(f32(cell/3u)+c.y)/3.;
    return rs_tube(t*(v+t*q),v+2.*t*q,wing,mix(r.x,r.y,t),t,cell,c);
}
fn rs_moss_leafy(up_n:vec3f,tangent:vec3f,len:f32,edge:f32,seed:u32,cell:u32,corner:vec2f) -> RsPoint {
    let y=rs_unit(up_n); let x=rs_side(y,tangent); let z=cross(x,y); let slope=y*y.y-RS_Y;
    let radial=rs_turn(x,z,RS_TAU*rnd(seed)+.391*rnd(seed+7u));
    let lean=y+radial*(.26+.56*rnd(seed+43u));
    // The one-span stem samples the downhill parabola only at 0 and 1. Seat the six leaves on that chord.
    let tip=len*(lean+.30*edge*select(radial,rs_unit(slope),dot(slope,slope)>1e-12));
    if cell<3u { return rs_tube(tip*corner.y,tip,x,len*mix(.031,.008,corner.y),corner.y,cell,corner); }
    let s=f32(cell-3u)/6.; let dir=rs_turn(x,z,RS_TAU*rnd(seed+59u)+2.39996323*f32(cell));
    let delta=len*(.44*lean+.98*dir)*(.47-.16*s); let w=cross(y,dir);
    return rs_diamond(s*tip,s*tip+delta,w,rs_unit(cross(delta,w)),.0013+.0016*rnd(seed+61u*cell),.07*length(delta),rs_corner(corner));
}
fn rs_shoot(up_n:vec3f,tangent:vec3f,len:f32,seed:u32,cell:u32,corner:vec2f) -> RsPoint {
    let n=rs_unit(up_n); let trail=rs_unit(rs_side(n,tangent)+.84*(n*n.y-RS_Y)); let u=cross(trail,n);
    let b=rnd(seed+2u)-.5; let c=rnd(seed+3u); let base=n*(.78+.44*c)+trail*(.43+.22*b);
    let fall=.24*trail+.42*b*u-(.36+.39*c)*n-.326*RS_Y;
    let j=max(9u,cell)-9u; let s=select(.16+.105*f32(j),(f32(cell/3u)+corner.y)/3.,cell<9u);
    let axis=rs_unit(base+2.*s*fall); let side=rs_side(axis,u);
    let lateral=rs_turn(side,cross(axis,side),2.519*b*s+.586*c+.28); let outward=cross(lateral,axis);
    if cell<9u { return rs_tube(len*s*(base+s*fall),axis,lateral,len*(.021-.011*s),s,cell,corner); }
    let salt=fract(135.273*rnd(seed+62u)+.61803*f32(j)); let along=rs_hand(j)*lateral;
    let span=len*(.241-.148*s+.069*sin(s*RS_PI))*(.81+.367*salt);
    let arch=along*(.796-.416*s)+axis*(.337+.494*s); let bend=outward*(.283-.414*salt)+axis*.378-along*.186;
    let rib=rs_unit(cross(arch,outward)); let t=.5*(corner.x+corner.y); let x=corner.x-corner.y;
    let offset=arch*t+bend*t*t+.836*abs(x)*(.128*x*rib+.069*outward);
    let normal=rs_unit(cross(rib,arch+2.*t*bend)+.539*x*rib);
    return RsPoint(rs_chord(len*base,len*fall,s)+span*offset,normal,vec2f(.5+.5*x,t));
}

fn rs_bough(axis:vec3f,wing:vec3f,len:f32,seed:u32,cell:u32,corner:vec2f) -> RsPoint {
    let d=rs_unit(axis); let b=rs_side(d,wing); let sag=-.17*len*RS_Y;
    if cell<9u { return rs_stalk(len*d,sag,b,vec2f(.011,.002),cell,corner); }
    let j=(cell-9u)/2u; let h=seed+2u+j; let s=.22+.104*f32(j); let root=rs_chord(len*d,sag,s);
    // Crown/rim use the raw placement key. For bamboo or redwood set the high seed byte to organ 6 or 10.
    let bamboo=(seed>>24u)==6u; let redwood=(seed>>24u)==10u;
    let side=rs_turn(b,cross(d,b),select(0.,.28*f32(j),redwood));
    let a=rs_unit(.56*d+rs_hand(j)*.84*side+(1.16*rnd(h)-.60)*RS_Y); let w=rs_across(RS_Y,a);
    let r=rnd(h+11000u); var l=.28+.20*r; var width=.31; var drop=.18;
    if bamboo { l=.18+.22*r; width=.075; drop=.32; }
    if redwood { l=(.12+.12*r)*(1.-.48*s); width=.088; }
    // The six raised crown tips reserve keys 4096+192*i+12*k (i=12..17, k=0..9).
    if seed>=4096u+192u*12u && seed<4096u+192u*18u {
        let slot=(seed-4096u)%192u;
        if slot%12u==0u && slot/12u<10u { l*=1.44; }
    }
    return rs_fold(RsBlade(root,root+l*(a-drop*RS_Y),w,cross(a,w),l,width*l),(cell-9u)%2u,rs_corner(corner));
}
fn rs_cedar_spine(d:vec3f,b:vec3f,len:f32,seed:u32,s:f32) -> vec3f {
    let wave=sin(RS_PI*s); let sweep=(rnd(seed)-.5)*.17*wave+.021*s*sin(6.*s+RS_TAU*rnd(seed+11u));
    return len*(s*d+b*sweep+cross(d,b)*((.13+.12*rnd(seed+9u))*wave-.34*s*s));
}
fn rs_cedar_spray(axis:vec3f,wing:vec3f,len:f32,seed:u32,cell:u32,corner:vec2f) -> RsPoint {
    let d=rs_unit(axis); let b=rs_side(d,wing); let y=cross(d,b);
    if cell<9u {
        let t=(f32(cell/3u)+corner.y)/3.; let p=rs_cedar_spine(d,b,len,seed,t);
        let v=rs_cedar_spine(d,b,len,seed,min(1.,t+1./3.))-rs_cedar_spine(d,b,len,seed,max(0.,t-1./3.));
        return rs_tube(p,v,b,.0072*len*(1.-.65*t),t,cell,corner);
    }
    let branch=2u+5u*((cell-9u)/7u); let part=(cell-9u)%7u;
    let t=.06+.087*f32(branch/2u)+.024*rnd(seed+branch); let i=floor(3.*t);
    let root=mix(rs_cedar_spine(d,b,len,seed,i/3.),rs_cedar_spine(d,b,len,seed,(i+1.)/3.),3.*t-i);
    let reach=(.16+.31*sin(RS_PI*pow(t,.76)))*(1.-.39*t)*(.85+.31*rnd(seed+7u*branch));
    let arm=len*(.87*rs_hand(branch)*reach*b-(.135+.17*rnd(seed+951u+branch))*y+.195*d);
    let side=rs_unit(cross(y,arm));
    if part==0u {
        let p=root+arm*corner.y+side*((corner.x-.5)*len*.017*(1.-.52*corner.y));
        return RsPoint(p,rs_unit(cross(arm,side)),corner);
    }
    let j=part-1u; let s=.10+.145*f32(j); let o=root+s*arm;
    let dir=rs_unit(.61*rs_unit(arm)-rs_hand(j)*side-.11*y); let w=rs_across(y,dir);
    let l=len*(.039+.063*(1.-s))*(.81+.35*rnd(seed+cell));
    return rs_diamond(o,o+l*(dir-.18*y),w,cross(dir,w),.15*l,.07*l,rs_corner(corner));
}
fn rs_salal_cane(axis:vec3f,wing:vec3f,len:f32,seed:u32,cell:u32,corner:vec2f) -> RsPoint {
    let v=len*rs_unit(axis); let arch=4.*(.10+.13*rnd(seed))*RS_Y;
    if cell<9u { return rs_stalk(v+arch,-arch,wing,len*vec2f(.011,.0032),cell,corner); }
    let j=(cell-9u)/4u; let k=seed+29u*(j+1u); let age=rnd(k+11u); let t=(f32(j)+.40)/7.1;
    let root=rs_chord(v+arch,-arch,t); let stem=rs_unit(v+(1.-2.*t)*arch);
    let d=rs_unit(.42*stem+rs_hand(j)*rs_side(stem,wing)+(.51-.95*age)*RS_Y);
    let side=rs_across(RS_Y,d); let w=rs_turn(side,cross(d,side),1.28*(rnd(k+1u)-.5));
    let l=(.062+.080*rnd(seed+1u))*(.67+.64*age); let local=(cell-9u)%4u;
    let uv=.5*(vec2f(f32(local%2u),f32(local/2u))+corner);
    return rs_grid(RsBlade(root,root+l*d,w,cross(d,w),l,.34*l),4u,vec2f(.22,0),k,uv,2.);
}

// Strand count follows basal girth. Only the metric slope and filter follow local taper.
fn rs_bark_fibers(u_wrap:f32,z_arc:f32,r_local:f32,r0_ref:f32,footprint_m:f32,key:u32) -> vec3f {
    let z=z_arc; let c=RS_TAU*max(1e-6,r_local); let c0=RS_TAU*max(1e-6,r0_ref);
    var g=vec2f(0); var fiber=.66;
    for(var i=0u;i<2u;i++) {
        let m=max(4.,round(c0/select(.036,.010,i==1u))); let phi=RS_TAU*rnd(key+17u*i);
        let a=2.1*z+phi; let b=6.7*z-phi; let drift=.006*sin(a)+.002*sin(b);
        let dq=m*(.0126*cos(a)+.0134*cos(b))/c0; let q=m*(fract(u_wrap)+drift/c0);
        let k=u32(floor(q)-m*floor(floor(q)/m));
        let center=.24+.40*rnd(key+31u*k+i); let w=.12+.09*rnd(key+47u*k+i);
        let x=(fract(q)-center)/w; let f=max(0.,1.-x*x); let df=-4.*x*f/w;
        let omega=4.1+6.*f32(i); let phase=omega*z+RS_TAU*rnd(key+59u*k+i);
        let t=clamp((sin(phase)+.7)/1.5,0.,1.); let e=.32+.68*t*t*(3.-2.*t);
        let de=.68*6.*t*(1.-t)*omega*cos(phase)/1.5;
        let keep=1.-smoothstep(.24,.50,footprint_m*m/c);
        g+=keep*select(.0026,.00062,i==1u)*vec2f(e*df*m/c,de*f*f+e*df*dq);
        if i==0u { fiber=mix(.66,e,keep); }
    }
    return vec3f(g,fiber);
}

// Value-only wet_habitat fields. Preserve its hashes and interpolation without importing the material stack.
fn rs_site_hash(p:vec3f,weather:bool) -> vec3f {
    if weather {
        var v=fract(p*vec3f(.1031,.1030,.0973)); v+=dot(v,v.yxz+33.33);
        return fract((v.xxy+v.yxx)*v.zyx);
    }
    var v=fract(p*vec3f(.1031,.11369,.13787)); v+=dot(v,v.yzx+19.19);
    return vec3f(fract((v.x+v.y)*v.z));
}
fn rs_field(p:vec3f,weather:bool) -> vec3f {
    let i=floor(p); let f=fract(p); let u=select(f*f*f*(f*(6.*f-15.)+10.),f*f*(3.-2.*f),weather);
    let x=vec3f(1,0,0); let y=RS_Y; let z=vec3f(0,0,1);
    let a=rs_site_hash(i,weather); let b=rs_site_hash(i+x,weather);
    let c=rs_site_hash(i+y,weather); let d=rs_site_hash(i+x+y,weather);
    let e=rs_site_hash(i+z,weather); let h=rs_site_hash(i+x+z,weather);
    let j=rs_site_hash(i+y+z,weather); let k=rs_site_hash(i+1.,weather);
    if weather { return mix(mix(mix(a,b,u.x),mix(c,d,u.x),u.y),mix(mix(e,h,u.x),mix(j,k,u.x),u.y),u.z); }
    return a+(b-a)*u.x+(c-a)*u.y+(e-a)*u.z+(a-b-c+d)*u.x*u.y+(a-c-e+j)*u.y*u.z
        +(a-b-e+h)*u.z*u.x+(-a+b+c-d+e-h-j+k)*u.x*u.y*u.z;
}
fn rs_moss_edge(p_rest:vec3f,n_geo:vec3f,h_mean_water:f32,sky_open:f32,moisture:f32,retention:f32) -> vec4f {
    let p=p_rest; let h=h_mean_water; let weather=rs_field(.55*p,true);
    let colony=rs_field(1.85*p+vec3f(.19,.37,.11),false).x; let fine=rs_field(6.4*p+vec3f(2.1,.8,3.3),false).x;
    let slope=smoothstep(.06,.58,rs_unit(n_geo).y+.24*(colony-.5)); let light=.60+.40*smoothstep(.05,.65,sky_open);
    let potential=clamp(moisture,0.,1.)*.74+.34*(weather.x-.5)+.38*(colony-.46)+.18*(fine-.5);
    let bed=smoothstep(.24,.48,potential*slope*light)*smoothstep(-.04,.20,h+.078*weather.y);
    let ridge=1.-abs(2.*rs_field(3.4*p+.14*(weather-.5),false).x-1.);
    let crown=clamp(bed*(.30+.70*clamp(1.-ridge*ridge,0.,1.))*(.42+.58*fine),0.,1.);
    let g=rs_field(4.1*p+vec3f(1.7,4.2,-.8),false).x;
    let eligible=smoothstep(.015,.14,h)*smoothstep(-.12,.18,n_geo.y+.24*(g-.5));
    let habitat=clamp(retention*eligible*smoothstep(.035,.94,bed+.22*(g-.5)),0.,1.);
    return vec4f(habitat,smoothstep(.025,.92,habitat)*(.78+.22*g),crown,g);
}
