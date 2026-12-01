fn stand(i:u32)->vec4f {return Roots[i];}
struct Vertex { p:vec3f,n:vec3f,uv:vec2f,tag:f32 }
fn vertex(p:vec3f,n:vec3f,uv:vec2f,m:u32,id:u32)->Vertex { return Vertex(p,safeunit(n),uv,tag(m,id)); }
fn patch_uv(i:u32,nu:u32,nv:u32,c:vec2f)->vec2f { return (vec2f(f32(i%nu),f32((i/nu)%nv))+c)/vec2f(f32(nu),f32(nv)); }
fn circle(a:f32)->vec2f { return vec2f(cos(a),sin(a)); }
fn rock_point(id:u32,uv:vec2f)->vec3f {
    let r=rock_shape(id);let a=uv.x*TURN;let lat=mix(-1.565,1.565,clamp(uv.y,0,1));
    let cs=cos(lat);let n=vec3f(cs*cos(a),sin(lat),cs*sin(a));
    let aspect=vec3f(1.16+.47*rnd(id),.66+.21*rnd(id+14u),.83+.33*rnd(id+35u));
    let irr=1+.15*sin(3*a+f32(id))*cs*cs+.10*sin(2*lat+a*2)*cs;
    var p=r.xyz+sign(n)*pow(abs(n),vec3f(.78))*r.w*aspect*irr;
    p+=n*((grain3(p*3.8+.47*f32(id))-.5)*.14*r.w);
    let cover=smoothstep(0,.075,colonization(uv,p,id,Habitat[eco_index(r.xz)]));
    return p+n*(.10*cover*cover*(.7+.6*grain3(p*5.8)));
}
fn boulder(id:u32,uv:vec2f)->Vertex {
    let du=rock_point(id,uv+vec2f(.001,0))-rock_point(id,uv-vec2f(.001,0));
    let dv=rock_point(id,uv+vec2f(0,.001))-rock_point(id,uv-vec2f(0,.001));
    return vertex(rock_point(id,uv),cross(dv,du),uv,STONE,id);
}
fn trunk_axis(id:u32,t:f32)->vec3f {
    let root=stand(id); let height=select(3.0+3.4*rnd(id+780u),9+9*rnd(id+331u),cedar_species(id));
    let bend=(vec2f(rnd(id+44u),rnd(id+88u))-0.5)*2*t*t;
    return root.xyz+vec3f(bend.x,height*t,bend.y);
}
fn trunk(id:u32,uv:vec2f)->Vertex {
    let root=stand(id); let a=TURN*uv.x; let t=uv.y; let dir=circle(a);
    let ridge=sin(a*7+f32(id)+0.35*sin(t*14));
    let foot=pow(1-t,12.0)*(0.5+0.49*sin(5*a+f32(id)));
    let radius=root.w*(1-0.84*t)*(1+0.09*ridge+foot);
    var p=trunk_axis(id,t)+vec3f(dir.x,0,dir.y)*radius;
    return vertex(p,vec3f(dir.x,0.05,dir.y),uv,select(BARK,CEDAR,cedar_species(id)),id);
}
fn snag(uv:vec2f,inner:bool)->Vertex {
    let a=TURN*uv.x;let step_value=floor(uv.x*48+.5)%48;let root=stand(0u);
    let split=floor((.52*cos(a-.6)+.24*cos(3*a+.4)+.18*sin(5*a))*5)*.16;
    // One split opens down the camera-facing grain and exposes the inner shell.
    let broken=smoothstep(.25,.90,cos(a-1.04))*(.72+.24*cos(3*a+.3));
    let ledge=2.22+split+.09*sin(2*a)+.08*rnd(u32(step_value)/2u)-broken;
    let row=uv.y*12;let t=min(row/8,1.0);
    let buttress=pow(1-t,5)*(.14+.41*pow(.5+.5*cos(5*a+.8),3));
    var r=.42-.065*t+buttress+.034*cos(7*a+.3*t);
    var y=ledge*t;
    if row>8 {let s=min((row-8)/1.35,1.0);r-=.13*s+.13*max(0.0,(row-9.35)/2.65);y=ledge-.075*s-max(0.0,(row-9.35)/2.65)*1.05;}
    let dir=vec3f(cos(a),0,sin(a));
    let n=select(dir+vec3f(0,buttress,0),-dir+vec3f(0,select(.17,2.8,row<9.5),0),inner);
    return vertex(root.xyz+dir*r+vec3f(.09*t,y,.03*t),n,uv,select(CEDAR,HEART,inner),0u);
}
fn limb(id:u32,t:f32)->vec4f {
    let tree=id/7u; let k=id%7u; let h=rnd(id+913u);
    let level=0.11+0.071*f32(k)+0.075*h;
    let base=select(trunk_axis(tree,level),stand(0u).xyz+vec3f(0,.8+.12*f32(k),0),tree==0u); let a=f32(k)*2.39996+6*rnd(tree);
    let len=(1.3+2.0*rnd(id+71u))*select(1.0,.12,tree==0u);
    let reach=circle(a+0.21*t)*len*t;
    var p=base+vec3f(reach.x,len*(0.28*t+0.26*t*t)-0.25*sin(PI*t),reach.y);
    if tree==1u && k==0u {
        p=trunk_axis(1u,0.19)+vec3f(-3.85*t,0.12*sin(PI*t)+1.02*t*t,-0.47*t);
    }
    // A low vine-maple bough leans into the strip of sky above the creek.
    if tree==4u {
        let h=.18+.084*f32(k);let root=trunk_axis(tree,h);let angle=-.95+.39*f32(k);
        let arm=(.96+1.1*rnd(id+91u))*t;
        p=root+vec3f(cos(angle)*arm,.15*sin(PI*t)+.27*t*t,sin(angle)*arm);
    }
    return vec4f(p,stand(tree).w*(0.11+0.21*(1-level))*(1-0.95*t));
}
fn tube_vertex(a:vec3f,b:vec3f,r:f32,uv:vec2f,m:u32,id:u32)->Vertex {
    let ax=safeunit(b); let reference_axis=select(vec3f(0,1,0),vec3f(0,0,1),abs(ax.y)>0.85);
    let x=safeunit(cross(ax,reference_axis)); let y=cross(ax,x); let d=circle(TURN*uv.x);
    let n=x*d.x+y*d.y; return vertex(a+r*n,n,uv,m,id);
}
fn branch(id:u32,uv:vec2f)->Vertex {
    let s=limb(id,uv.y);
    return tube_vertex(s.xyz,limb(id,uv.y+0.01).xyz-s.xyz,s.w,uv,select(BARK,CEDAR,cedar_species(id/7u)),id/7u);
}
fn twig(id:u32,uv:vec2f)->Vertex {
    let branch_id=id/8u; let k=id%8u; let t=0.28+0.69*f32(k)/7.0;
    let root=limb(branch_id,t).xyz;
    let ax=safeunit(limb(branch_id,t+0.01).xyz-root);
    let side=safeunit(cross(ax,vec3f(0,1,0)))*select(1.0,-1.0,(k&1u)==0u);
    let dir=safeunit(ax*0.48+side*0.92+vec3f(0,0.16+0.37*rnd(id+2u),0));
    let maple=branch_id/7u==4u;
    let span=select(.65+.82*rnd(id+45u),.43+.26*rnd(id+45u),maple);
    let width=select(.25+.35*rnd(id+3u),.18+.12*rnd(id+3u),maple);
    let across=safeunit(cross(dir,vec3f(0.12,1,0.13)));
    if branch_id<7u {return vertex(root,ax,uv,FAN,id);}
    let cedar=cedar_species(branch_id/7u);
    let drop=select(select(.12,.24+.12*rnd(id+7u),maple),.54+.26*rnd(id+41u),cedar);
    let tilt=select(.55*(rnd(id+35u)-.5)+.31*uv.y,.86*(rnd(id+8u)-.5),maple);
    let cross_axis=normalize(across+vec3f(0,tilt,0));
    let p=root+dir*span*uv.y+cross_axis*(2*uv.x-1)*width-vec3f(0,drop*uv.y*uv.y,0);
    return vertex(p,cross(cross_axis,dir*span-vec3f(0,2*drop*uv.y,0)),uv,select(SPRAY,FAN,cedar),id);
}
fn fern_root(id:u32)->vec4f {
    if id==4u {
        // A small colony is rooted in the wet joint, within reach of the wick.
        return vec4f(SHRINE.x-.202,shrine_floor()+.637,SHRINE.z+.198,.212);
    }
    if id<4u {
        let r=rock_shape(array<u32,4>(2,1,3,0)[id]);
        return vec4f(r.x+r.w*select(.22,-.49,id==3u),r.y+r.w*(0.66+0.21*rnd(array<u32,4>(2,1,3,0)[id]+14u))+0.047,r.z,r.w*select(1.12,2.08,id==2u));
    }
    let z=mix(3.65,-13.0,rnd(id*71u+7u)); let bank=select(-1.0,1.0,(id&1u)==0u);
    let x=creek(z)+bank*(1.85+3.75*rnd(id*41u+3u));
    return vec4f(x,terrain(vec2f(x,z))-0.012,z,0.38+0.65*rnd(id+66u));
}
fn fern(id:u32,uv:vec2f)->Vertex {
    let root=fern_root(id/12u); let k=id%12u;
    let a=f32(k)*2.399963+TURN*rnd(id/12u+17u);
    let dir=circle(a); let span=root.w*(.93+.57*rnd(id+99u));
    // Integrate the cantilever moment from the free tip (zero curvature).
    // Constant projected load per element in the preceding tangent frame.
    let age=frond_age(id);let elev=1.40-.72*age;let load=1.7+4.0*age;
    var theta=elev; var travel=vec2f(0); let ds=uv.y/8;
    for(var kx=0;kx<8;kx++){
        let s=(f32(kx)+0.5)*ds;
        let bend=-load*(1-s)*(1-s)*max(0.35,cos(theta));
        travel+=ds*circle(theta+0.5*bend*ds); theta+=bend*ds;
    }
    let width=span*(.117+.052*rnd(id+52u)); let xx=uv.x*2-1;
    let along=vec3f(dir.x*cos(theta),sin(theta),dir.y*cos(theta));
    let level=vec3f(-dir.y,0,dir.x);
    let top=-cross(along,level);
    let twist=(.28+.68*rnd(id+311u))*sin(3.4*uv.y+4*rnd(id+582u))+.34*(age-.45);
    let across=level*cos(twist)+top*sin(twist);let normal=top*cos(twist)-level*sin(twist);
    let cup=.36+.24*sin(2.9*uv.y+f32(id));let bend=width*cup*xx*xx;
    let p=root.xyz+span*vec3f(dir.x*travel.x,travel.y,dir.y*travel.x)+across*(width*xx);
    return vertex(p+normal*bend+along*(.032*span*xx*xx),normal-across*(2*cup*xx),uv,FERN,id);
}
// Each foreground pinna attaches to an alternating node on the actual bent
// rachis. Two half-blades meet at a physical fold, with separate tip pitch.
fn pinna(index:u32,uv:vec2f)->Vertex {
    let frond=index/28u;let rank=(index%28u)/2u;let hand=select(-1.,1.,(index&1u)==0u);
    let t=.072+(f32(rank)+select(0.,.41,hand>0)+.21*rnd(index+750u))*.063;
    let root=fern(frond,vec2f(.5,t));let next=fern(frond,vec2f(.5,t+.015));
    let stalk=safeunit(next.p-root.p);let outward=hand*safeunit(cross(root.n,stalk));
    let span=fern_root(frond/12u).w*(.93+.57*rnd(frond+99u));
    let length_m=span*(.13+.052*rnd(frond+52u))*pow(sin(PI*t),.58)*(.86+.29*rnd(index+19u));
    let direction=normalize(outward+stalk*(.31+.45*t)+root.n*(.31*(rnd(index+22u)-.5)));
    let blade_axis=normalize(cross(direction,root.n))*hand;
    let across=normalize(blade_axis+root.n*(.84*(rnd(index+31u)-.5)+(.4+.6*rnd(index))*uv.y));
    let normal=normalize(cross(across,direction))*hand;
    let u=2*uv.x-1;let width=length_m*(.128+.041*rnd(index+66u));let cup=.43;
    let tip=(.10+.31*rnd(index+929u))*uv.y*uv.y;
    let point=root.p+length_m*(uv.y*direction-tip*root.n)+width*(u*across+cup*u*u*normal);
    return vertex(point,normal-2*cup*u*across+direction*tip,uv,FERN,1000u+index);
}
fn curtain(id:u32,uv:vec2f)->Vertex {
    let branch_id=select(id/4u,(id-2688u)%7u+7u,id>=2688u);
    let base=limb(branch_id,0.13+0.81*rnd(id+93u)); let g=rnd(id+603u);
    let support=select(.40,1.0,cedar_species(branch_id/7u));
    let len=support*(.29+1.11*g)*select(1.0,1.28,branch_id==7u);
    let side=circle(TURN*rnd(id+13u)); let t=uv.y;
    let d=side*(0.045*sin(t*3+g*5)*t+support*.24*(uv.x*2-1)*(.6+g));
    return vertex(base.xyz+vec3f(d.x,-t*len,d.y),vec3f(-side.y,0,side.x),uv,BEARD,id);
}
fn shrine(piece:u32,uv:vec2f)->Vertex {
    let y0=shrine_floor();
    let root=vec3f(SHRINE.x,y0,SHRINE.z);
    let a=TURN*uv.x+0.3927; let dir=circle(a); let t=uv.y;
    // Beveled stone pedestal, concave eaves, mortised posts, firebox and jewel.
    let profile=array<vec2f,17>(vec2f(0,0.43),vec2f(0.08,0.46),vec2f(0.16,0.32),vec2f(0.22,0.24),
        vec2f(0.47,0.19),vec2f(0.54,0.32),vec2f(0.59,0.34),vec2f(0.64,0.30),
        vec2f(1.0,0.32),vec2f(1.04,0.34),vec2f(1.075,0.53),vec2f(1.14,0.55),
        vec2f(1.19,0.39),vec2f(1.32,0.20),vec2f(1.34,0.10),vec2f(1.42,0.15),vec2f(1.57,0.013));
    if piece<16u && piece!=7u {
        let lo=profile[piece]; let hi=profile[piece+1u]; let pr=mix(lo,hi,t);
        let radial=vec3f(dir.x,0,dir.y); let chip=(.008+.019*smoothstep(.56,.81,noise(dir*12+pr.x*4)))*(noise(dir*23+pr.x*6)-.5);
        let eave=select(0.0,0.042*cos(a*4)*smoothstep(0.28,0.52,pr.y),piece>=9u&&piece<14u);
        return vertex(root+radial*(pr.y+chip)+vec3f(0,pr.x+eave,0),radial*(hi.x-lo.x)+vec3f(0,lo.y-hi.y,0),uv,CARVED,piece);
    }
    if piece==7u { // Wick and aged bronze oil cup support the flame.
        let rr=mix(0.080,0.037,t);
        return vertex(root+vec3f(dir.x*rr-.032,.636+.052*t,dir.y*rr+.062),vec3f(dir.x,0.5,dir.y),uv,BRONZE,piece);
    }
    if piece>=20u {
        let pos=root+vec3f(-.032,.680+t*.255,.062); let r=(0.023+0.070*sin(PI*t))*(1-0.90*t);
        return vertex(pos+vec3f(dir.x*r+0.027*t*t-0.012*sin(PI*t),0,dir.y*r),vec3f(dir.x,0,dir.y),uv,FIRE,piece);
    }
    let off=circle(PI*0.25+f32(piece-16u)*PI*0.5)*0.26;
    return vertex(root+vec3f(off.x+0.045*dir.x,0.635+t*0.38,off.y+0.045*dir.y),vec3f(dir.x,0,dir.y),uv,CARVED,piece);
}
fn grow_vertex(q:u32,c:vec2f)->Vertex {
    var i=q;
    if i<3072u {
        let uv=patch_uv(i,64,48,c); let xz=mix(vec2f(-17,-26),vec2f(17,7),uv);
        let n=vec3f(terrain(xz-vec2f(0.04,0))-terrain(xz+vec2f(0.04,0)),0.08,terrain(xz-vec2f(0,0.04))-terrain(xz+vec2f(0,0.04)));
        return vertex(vec3f(xz.x,terrain(xz),xz.y),n,uv,SOIL,0);
    } i-=3072u;
    if i<6912u {return boulder(i/864u,patch_uv(i,48,18,c));} i-=6912u;
    if i<9984u {return boulder(8u+i/96u,patch_uv(i,12,8,c));} i-=9984u;
    if i<576u {return snag(patch_uv(i,48,12,c),i/48u>=8u);} i-=576u;
    if i<4560u { return trunk(1u+i/48u,patch_uv(i,8,6,c)); } i-=4560u;
    if i<8064u { return branch(i/12u,patch_uv(i,4,3,c)); } i-=8064u;
    if i<10752u { return twig(i/2u,patch_uv(i,1,2,c)); } i-=10752u;
    if i<4608u { let uv=patch_uv(i,1,6,c);
        let halfwidth=.018*(1-.70*uv.y);
        return fern(i/6u,vec2f(select(uv.x,.5+halfwidth*(uv.x-1),i<360u),uv.y)); } i-=4608u;
    if i<5544u { return curtain(i/2u,patch_uv(i,1,2,c)); } i-=5544u;
    if i<640u { return shrine(i/32u,patch_uv(i,16,2,c)); } i-=640u;
    if i<128u { return shrine(20u,patch_uv(i,16,8,c)); } i-=128u;
    if i<4608u {
        if i<3360u {
            let side=f32(i&1u);return pinna(i/2u,vec2f(.5*(c.x+side),c.y));
        }
        let parent=(i-3360u)%8u; let value=vec2f(rnd(i+551u),rnd(i+9073u));
        let uv0=vec2f(value.x,.45+.54*value.y);let at=boulder(parent,uv0);
        if colonization(uv0,at.p,parent,Habitat[eco_index(at.p.xz)])<.035 {return vertex(at.p,at.n,c,TURF,i);} let r=rock_shape(parent).w;
        let az=TURN*rnd(i+431u); let dir=vec3f(cos(az),0,sin(az));
        let length_m=(0.009+0.026*rnd(i+752u))*min(1.0,r+0.2);
        let uv=c; let pos=at.p-at.n*0.001+at.n*length_m*uv.y+dir*length_m*(uv.x-0.5)*0.8;
        return vertex(pos,at.n,uv,TURF,i);
    } i-=4608u;
    if i<512u {
        let uv=patch_uv(i,16,32,c); let z=mix(-19.0,6.5,uv.y);
        let x=creek(z)+(2*uv.x-1)*2.65;let w=creek_wave(vec2f(x,z));
        return vertex(vec3f(x,w.x,z),normalize(vec3f(-w.y,1,-w.z)),uv,WATER,0);
    }
    i-=512u;
    if i<4992u {
        let id=i/24u;let z=mix(-13.2,6.1,rnd(id+743u));let x=creek(z)+(rnd(id+314u)-.5)*2.65;
        let radius=.06+.19*rnd(id+582u);let uv=patch_uv(i,6,4,c);
        let a=uv.x*TURN;let lat=(uv.y-.5)*PI;let n=vec3f(cos(lat)*cos(a),sin(lat),cos(lat)*sin(a));
        return vertex(vec3f(x,terrain(vec2f(x,z))+.035,z)+n*vec3f(1,.62,.86)*radius,n,uv,STONE,id+112u);
    }
    i-=4992u;
    // The second half of each foreground blade shares its central crease.
    if i<360u {let uv=patch_uv(i,1,6,c);return fern(i/6u,vec2f(.5+.018*(1-.70*uv.y)*uv.x,uv.y));}
    i-=360u;
    if i<160u {
        let uv=patch_uv(i,16,10,c);
        let a0=vec2f(-3.18,-4.5);let a1=a0+vec2f(.768375,-.64)*4.45;
        let axis=mix(a0,a1,uv.y);let rest=mix(terrain(a0),terrain(a1),uv.y)+.18-.10*sin(PI*uv.y);
        let radius=(.28-.071*uv.y)*(.96+.08*cos(TURN*uv.x*5));
        let a=TURN*uv.x;let n=LOG_FRAME*vec3f(cos(a),0,sin(a));
        let center=vec3f(axis.x,rest,axis.y);
        return vertex(center+radius*n,n,uv,CEDAR,150u);
    }
    i-=160u;
    if i<64u {
        let z=-5.9+8.4*rnd(i+532u);let x=creek(z)-1.5-1.7*rnd(i+715u);
        let dir=circle(TURN*rnd(i+18u));let side=vec2f(-dir.y,dir.x);
        let xz=vec2f(x,z)+dir*(.08+.50*rnd(i+42u))*c.y+side*(c.x-.5)*.022*(1-.74*c.y);
        return vertex(vec3f(xz.x,terrain(xz)+.015+.05*sin(PI*c.y),xz.y),vec3f(0,1,0),c,BARK,i);
    }
    return vertex(vec3f(0,-40,0),vec3f(0,1,0),vec2f(0),0,0);
}

fn grow_patch(id:u32) {
    var corners:Patch;
    for(var j=0u;j<4u;j++){
        let c=array<vec2f,4>(vec2f(0),vec2f(1,0),vec2f(1),vec2f(0,1))[j];
        let v=grow_vertex(id,c);
        corners.p[j]=vec4f(v.p,pack_uv(v.uv));
        corners.n[j]=vec4f(v.n,v.tag);
    }
    Patches[id]=corners;
}
