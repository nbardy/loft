//@import "../../stdlib/core/frame_uniform.wgsl"
//@import "../../stdlib/domains/bedded_rock.wgsl"
//@import "../../stdlib/materials/karst.wgsl"
//@import "../../stdlib/botany/understory.wgsl"
//@import "site.wgsl"

@group(1) @binding(1) var<storage,read> Sites:array<Root>;
@group(2) @binding(0) var<storage,read_write> OutSites:array<Root>;
@group(2) @binding(1) var<storage,read_write> OutMesh:array<BankVertex>;

fn point(p:vec3f,n:vec3f,uv:vec2f,code:u32)->BankVertex {
    return BankVertex(vec4f(p,f32(code)),vec4f(oct(n),uv));
}
fn gone()->BankVertex { return BankVertex(vec4f(0),vec4f(0)); }
fn empty_root()->Root {return Root(vec4f(0),vec4f(0));}
fn plant_code(kind:u32,age:f32,tone:f32)->u32 {
    let t=vec2u(round(clamp(vec2f(age,tone),vec2f(0),vec2f(1))*255.));
    return (kind+1u)*BLADE+t.x*256u+t.y;
}
fn tuft_key(index:u32)->u32 {return seed_of_bank()+index*557u;}
fn stone_corner(i:u32,res:u32,first:u32)->BankVertex {
    let count=36u*res*res;
    let id=first+i/count;
    let s=stone(id);
    let m=yaw_matrix(s.yaw);
    let v=bedrock_vertex(i%count,res,s.size,s.key,Controls[0].y);
    return point(s.centre+m*v.p,m*v.n,vec2f(0),id);
}
fn beach_vertex(i:u32)->BankVertex {
    let ij=vec2u((i/6u)%128u,i/768u);
    let xz=(vec2f(ij)+quad(i))/vec2f(128,160)*vec2f(10.,12.)-vec2f(5.,8.);
    let h=.009;
    let dx=shore(xz+vec2f(h,0))-shore(xz-vec2f(h,0));
    let dz=shore(xz+vec2f(0,h))-shore(xz-vec2f(0,h));
    return point(horizontal(xz,shore(xz)),normalize(vec3f(-dx,2.*h,-dz)),xz,BED);
}

fn rock_site(id:u32,face:u32,uv:vec2f)->Root {
    let s=stone(id);
    let res=select(24u,HERO_RES,id==1u);
    let v=bedrock_anchor(face,uv,res,s.size,s.key,Controls[0].y);
    let m=yaw_matrix(s.yaw);
    let p=s.centre+m*v.p;
    let joint=bedrock_joint(v.p,s.size,s.key);
    let habitat=karst_habitat(v.p,v.n,s.key,joint,p.y-level());
    return Root(vec4f(p,1.),vec4f(m*v.n,habitat));
}
fn fern_site(index:u32)->Root {
    if Controls[0].w<1.5 || studio()==1u {return empty_root();}
    if studio()>=2u {
        if index!=0u {return empty_root();}
        return Root(vec4f(0.,0.,0.,.92),vec4f(UP,1.));
    }
    let ids=array<u32,8>(1u,1u,1u,2u,4u,5u,6u,9u);
    let uv=array<vec2f,8>(vec2f(.24,.64),vec2f(.13,.27),vec2f(.818,.93),
        vec2f(.32,.39),vec2f(.41,.74),vec2f(.22,.65),vec2f(.65,.17),vec2f(.68,.92));
    let sizes=array<f32,8>(.761,.51,.28,.418,.45,.942,1.1,.89);
    var site=rock_site(ids[index],0u,uv[index]);
    site.pos.w=sizes[index];
    return site;
}
fn moss_site(index:u32,k:u32)->Root {
    if Controls[0].w<.5 || Controls[0].z<2.5 || studio()>=2u {return empty_root();}
    let id=select(1u,2u+(index%8u),index>=4104u);
    if studio()==1u && id!=1u {return empty_root();}
    let face=select(0u,1u+u32(rand(k+61u)*4.),rand(k+7u)>.53);
    let uv=vec2f(rand(k+1u),rand(k+2u));
    var r=rock_site(id,face,uv);
    if rand(k+3u)>=r.axis.w {return empty_root();}
    r.pos.w=.012+.024*rand(k+19u);
    return r;
}
fn root_site(i:u32)->Root {
    if studio()==4u {return empty_root();}
    if i<8u {return fern_site(i);}
    if i<6152u {return moss_site(i,tuft_key(i));}
    if i>=7016u || studio()!=0u || Controls[0].w<1.5 {return empty_root();}
    return twig_site(i-6152u,tuft_key(i));
}
@compute @workgroup_size(64) fn plant_sites(@builtin(global_invocation_id) g:vec3u) {
    if Controls[6].x!=0. {OutSites[g.x]=root_site(g.x);}
}

fn understory(i:u32,moss:bool)->BankVertex {
    let count=select(US_FERN_VERTICES,US_BRYOPHYTE_VERTICES,moss);
    let index=select(0u,8u,moss)+i/count;
    let r=Sites[index];
    if r.pos.w<=0. {return gone();}
    var v:UnderstoryVertex;
    if moss {
        v=bryophyte_vertex(i%count,tuft_key(index),r.pos.xyz,r.axis.xyz,r.pos.w,clock_s());
    } else {
        if studio()==3u && (i/5184u)!=6u {return gone();}
        v=fern_vertex(i%count,tuft_key(index),r.pos.xyz,r.axis.xyz,r.pos.w,clock_s());
    }
    return point(v.p,v.n,v.uv,plant_code(u32(v.kind),v.age,v.tone));
}

// The trees fork into seven primary boughs per trunk. Each bough bears
// seven smaller shoots. Their attachment follows the piecewise linear
// stem centreline, even when curvature is high.
struct Branch { base:vec3f, chord:vec3f, bend:vec3f, radius:f32 }
fn branch_axis(b:Branch,t:f32)->vec3f {return b.base+t*(b.chord+(1.-t)*b.bend);}
fn branch_at(b:Branch,t:f32)->vec3f {
    let a=floor(t*8.)*.125;
    return mix(branch_axis(b,a),branch_axis(b,a+.125),8.*(t-a));
}
fn trunk(id:u32)->Branch {
    let k=tuft_key(id+92u);
    let side=select(-1.,1.,id%2u==0u);
    let x=side*(1.57+1.99*rand(k));
    let z=.22-4.12*rand(k+1u);
    let xz=vec2f(x,z);
    let r=.058+.161*rand(k+8u);
    let foot=horizontal(xz,shore(xz)-.44);
    let tilt=vec2f(-side*(.247+rand(k+2u)),rand(k+3u)-.5);
    return Branch(foot,horizontal(tilt,3.14+2.26*rand(k+7u)),
        horizontal(polar(rand(k+4u)*TURN)*.78,.07),r);
}
fn limb(id:u32)->Branch {
    let tree=trunk(id/7u);
    let k=tuft_key(id+211u);
    let t=(f32(id%7u)+rand(k))*.095+.246;
    let root=branch_at(tree,t);
    let yaw=f32(id)*2.39996323+rand(k+9u)*.6;
    let horizontal_axis=polar(yaw)*(.72+rand(k+4u)*.91);
    let rise=.166+.682*rand(k+15u);
    return Branch(root,horizontal(horizontal_axis,rise),horizontal(.54*polar(yaw+1.76),-.72),
        tree.radius*(.12+.19*rand(k+1u)));
}
fn tube_position(b:Branch,t:f32,q:f32,w:f32)->BankVertex {
    let z=safe_unit(b.chord+b.bend*(1.-2.*t));
    let guide=select(UP,vec3f(0.,0.,1.),abs(normalize(b.chord).y)>.77);
    let x=safe_unit(cross(guide,z));
    let axis=polar(TURN*fract(q));
    let n=x*axis.x+cross(z,x)*axis.y;
    let r=b.radius*(1.-t*w);
    return point(branch_axis(b,t)+n*r,n,vec2f(t*length(b.chord),q),TIMBER);
}
fn branch_vertex(i:u32)->BankVertex {
    let id=i/384u;
    let j=i%384u/6u;
    let uv=(vec2f(f32(j%8u),f32(j/8u))+quad(i))*.125;
    if id<16u {return tube_position(trunk(id),uv.y,uv.x,.68);}
    return tube_position(limb(id-16u),uv.y,uv.x,.91);
}

fn twig_site(id:u32,k:u32)->Root {
    if id<80u {
        // Little wood sorrel at the seam between soil and boulder.
        if id<30u {
            var r=rock_site(1u,0u,vec2f(.68,.48)+.18*vec2f(rand(k)-.5,rand(k+1u)-.5));
            r.pos.w=.047+.102*rand(k+6u);
            return r;
        }
        let xz=vec2f(.66,.26)+vec2f(.079,.618)*rand(k)+vec2f(.55,.05)*(rand(k+10u)-.5);
        let y=shore(xz);
        if y<level()+.01 {return empty_root();}
        return Root(vec4f(horizontal(xz,y-.009),.11+.17*rand(k+4u)),vec4f(UP,.5));
    }
    let parent=limb((id-80u)/7u);
    let t=.216+.78*(f32((id-80u)%7u)+rand(k))/7.;
    let az=TURN*rand(k+17u);
    let dir=normalize(parent.chord*.47+horizontal(polar(az),.96*rand(k+2u)-.24));
    let end=branch_at(parent,t);
    return Root(vec4f(end,.21+.52*rand(k+7u)),vec4f(dir,rand(k+3u)));
}
fn twig(id:u32,r:Root,k:u32)->Branch {
    let small_shoot=id<80u;
    let axis=horizontal(polar(TURN*rand(k+32u)),0.);
    let v=r.axis.xyz+select(axis*.49,axis*.32,small_shoot);
    let g=select(.64,-.15,small_shoot);
    return Branch(r.pos.xyz,r.pos.w*normalize(v),r.pos.w*(g*UP+.46*axis),r.pos.w*select(.009,.011,small_shoot));
}
fn twig_vertex(i:u32)->BankVertex {
    let id=i/144u;
    let r=Sites[6152u+id];
    if r.pos.w==0. {return gone();}
    let b=twig(id,r,tuft_key(6152u+id));
    let j=i%144u/6u;
    let uv=(vec2f(f32(j%3u),f32(j/3u))+quad(i))/vec2f(3,8);
    return tube_position(b,uv.y,uv.x,.9);
}

fn leaf_vertex(i:u32)->BankVertex {
    let id=i/576u;
    let r=Sites[6152u+id];
    if r.pos.w==0. {return gone();}
    let k=tuft_key(6152u+id);
    let j=i%576u/72u;
    let w=k+301u*j;
    let shoot=twig(id,r,k);
    let micro=id<80u;
    let flower=micro && id%11u==2u;
    if micro && j>=select(3u,5u,flower) {return gone();}
    let axis=select((f32(j)+.53)*.119+rand(w+16u)*.051,1.,micro);
    let root=branch_at(shoot,axis);
    let sign=select(1.,-1.,j%2u==0u);
    let side=f32(j)*TURN/select(3.,5.,flower);
    let angle=select(.746*sign+.43*(rand(w)-.5),side+TURN*rand(k+58u),micro);
    let along=atan2(shoot.chord.z,shoot.chord.x)+angle;
    let h=horizontal(polar(along),0.);
    let across=cross(UP,h);
    let tilt=mix(-.53,.59,rand(w+5u))+select(0.,.25,micro);
    let tip=normalize(h+UP*tilt);
    let mid=normalize(cross(tip,across));
    let bank=(rand(w+2u)-.5)*1.53;
    let x=across*cos(bank)+mid*sin(bank);
    let up=cross(tip,x);
    let length_m=select(.096+.121*rand(w+8u),r.pos.w*(.199+.211*rand(w+8u)),micro);
    let ij=i%72u/6u;
    let uv=(vec2f(f32(ij%2u),f32(ij/2u))+quad(i))/vec2f(2,6);
    let t=uv.y;
    let u=uv.x*2.-1.;
    let ratio=select(.218+.16*rand(w+7u),.524,micro);
    let width=length_m*ratio*pow(max(0.,4.*t*(1.-t)),.73)*(.81+.22*sign*(t-.5));
    let curl=.71+rand(w+6u)*.58;
    let gust=.064*sin(clock_s()*1.9+r.pos.z+1.2*r.pos.x+rand(w)*2.);
    let p=root+length_m*(t*tip+(curl*t*(1.-t)*.44+gust*t*t)*up)+width*(x*u-up*abs(u)*.29);
    let n=normalize(up+u*x*.39-tip*(curl*(1.-2.*t)*.44+2.*gust*t));
    return point(p,n,uv,plant_code(select(4u,5u,flower),rand(w+5u),rand(k+10u)));
}

fn vertex(i:u32)->BankVertex {
    let which=studio();
    if which==4u {
        if i>=6u {return gone();}
        let uv=quad(i);
        return point(vec3f((uv-.5)*3.,0.),vec3f(0,0,1),uv,SECTION);
    }
    if i<800256u {
        if which>=2u || (which==1u && i>=230400u) {return gone();}
        if i<230400u {return stone_corner(i,80u,1u);}
        if i<396288u {return stone_corner(i-230400u,24u,2u);}
        if i<562176u {return stone_corner(i-396288u,12u,10u);}
        if i<677376u {return stone_corner(i-562176u,5u,42u);}
        return beach_vertex(i-677376u);
    }
    if i<1297920u {return understory(i-800256u,false);}
    if i<2846208u {return understory(i-1297920u,true);}
    if which!=0u || Controls[0].w<1.5 {return gone();}
    if i<3343872u {return leaf_vertex(i-2846208u);}
    if i<3468288u {return twig_vertex(i-3343872u);}
    return branch_vertex(i-3468288u);
}

@compute @workgroup_size(64) fn surface_mesh(@builtin(global_invocation_id) g:vec3u){
    if Controls[6].x!=0. {OutMesh[g.x]=vertex(g.x);}
}
