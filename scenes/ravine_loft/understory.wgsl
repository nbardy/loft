// SPDX-License-Identifier: Apache-2.0
//@import "ravine_botany.wgsl"

// Load only. Each organ starts on a triangle or a station shared by both adjoining spans.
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
    let moss_site=i>=952u;
    if moss_site && j<5u { return shelf_site(i,h); }
    if (i<72u && j<14u) || (moss_site && j<12u) || j<3u {
        let id=array(0u,2u,3u,4u,5u,6u,7u,8u,10u,11u,12u,13u,9u,1u)[i%14u];
        let rock_id=select(id,3u,id==1u && !moss_site);
        let u=select(-.07+.36*h.x,.23+.35*h.x,rock_id>=9u);
        return support(5u+rock_id,vec2f(fract(u),.09+.28*h.y));
    }
    if j<6u || (moss_site && j<14u) { return support(4u,vec2f(.24+.65*h.x,.22*h.y)); }
    if j<8u || (moss_site && j==14u) { return cleft(h); }
    let z=-9.6+11.2*h.x;
    if j>=18u { return support(0u,bed_uv(vec2f(creek(z)+2.55+.77*h.y,z))); }
    return on_wall(1u+i%2u,-16.7+18.7*h.x,.70+5.86*h.y);
}

fn epiphyte_site(i:u32,h:vec4f) -> PlantInst {
    let family=select(select(0u,1u,i>=16u),2u,i>=28u);
    var s:Record;
    var span=.46+.39*h.w;
    if i<4u || (i>=16u && i<19u) {
        s=shelf_site(i,h);
        span=.21+.18*h.w;
    } else if family==2u {
        s=on_wall(1u+i%2u,-13.7+2.92*f32(i-28u),2.14+2.31*h.y);
        span=.96+.53*h.w;
    } else if i%3u==0u {
        s=support(4u,vec2f(.28+.56*h.x,.08+.13*h.y));
        span*=.72;
    } else {
        let host=array(4u,5u,6u,7u,8u,10u,11u,12u)[i%8u];
        let u=select(-.036+.22*h.x,.26+.19*h.x,host>=10u);
        s=support(5u+host,vec2f(fract(u),.12+.24*h.y));
    }
    let n=unit(s.n.xyz);
    return PlantInst(vec4f(s.p.xyz-.004*n,span),vec4f(0),vec4f(n,f32(family)));
}

fn place(i:u32) -> PlantInst {
    let k=hash_u(i+30491u); let h=unpack4x8unorm(k);
    if i<32u { return epiphyte_site(i,h); }
    var root:vec3f; var y=UP; var d=heading(RS_TAU*h.y);
    var offset=0u; var scale=.74+.51*h.w; var wind=0.;
    if i>=952u {
        // Four competing triangle sites per tuft. Prefer broken colony edges and silhouettes.
        var best=-1.;
        for(var j=0u;j<4u;j++) {
            let s=seat(i,unpack4x8unorm(hash_u(k+j))); let n=unit(s.n.xyz);
            let rim=1.-abs(dot(n,unit(vec3f(-.1,1.4,4.35)-s.p.xyz)));
            let score=s.p.w*(1.34-s.p.w)+.29*rim+.38*smoothstep(.05,.21,s.p.y);
            if score>best { best=score; root=s.p.xyz-.001*n; y=n; }
        }
        offset=select(RV_TUFT+45u*(k%6u),RV_FEATHER+68u*(k%6u),i>=1784u);
        scale=mix(.65,1.65,h.w)*select(1.,1.85,i%20u<5u);
    } else if i>=376u {
        let tip=(i-376u)%44u;
        root=segment(tip/2u,9u+5u*(tip%2u)+(k%4u)).n.xyz;
        wind=flex(tip/2u); offset=RV_SPRAY+25u*(k%12u);
        scale*=select(.78,1.,tip<18u)*(1.-.42*canopy_aperture(root));
        y=unit(UP-(1.72*h.z-.88)*d);
    } else if i>=216u {
        let j=i-216u; offset=RV_VINE+120u*(k%6u);
        if j<44u {
            root=branch_tip(j); wind=flex(j/2u);
            if j==8u || j==9u { scale*=1.16; }
        }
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
    } else {
        let near=i<40u || (i>=72u && i<78u);
        var s:Record;
        if near { s=shelf_site(i,h); }
        else if i<46u {
            // Six low sword fans at the dry edge of the sand, leaving the swash exposed.
            let z=-12.4+.58*f32(i-40u)+.30*(h.x-.5);
            s=support(0u,bed_uv(vec2f(creek(z)+2.67+.52*h.z,z))); scale*=.68;
        } else { s=seat(i,h); }
        let n=unit(s.n.xyz); root=s.p.xyz-.006*n;
        y=unit(UP+select(.35,.62,near)*n);
        offset=select(RV_NEAR+1872u*(k%3u),RV_MID+504u*(k%4u),i>=72u);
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

fn plant(pt:RsPoint,root:vec3f,axis:vec3f,organ:u32,key:u32,age:f32,wind:f32) -> FloraVertex {
    let tag=rs_pack_tag(organ,key,u32(round(255.*saturate(age))));
    let attr=vec4f(wind,.72+.28*smoothstep(0.,.6,pt.uv.y),0.,0.);
    return rs_pack(RsPoint(root+pt.p,pt.n,pt.uv),axis,tag,attr);
}

fn fern(q:u32,c:vec2f,mid:bool) -> FloraVertex {
    let count=select(312u,84u,mid);
    let j=q/count; let cell=q%count; let k=hash_u(j+170u*u32(mid));
    let age=(f32(j%6u)+rnd(k))/6.;
    let d=heading(2.53*(fract(.381966*f32(j)+.074*rnd(k))-.5));
    let len=(.68+.44*rnd(k+1u))*select(1.,.85,mid);
    let p=cf_sword_frond(d,cross(UP,d),len,age,k,cell,c,mid);
    let stem=cell<select(24u,12u,mid);
    let dry=!mid && j%6u==5u && j%5u!=0u;
    let organ=select(select(u32(mid),16u,dry),18u,stem);
    return plant(p,vec3f(0),d,organ,k,age,.51*length(p.p)/len);
}

fn vine(q:u32,c:vec2f) -> FloraVertex {
    let cell=q%120u; let k=hash_u(1940u+q/120u); let a=RS_TAU*rnd(k+2u);
    let j=1u+(max(cell,36u)-36u)/7u;
    let t=select(f32(j),f32(cell/3u)+c.y,cell<36u)/12.;
    let rope=vec3f(.24*(1.-exp(-8.*t))+.072*(sin(6.*t+a)-sin(a)),-2.15*t,.11*(cos(5.*t+a)-cos(a)));
    if cell<36u {
        let axis=unit(vec3f(1.92*exp(-8.*t)+.432*cos(6.*t+a),-2.15,-.55*sin(5.*t+a)));
        return plant(rs_tube(rope,axis,FORWARD,.008-.005*t,t,cell,c),vec3f(0),axis,19u,k,0.,.59*t);
    }
    let d=heading(a+(RS_PI+.41)*f32(j)); let b=cross(UP,d);
    let petiole=.048*d-.012*UP; let m=(cell-36u)%7u;
    if m<3u { return plant(rs_tube(c.y*petiole,petiole,b,.002,c.y,m,c),rope,d,18u,k,t,.59*t); }
    let uv=.5*(vec2f(vec2u((m-3u)%2u,(m-3u)/2u))+c);
    let l=.125+.13*rnd(k+j); let axis=unit(d-.63*UP);
    let blade=RsBlade(rope+petiole,rope+petiole+l*axis,b,cross(axis,b),l,.34*l);
    return plant(cf_salal_leaf(blade,k+j,uv,false),vec3f(0),axis,4u,k+j,t,.59*t);
}
fn spray(q:u32,c:vec2f) -> FloraVertex {
    let key=(8u<<24u)|(hash_u(q/25u+912u)&0xffffffu);
    let cell=q%25u;
    let p=rs_bough(FORWARD,cross(UP,FORWARD),.88,key,cell,c);
    return plant(p,vec3f(0),FORWARD,select(5u,18u,cell<9u),key,rnd(key),.15*length(p.p));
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
    let k=hash_u(q/64u+30013u);
    let z=-14.2+16.4*rnd(k);
    let root=floor_site(vec2f(creek(z)+1.57+1.19*rnd(k+1u),z));
    let d=heading(RS_TAU*rnd(k+2u));
    let wet=1.-smoothstep(.012,.27,root.y);
    let index=6u*(q%64u)+array(0u,1u,2u,5u)[rs_corner(c)];
    let a=washed_leaf_vertex(index,k,vec3f(root.x,0,root.z),UP,d,.069+.11*rnd(k+3u),wet);
    // Drape over the actual bed triangles, transporting their height gradient to the normal.
    let ground=bed_at(a.p.xz);
    let n=unit(a.n-a.n.y*vec3f(ground.y,0,ground.z));
    let p=RsPoint(a.p+UP*(ground.x+.0007),n,a.uv);
    return rs_pack(p,d,rs_pack_tag(22u,k,u32(round(255.*a.age))),vec4f(0,.87,a.tone,wet));
}

fn grow_pair(q:u32,c:vec2f) -> FloraVertex {
    if q<RV_LITTER { return limb(q,c); }
    if q<RV_NEAR { return litter(q-RV_LITTER,c); }
    if q<RV_MID { return fern(q-RV_NEAR,c,false); }
    if q<RV_VINE { return fern(q-RV_MID,c,true); }
    if q<RV_SPRAY { return vine(q-RV_VINE,c); }
    if q<RV_TUFT { return spray(q-RV_SPRAY,c); }
    if q<RV_FEATHER { return tuft(q-RV_TUFT,c,false); }
    return tuft(q-RV_FEATHER,c,true);
}
