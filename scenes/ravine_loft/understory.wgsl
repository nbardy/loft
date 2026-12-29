// SPDX-License-Identifier: Apache-2.0
//@import "ravine_botany.wgsl"

// Load only. Each organ starts on a triangle or a station shared by both adjoining spans.
fn culm(i:u32, s:f32) -> RsBranchEnd {
    let k=hash_u(0x40bb0u+i);
    let z=-9.2+12.4*(f32(i)+.45*rnd(k))/18.;
    let wall=on_wall(2u,z,.9);
    let x=select(wall.p.x-.18-.55*rnd(k+1u),creek(z)+3.33,i==4u);
    let foot=floor_site(vec2f(x,z))-.06*UP;
    let h=select(5.5+3.3*rnd(k+2u),6.55,i==4u);
    let lean=vec3f(select(-1.05-1.30*rnd(k+3u),-1.12,i==4u),0.,-.85+1.6*rnd(k+4u));
    let a=RS_PI*s+f32(i);
    let p=foot+s*(h*UP+s*lean)+vec3f(.22*(sin(a)-sin(f32(i))),0,0);
    let axis=unit(h*UP+2.*s*lean+vec3f(.22*RS_PI*cos(a),0,0));
    let r=(.056-.038*s)*select(1.085,1.,fract(8.*s)>.25);
    return RsBranchEnd(p,axis,vec3f(0,0,1),r,32.*s);
}

fn bamboo(q:u32, c:vec2f) -> FloraVertex {
    let t=(f32((q%64u)/4u)+c.y)/16.;
    let a=culm(q/64u,t);
    let p=rs_limb(a,a,q%4u,c);
    return rs_pack(p,a.axis,rs_pack_tag(15u,q/64u,14u),vec4f(.52*t,.22,a.radius/2.5,0.));
}

const FORWARD = vec3f(1,0,0);
fn on_wall(id:u32,z:f32,y:f32) -> Record { return support(id,vec2f((z+19.)/25.4,(y+2.)/14.)); }
fn cleft(h:vec4f) -> Record {
    let x=LIP.x+select(-1.,1.,h.z>.5)*(.53+1.94*h.x);
    return support(3u,vec2f((x+6.)/12.,.54+.40*h.y));
}
// Two exposed shelves. Wrap the azimuth across the sphere seam before triangle lookup.
fn shelf_site(i:u32,h:vec4f) -> Record {
    let high=i%2u==0u;
    let u=select(-.065+.15*h.x,-.043+.19*h.x,high);
    let v=select(.14+.19*h.y,.275+.185*h.y,high);
    return support(select(5u,7u,high),vec2f(fract(u),v));
}
fn seat(i:u32,h:vec4f) -> Record {
    let j=i%20u;
    if i>=1712u && j<5u { return shelf_site(i,h); }
    if (i<64u && j<14u) || (i>=1712u && j<12u) || j<3u {
        let id=array(0u,2u,3u,4u,5u,6u,7u,8u,10u,11u,12u,13u,9u,1u)[i%14u];
        let rock_id=select(id,3u,id==1u && i<1712u);
        let u=select(-.07+.36*h.x,.23+.35*h.x,rock_id>=9u);
        return support(5u+rock_id,vec2f(fract(u),.09+.28*h.y));
    }
    if j<6u || (i>=1712u && j<14u) { return support(4u,vec2f(.24+.65*h.x,.22*h.y)); }
    if j<8u || (i>=1712u && j==14u) { return cleft(h); }
    let z=-9.6+11.2*h.x;
    if j>=18u { return support(0u,bed_uv(vec2f(creek(z)+2.55+.77*h.y,z))); }
    return on_wall(1u+i%2u,-16.7+18.7*h.x,.70+5.86*h.y);
}
fn place(i:u32) -> PlantInst {
    let k=hash_u(i+30491u); let h=unpack4x8unorm(k);
    var root:vec3f; var y=UP; var d=heading(RS_TAU*h.y);
    var offset=0u; var scale=.74+.51*h.w; var wind=0.;
    if i>=1712u {
        // Four competing triangle sites per tuft. Prefer broken colony edges and silhouettes.
        var best=-1.;
        for(var j=0u;j<4u;j++) {
            let s=seat(i,unpack4x8unorm(hash_u(k+j))); let n=unit(s.n.xyz);
            let rim=1.-abs(dot(n,unit(vec3f(-.1,1.4,4.35)-s.p.xyz)));
            let score=s.p.w*(1.34-s.p.w)+.29*rim+.38*smoothstep(.05,.21,s.p.y);
            if score>best { best=score; root=s.p.xyz-.001*n; y=n; }
        }
        offset=select(17764u+45u*(k%6u),18034u+68u*(k%6u),i>=3760u);
        scale=mix(.65,1.65,h.w)*select(1.,1.85,i%20u<5u);
    } else if i>=1392u {
        // Adjacent whorls get three sprays each. A second modulus on i repeats at only two heights.
        let stem=(i-1392u)%18u; let t=.3125+.0625*f32(((i-1392u)/54u+5u*stem)%12u);
        root=culm(stem,t).center; wind=.52*t;
        offset=17564u+25u*(k%8u); y=unit(UP-(.72*h.x-.17)*d);
    } else if i>=944u {
        let tip=(i-944u)%44u;
        root=segment(tip/2u,9u+5u*(tip%2u)+(k%4u)).n.xyz;
        wind=flex(tip/2u); offset=17264u+25u*(k%12u);
        scale*=select(.72,1.,tip<18u)*(1.-.85*canopy_aperture(root));
        y=unit(UP-(1.72*h.z-.88)*d);
    } else if i>=752u {
        let j=i-752u; offset=16544u+120u*(k%6u);
        if j<44u { root=branch_tip(j); wind=flex(j/2u); }
        else if j<70u { root=support(4u,vec2f(.43+.52*h.x,.11+.14*h.y)).p.xyz; scale*=.44; }
        else if j<104u { root=cleft(h).p.xyz; scale*=.68; }
        else if j<116u {
            let s=shelf_site(j,h);
            root=s.p.xyz; scale*=.22+.19*h.z;
            y=unit(UP-.42*vec3f(s.n.x,0,s.n.z));
        }
        else { root=on_wall(1u+j%2u,-16.+17.*h.x,2.6+4.7*h.y).p.xyz; }
        d=heading(select(0.,RS_PI,root.x>0.)+1.81*(h.w-.5));
        if j>=70u && j<104u { d=unit(vec3f(.58*d.x,0,1)); }
        scale=min(scale,max(.13,(root.y-select(.38,3.56,j<44u))/2.15));
    } else if i>=592u {
        let j=i-592u; let dry=(7u*j+12u)%20u<3u;
        offset=15824u+90u*select(k%6u,6u+k%2u,dry);
        if j<96u {
            let t=.5+.0625*f32(j/18u+u32(2.9*h.w));
            root=culm(j%18u,t).center; wind=.52*t;
        } else { root=on_wall(1u+j%2u,-15.9+16.*h.x,2.25+3.6*h.y).p.xyz; }
        d=heading(select(0.,RS_PI,root.x>0.)+2.72*(h.y-.5));
        if j==4u { d=heading(2.10); root=culm(4u,.75).center; scale=1.12; wind=.39; }
        scale=min(scale,max(.43,(abs(root.x+.17)+.23*root.y-.57)/1.65));
    } else {
        let near=i<12u || (i>=64u && i<72u) || (i>=320u && i<330u) || (i>=448u && i<456u);
        var s:Record;
        if near { s=shelf_site(i,h); }
        else if i<18u { // Stagger six full sword fans across the upper edge of the sand.
            let z=-12.4+.58*f32(i-12u)+.30*(h.x-.5);
            s=support(0u,bed_uv(vec2f(creek(z)+2.67+.52*h.z,z))); scale*=.68;
        } else { s=seat(i,h); }
        let n=unit(s.n.xyz); root=s.p.xyz-.006*n;
        y=unit(UP+select(.35,.62,near)*n);
        offset=select(9284u+1008u*(k%4u),13316u+216u*(k%6u),i>=64u);
        if i>=320u { offset=select(14612u+112u*(k%6u),15284u+90u*(k%6u),i>=448u); }
        if near {
            scale=select(.24,.39,i%2u==0u)*mix(.65,1.65,h.w); d=heading(2.42*h.z-1.21);
        } else {
            d=unit(select(FORWARD,-FORWARD,root.x>0.)+.52*vec3f(n.x,0,n.z)+vec3f(0,0,1.48*(h.z-.5)));
            if root.z < -16.5 { d=unit(vec3f(.63*d.x,0,1)); }
            if root.y<3.78 { scale=min(scale,max(.23,1.02*(abs(root.x+.19)-.52))); }
        }
    }
    return PlantInst(vec4f(root,scale),vec4f(rs_side(y,d),wind),vec4f(y,f32(offset)));
}

fn fern(q:u32,c:vec2f,kind:u32) -> FloraVertex {
    let count=select(select(168u,36u,kind==1u),16u,kind==2u);
    let j=q/count; let cell=q%count; let k=hash_u(j+170u*kind);
    let age=(f32(j%6u)+rnd(k))/6.;
    let d=heading(2.53*(fract(.381966*f32(j)+.074*rnd(k))-.5)); let b=cross(UP,d);
    let len=(.68+.44*rnd(k+1u))*select(1.,.85,kind==1u);
    if kind==2u {
        let uv=(vec2f(vec2u(cell%2u,cell/2u))+c)/vec2f(2,8);
        return plant(rs_nest(d,b,len,age,k,uv),vec3f(0),d,2u,k,age,.46*uv.y,len,.176*len);
    }
    let dry=j%6u==5u && j%5u!=0u; var p:RsPoint;
    if kind==0u { p=rs_frond(d,b,len,age,k,cell,c); }
    else { p=rs_mid_frond(d,b,len,age,k,cell,c); }
    let stem=cell<select(24u,12u,kind==1u);
    return plant(p,vec3f(0),d,select(select(1u,18u,stem),16u,dry),k,select(age,1./255.,stem),.51*length(p.p)/len,.15*len,.05*len);
}
fn taro(q:u32,c:vec2f) -> FloraVertex {
    let j=q/30u; let k=hash_u(630u+j); let cell=q%30u;
    let d=heading(.89*(f32(j%3u)-1.)+.36*(rnd(k)-.5)); let b=cross(UP,d);
    let stem=(.21+.38*rnd(k+3u))*UP+.128*d;
    if cell<6u {
        let t=.5*(f32(cell/3u)+c.y);
        return plant(rs_tube(t*stem,stem,b,.009-.004*t,t,cell,c),vec3f(0),unit(stem),18u,k,3./255.,.24*t,length(stem),.012);
    }
    let len=.39+.32*rnd(k+4u); let axis=unit(d+(.04+.64*rnd(k+2u))*UP);
    let uv=(vec2f(vec2u((cell-6u)%4u,(cell-6u)/4u))+c)/vec2f(4,6);
    return plant(rs_taro(axis,b,len,uv),stem,axis,3u,k,rnd(k),.24+.28*uv.y,len,.88*len);
}

fn palm_arc(v:vec3f,arch:vec3f,drop:f32,t:f32) -> vec3f {
    return t*v+arch*sin(RS_PI*t)-drop*t*t*UP;
}
fn palm(q:u32,c:vec2f) -> FloraVertex {
    let j=q/90u; let cell=q%90u; let dry=j>=6u; let k=hash_u(234u+j);
    let len=1.54+.41*rnd(k); let b=cross(UP,FORWARD);
    let v=len*select(1.,.58,dry)*FORWARD;
    let arch=len*((.12+.19*rnd(k+1u))*UP+.33*(rnd(k+2u)-.5)*b);
    let drop=len*select(.34+.33*rnd(k+3u),.87,dry);
    var p:RsPoint;
    if cell<30u {
        let t=(f32(cell/3u)+c.y)/10.; let axis=v+RS_PI*cos(t*RS_PI)*arch-2.*drop*t*UP;
        p=rs_tube(palm_arc(v,arch,drop,t),axis,b,len*(.008-.007*t),t,cell,c);
    } else {
        let m=(cell-30u)/2u; let h=hash_u(k+131u*m); let hand=rs_hand(m);
        let t=.067+.88*(f32(m/2u)+.43+.26*hand+.25*rnd(h))/15.;
        let lo=floor(10.*t)/10.;
        let start=mix(palm_arc(v,arch,drop,lo),palm_arc(v,arch,drop,lo+.1),fract(10.*t));
        let d=unit(hand*b+(.25+.54*t)*FORWARD-(.27+.48*rnd(h+1u)+select(0.,.46,dry))*UP);
        let wing=rs_across(UP,d);
        let l=len*(.28-.15*t)*(.84+.33*rnd(h+2u))*select(1.,.32,dry && rnd(h+3u)<.19);
        p=rs_fold(RsBlade(start,start+l*d,wing,cross(d,wing),l,.106*l),cell%2u,rs_corner(c));
    }
    let stem=cell<30u;
    return plant(p,vec3f(0),FORWARD,select(select(5u,18u,stem),16u,dry),k,select(.57,5./255.,stem),.23*length(p.p)/len,len,.05*len);
}
fn vine(q:u32,c:vec2f) -> FloraVertex {
    let cell=q%120u; let k=hash_u(1940u+q/120u); let a=RS_TAU*rnd(k+2u);
    let j=1u+(max(cell,36u)-36u)/7u;
    let t=select(f32(j),f32(cell/3u)+c.y,cell<36u)/12.;
    let rope=vec3f(.24*(1.-exp(-8.*t))+.072*(sin(6.*t+a)-sin(a)),-2.15*t,.11*(cos(5.*t+a)-cos(a)));
    if cell<36u {
        let axis=unit(vec3f(1.92*exp(-8.*t)+.432*cos(6.*t+a),-2.15,-.55*sin(5.*t+a)));
        return plant(rs_tube(rope,axis,FORWARD,.008-.005*t,t,cell,c),vec3f(0),axis,19u,k,0.,.59*t,.01,.005);
    }
    let d=heading(a+(RS_PI+.41)*f32(j)); let b=cross(UP,d);
    let petiole=.048*d-.012*UP; let m=(cell-36u)%7u;
    if m<3u { return plant(rs_tube(c.y*petiole,petiole,b,.002,c.y,m,c),rope,d,18u,k,7./255.,.59*t,.05,.004); }
    let uv=.5*(vec2f(vec2u((m-3u)%2u,(m-3u)/2u))+c);
    let l=.125+.13*rnd(k+j); let axis=unit(d-.63*UP);
    return plant(rs_taro(axis,b,l,uv),rope+petiole,axis,7u,k+j,t,.59*t,l,.88*l);
}
fn spray(q:u32,c:vec2f,bamboo_leaf:bool) -> FloraVertex {
    let k=select(8u,6u,bamboo_leaf); let key=(k<<24u)|(hash_u(q/25u+912u)&0xffffffu);
    let cell=q%25u; let len=select(.88,.54,bamboo_leaf);
    let p=rs_bough(FORWARD,cross(UP,FORWARD),len,key,cell,c);
    return plant(p,vec3f(0),FORWARD,select(k,18u,cell<9u),key,select(rnd(key),f32(k)/255.,cell<9u),.15*length(p.p),.36,select(.24,.045,bamboo_leaf));
}
fn tuft(q:u32,c:vec2f,feather:bool) -> FloraVertex {
    let count=select(9u,17u,feather); let k=hash_u(q/count+10023u); let d=heading(RS_TAU*rnd(k));
    let len=select(.018+.024*rnd(k+2u),.035+.046*rnd(k+2u),feather);
    var p:RsPoint;
    if feather { p=rs_shoot(UP,d,len,k,q%count,c); }
    else { p=rs_moss_leafy(UP,d,len,.54,k,q%count,c); }
    let tip=saturate(length(p.p)/len);
    return rs_pack(p,UP,rs_pack_tag(11u,k,0u),vec4f(.018*tip,.84,.71,tip));
}
fn litter(q:u32,c:vec2f) -> FloraVertex {
    let k=hash_u(q/8u+30013u); let z=-8.+10.*rnd(k);
    let root=floor_site(vec2f(creek(z)+1.54+1.48*rnd(k+1u),z));
    let d=heading(RS_TAU*rnd(k+2u)); let len=.075+.12*rnd(k+3u);
    let uv=(vec2f(vec2u(q%2u,q%8u/2u))+c)/vec2f(2,4);
    var p=rs_curled_leaf(UP,d,len,k,uv);
    p.p.y+=floor_site(root.xz+p.p.xz).y-root.y;
    return plant(p,root,d,16u,k,1.,0.,len,.64*len);
}

fn bloom(q:u32,c:vec2f) -> FloraVertex {
    let i=q/16u; let k=hash_u(i+117u); let group=i/4u; let cell=q%16u;
    let uv=vec2f(.12+.22*rnd(group),.14+.14*rnd(group+17u))+.024*heading(2.4*f32(i)).xz;
    let root=support(5u+group%5u,uv).p.xyz-.002*UP;
    let stem=(.065+.12*rnd(k))*UP+.048*heading(RS_TAU*rnd(k+1u));
    if cell<6u {
        let t=.5*(f32(cell/3u)+c.y);
        return plant(rs_tube(t*stem,stem,vec3f(1,0,0),.0016,t,cell,c),root,unit(stem),18u,k,7./255.,.16*t,.15,.003);
    }
    let d=heading(RS_TAU*(f32((cell-6u)/2u)/5.+rnd(k)));
    let len=.016+.019*rnd(k+4u);
    let petal=rs_fold(RsBlade(vec3f(0),len*(d+.45*UP),cross(UP,d),UP,len,.53*len),cell%2u,rs_corner(c));
    return plant(petal,root+stem,d,17u,k,0.,.16,len,len);
}

fn grow_pair(q:u32,c:vec2f) -> FloraVertex {
    if q<1584u { return limb(q,c); }
    if q<2736u { return bamboo(q-1584u,c); }
    if q<7236u { return crown(q-2736u,c); }
    if q<8516u { return litter(q-7236u,c); }
    if q<9284u { return bloom(q-8516u,c); }
    if q<13316u { return fern(q-9284u,c,0u); }
    if q<14612u { return fern(q-13316u,c,1u); }
    if q<15284u { return fern(q-14612u,c,2u); }
    if q<15824u { return taro(q-15284u,c); }
    if q<16544u { return palm(q-15824u,c); }
    if q<17264u { return vine(q-16544u,c); }
    if q<17564u { return spray(q-17264u,c,false); }
    if q<17764u { return spray(q-17564u,c,true); }
    if q<18034u { return tuft(q-17764u,c,false); }
    return tuft(q-18034u,c,true);
}
