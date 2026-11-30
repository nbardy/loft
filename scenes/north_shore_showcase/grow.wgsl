{{CANOPY}}
{{SITE}}
{{GEOMETRY}}
@group(1) @binding(0) var<storage,read> Habitat:array<EcoCell>;
@group(1) @binding(1) var<storage,read_write> Patches:array<Patch>;
struct Light { pos:vec4f, end:vec4f, col:vec4f, cfg:vec4f }
@group(1) @binding(2) var<storage,read_write> SceneLights:array<Light>;
@group(1) @binding(3) var<storage,read> Roots:array<vec4f>;
fn stand(i:u32)->vec4f {return Roots[i];}
struct Vertex { p:vec3f,n:vec3f,uv:vec2f,tag:f32 }
fn vertex(p:vec3f,n:vec3f,uv:vec2f,m:u32,id:u32)->Vertex { return Vertex(p,safeunit(n),uv,tag(m,id)); }
fn patch_uv(i:u32,nu:u32,nv:u32,c:vec2f)->vec2f { return (vec2f(f32(i%nu),f32((i/nu)%nv))+c)/vec2f(f32(nu),f32(nv)); }
fn circle(a:f32)->vec2f { return vec2f(cos(a),sin(a)); }
fn rock_shape(id:u32)->vec4f {
    let bank=select(-1.0,1.0,(id&1u)==0u);
    var z=mix(4.7,-19.0,rnd(id*13u+24u)); var x=creek(z)+bank*(0.5+3.35*rnd(id+41u));
    var r=0.12+0.76*pow(rnd(id+931u),1.75);
    if id==0u { x=SHRINE.x; z=SHRINE.z; r=1.06; }
    if id==1u { x=-1.62; z=1.22; r=0.78; }
    if id==2u { x=2.12; z=1.01; r=0.66; }
    if id==3u { x=-0.65; z=2.85; r=0.56; }
    return vec4f(x,terrain(vec2f(x,z))-r*0.10,z,r);
}
fn boulder(id:u32,uv:vec2f,cap:bool)->Vertex {
    let r=rock_shape(id); let a=uv.x*TURN;
    let edge=0.47+0.29*sin(3*a+f32(id))+0.20*sin(5*a-0.7*f32(id));
    let latitude=select(mix(-1.56,1.57,uv.y),mix(edge,1.57,uv.y),cap);
    let sn=sin(latitude); let cs=cos(latitude); let normal=vec3f(cs*cos(a),sn,cs*sin(a));
    let eco=Habitat[eco_index(r.xz)];
    let irregular=1+0.15*sin(3*a+f32(id))*cs*cs+0.10*sin(2*latitude+a*2)*cs;
    let aspect=vec3f(1.16+0.47*rnd(id),0.66+0.21*rnd(id+14u),0.83+0.33*rnd(id+35u));
    // A faceted, flattened glacial erratic plus a separate 10 cm cushion lip.
    let square=sign(normal)*pow(abs(normal),vec3f(0.78));
    var p=r.xyz+square*r.w*aspect*irregular;
    let weather=grain3(p*3.8+0.47*f32(id))-0.5; p+=normal*(weather*0.14*r.w);
    let above=smoothstep(0.04,0.24,p.y); let cover=eco.hydro.w*above;
    if cap {
        let shoulder=smoothstep(0.0,0.12,uv.y);
        let thick=(0.063+0.083*cover)*(0.55+0.75*grain3(p*5.8));
        p+=normal*thick*(0.34+0.66*shoulder);
        p.y-=0.040*(1-shoulder);
    }
    return vertex(p,normal/aspect,uv,select(STONE,MOSS,cap&&above>0.2),id);
}
fn trunk_axis(id:u32,t:f32)->vec3f {
    let root=stand(id); let height=select(9+9*rnd(id+331u),2.7,id==0u);
    let bend=(vec2f(rnd(id+44u),rnd(id+88u))-0.5)*2*t*t;
    return root.xyz+vec3f(bend.x,height*t,bend.y);
}
fn trunk(id:u32,uv:vec2f)->Vertex {
    let root=stand(id); let a=TURN*uv.x; let t=uv.y; let dir=circle(a);
    let ridge=sin(a*7+f32(id)+0.35*sin(t*14));
    let foot=pow(1-t,12.0)*(0.5+0.49*sin(5*a+f32(id)));
    let radius=root.w*(1-0.84*t)*(1+0.09*ridge+foot);
    var p=trunk_axis(id,t)+vec3f(dir.x,0,dir.y)*radius;
    if id==0u {
        // An open broken bole, split along the long cedar fibres.
        let splinter=pow(noise(dir*13.8),2.7);
        p.y-=pow(t,3.0)*(0.48-1.32*splinter);
        p.x+=dir.x*root.w*t*0.63; p.z+=dir.y*root.w*t*0.63;
    }
    return vertex(p,vec3f(dir.x,0.05,dir.y),uv,select(BARK,CEDAR,id==0u),id);
}
fn limb(id:u32,t:f32)->vec4f {
    let tree=id/7u; let k=id%7u; let h=rnd(id+913u);
    let level=0.11+0.071*f32(k)+0.075*h;
    let base=trunk_axis(tree,level); let a=f32(k)*2.39996+6*rnd(tree);
    let len=(1.3+2.0*rnd(id+71u))*select(1.0,0.65,tree==0u);
    let reach=circle(a+0.21*t)*len*t;
    var p=base+vec3f(reach.x,len*(0.28*t+0.26*t*t)-0.25*sin(PI*t),reach.y);
    if tree==1u && k==0u {
        p=trunk_axis(1u,0.19)+vec3f(-3.85*t,0.12*sin(PI*t)+1.02*t*t,-0.47*t);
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
    return tube_vertex(s.xyz,limb(id,uv.y+0.01).xyz-s.xyz,s.w,uv,BARK,id);
}
fn twig(id:u32,uv:vec2f)->Vertex {
    let branch_id=id/8u; let k=id%8u; let t=0.28+0.69*f32(k)/7.0;
    let root=limb(branch_id,t).xyz;
    let ax=safeunit(limb(branch_id,t+0.01).xyz-root);
    let side=safeunit(cross(ax,vec3f(0,1,0)))*select(1.0,-1.0,(k&1u)==0u);
    let dir=safeunit(ax*0.48+side*0.92+vec3f(0,0.16+0.37*rnd(id+2u),0));
    let span=0.54+0.67*rnd(id+45u); let width=0.13+0.16*rnd(id+3u);
    let across=safeunit(cross(dir,vec3f(0.12,1,0.13)));
    let p=root+dir*span*uv.y+across*(2*uv.x-1)*width+vec3f(0,-0.12*uv.y*uv.y,0);
    return vertex(p,cross(across,dir),uv,SPRAY,id);
}
fn fern_root(id:u32)->vec4f {
    if id<4u {
        let r=rock_shape(array<u32,4>(2,1,3,0)[id]);
        return vec4f(r.x+r.w*0.22,r.y+r.w*(0.66+0.21*rnd(array<u32,4>(2,1,3,0)[id]+14u))+0.047,r.z,r.w*1.12);
    }
    let z=mix(3.65,-13.0,rnd(id*71u+7u)); let bank=select(-1.0,1.0,(id&1u)==0u);
    let x=creek(z)+bank*(1.85+3.75*rnd(id*41u+3u));
    return vec4f(x,terrain(vec2f(x,z))-0.012,z,0.38+0.65*rnd(id+66u));
}
fn fern(id:u32,uv:vec2f)->Vertex {
    let root=fern_root(id/12u); let k=id%12u;
    let a=f32(k)*2.399963+TURN*rnd(id/12u+17u);
    let dir=circle(a); let span=root.w*(0.68+0.45*rnd(id+99u));
    // Integrate the cantilever moment from the free tip (zero curvature).
    // Constant projected load per element in the preceding tangent frame.
    let elev=1.32-0.34*f32(k)/11; let load=2.4+1.95*rnd(id+87u);
    var theta=elev; var travel=vec2f(0); let ds=uv.y/8;
    for(var kx=0;kx<8;kx++){
        let s=(f32(kx)+0.5)*ds;
        let bend=-load*(1-s)*(1-s)*max(0.35,cos(theta));
        travel+=ds*circle(theta+0.5*bend*ds); theta+=bend*ds;
    }
    let width=span*(0.087+0.043*rnd(id+52u)); let xx=uv.x*2-1;
    let along=vec3f(dir.x*cos(theta),sin(theta),dir.y*cos(theta));
    let across=vec3f(-dir.y,0,dir.x);
    let p=root.xyz+span*vec3f(dir.x*travel.x,travel.y,dir.y*travel.x)+across*(width*xx);
    let normal=-cross(along,across);
    let curl=0.014*sin(PI*uv.y)*(1+0.6*sin(8*uv.y+f32(id)));
    return vertex(p+normal*(curl*xx*xx)+along*(0.045*span*xx*xx),normal+across*(0.42*xx),uv,FERN,id);
}
fn curtain(id:u32,uv:vec2f)->Vertex {
    let branch_id=select(id/4u,(id-2688u)%7u+7u,id>=2688u);
    let base=limb(branch_id,0.13+0.81*rnd(id+93u)); let g=rnd(id+603u);
    let len=(0.19+0.86*g)*select(1.0,1.28,branch_id==7u);
    let side=circle(TURN*rnd(id+13u)); let t=uv.y;
    let d=side*(0.045*sin(t*3+g*5)*t+0.12*(uv.x*2-1)*(0.5+g));
    return vertex(base.xyz+vec3f(d.x,-t*len,d.y),vec3f(-side.y,0,side.x),uv,BEARD,id);
}
fn shrine_floor()->f32 {
    let r=rock_shape(0u); return r.y+r.w*(0.66+0.21*rnd(14u))+0.073;
}
fn shrine(piece:u32,uv:vec2f)->Vertex {
    let y0=shrine_floor();
    let root=vec3f(SHRINE.x,y0,SHRINE.z);
    let a=TURN*uv.x+0.3927; let dir=circle(a); let t=uv.y;
    // Octagonal pedestal, concave eaves, mortised posts, firebox and jewel.
    let profile=array<vec2f,17>(vec2f(0,0.43),vec2f(0.08,0.46),vec2f(0.16,0.32),vec2f(0.22,0.24),
        vec2f(0.47,0.19),vec2f(0.54,0.32),vec2f(0.59,0.34),vec2f(0.64,0.30),
        vec2f(1.0,0.32),vec2f(1.04,0.34),vec2f(1.075,0.53),vec2f(1.14,0.55),
        vec2f(1.19,0.39),vec2f(1.32,0.20),vec2f(1.34,0.10),vec2f(1.42,0.15),vec2f(1.57,0.013));
    if piece<16u && piece!=7u {
        let lo=profile[piece]; let hi=profile[piece+1u]; let pr=mix(lo,hi,t);
        let radial=vec3f(dir.x,0,dir.y); let chip=0.016*(noise(dir*23+pr.x*6)-0.5);
        let eave=select(0.0,0.042*cos(a*4)*smoothstep(0.28,0.52,pr.y),piece>=9u&&piece<14u);
        return vertex(root+radial*(pr.y+chip)+vec3f(0,pr.x+eave,0),radial*(hi.x-lo.x)+vec3f(0,lo.y-hi.y,0),uv,CARVED,piece);
    }
    if piece==7u { // Wick and aged bronze oil cup support the flame.
        let rr=mix(0.080,0.037,t);
        return vertex(root+vec3f(dir.x*rr,0.636+0.052*t,dir.y*rr),vec3f(dir.x,0.5,dir.y),uv,CARVED,piece);
    }
    if piece>=20u {
        let pos=root+vec3f(0,0.680+t*0.255,0); let r=(0.023+0.070*sin(PI*t))*(1-0.90*t);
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
    if i<8192u { return boulder(i/1024u,patch_uv(i,32,16,c),i%1024u>=512u); } i-=8192u;
    if i<14976u { return boulder(8u+i/144u,patch_uv(i,12,6,c),i%144u>=72u); } i-=14976u;
    if i<120u { return trunk(0u,patch_uv(i,40,3,c)); } i-=120u;
    if i<4560u { return trunk(1u+i/48u,patch_uv(i,8,6,c)); } i-=4560u;
    if i<8064u { return branch(i/12u,patch_uv(i,4,3,c)); } i-=8064u;
    if i<10752u { return twig(i/2u,patch_uv(i,1,2,c)); } i-=10752u;
    if i<4608u { return fern(i/6u,patch_uv(i,1,6,c)); } i-=4608u;
    if i<5544u { return curtain(i/2u,patch_uv(i,1,2,c)); } i-=5544u;
    if i<320u { return shrine(i/16u,patch_uv(i,8,2,c)); } i-=320u;
    if i<112u { return shrine(20u,patch_uv(i,14,8,c)); } i-=112u;
    if i<4608u {
        let parent=i/576u; let value=vec2f(rnd(i+551u),rnd(i+9073u));
        let at=boulder(parent,value,true); let r=rock_shape(parent).w;
        let az=TURN*rnd(i+431u); let dir=vec3f(cos(az),0,sin(az));
        let length_m=(0.015+0.052*rnd(i+752u))*min(1.0,r+0.2);
        let uv=c; let pos=at.p-at.n*0.001+at.n*length_m*uv.y+dir*length_m*(uv.x-0.5)*0.8;
        return vertex(pos,at.n,uv,TURF,i);
    } i-=4608u;
    if i<512u {
        let uv=patch_uv(i,16,32,c); let z=mix(-19.0,6.5,uv.y);
        return vertex(vec3f(creek(z)+(2*uv.x-1)*2.65,0.095+max(0.0,-z-4)*0.044,z),vec3f(0,1,0),uv,WATER,0);
    }
    return vertex(vec3f(0,-40,0),vec3f(0,1,0),vec2f(0),0,0);
}

fn grow_patch(id:u32) {
    if id==0u {
        SceneLights[0]=Light(vec4f(SHRINE.x,shrine_floor()+0.80,SHRINE.z,2.2),vec4f(0),vec4f(1,0.29,0.047,0.11),vec4f(0.05,0.18,0.20,1));
    }
    var corners:Patch;
    for(var j=0u;j<4u;j++){
        let c=array<vec2f,4>(vec2f(0),vec2f(1,0),vec2f(1),vec2f(0,1))[j];
        let v=grow_vertex(id,c);
        corners.p[j]=vec4f(v.p,pack_uv(v.uv));
        corners.n[j]=vec4f(v.n,v.tag);
    }
    Patches[id]=corners;
}

@compute @workgroup_size(64) fn grow(@builtin(global_invocation_id) gid:vec3u) {
    // Each lane owns a strided strip. One retained patch certifies that entire
    // strip on subsequent frames, keeping camera movement independent of growth.
    if Patches[gid.x].n[0].w!=0 { return; }
    for(var id=gid.x;id<65440u;id+=1024u){grow_patch(id);}
}
