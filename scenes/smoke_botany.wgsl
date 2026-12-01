// A single grown specimen, viewed twice under the same west-facing softbox.
{{WELD}}
{{CARDS}}
{{SPRIGS}}
{{MAPS}}
struct Node { site_light:vec4f, topology:vec4f }
struct Section { axis_radius:vec4f, seam_arc:vec4f, fork:vec4f }
@group(1) @binding(0) var<storage,read> TreeNodes:array<Node>;
@group(1) @binding(1) var<storage,read> Pipes:array<Section>;
@group(2) @binding(0) var<storage,read_write> SeedNodes:array<Node>;
@group(2) @binding(1) var<storage,read_write> Attractors:array<vec4f>;
@group(3) @binding(0) var BotanicalShadow:texture_depth_2d;
@group(3) @binding(1) var BotanicalBeauty:texture_2d<f32>;
@group(3) @binding(2) var BotanicalClay:texture_2d<f32>;

const TAU=6.283185307;
const UP=vec3f(0,1,0);
const LEADER=25u;
const LIMBS=36u;
const ROCK=vec3f(1.49,.28,.57);
const FERN=vec3f(-1.37,-.032,.84);
fn stem(t:f32)->vec3f {
    return vec3f(.35*sin(7.*t)-.40*sin(3.7*t)+.22*sin(12.*t)*sin(3.14159*t),
       6.55*t-.03-.34*exp(-35.*t),.24*sin(8.*t)+.14*sin(14.*t)*t);
}
fn attach(i:u32)->u32 {
    if i<5u {return 2u+i;}
    return array<u32,31>(8,9,9,11,11,11,12,12,14,14,14,15,16,16,17,17,17,
        18,19,19,19,20,20,21,21,21,22,22,23,23,24)[i-5u];
}
struct Limb { foot:vec3f, ray:vec3f, width:f32, lift:f32, knee:f32 }
fn branch_site(i:u32)->Limb {
    let t=f32(attach(i))/24.; let k=sprig_hash(i+71u);
    let angle=f32(i)*2.39996+.70*(k-.5);
    let reach=(.32+2.57*pow(1.-t,.90))*(.82+.38*sprig_hash(i+33u));
    return Limb(stem(t),vec3f(cos(angle),0,sin(angle)),reach,
        mix(-.22,.38,t)+.40*(k-.5),.28*(sprig_hash(i+45u)-.5));
}
fn bough(l:Limb,t:f32)->vec3f {
    return l.foot+l.width*(l.ray*t+UP*(l.lift*t+.38*t*t-.24*sin(3.14159*t))
        +l.knee*cross(l.ray,UP)*sin(3.7*t));
}
fn sky_open(p:vec3f)->f32 {
    let gap=sin(2.3*p.x+.8*p.z)*.12+.12*p.z;
    return clamp(.044+.80*smoothstep(1.55,3.25,p.y)+.10*length(p.xz)+gap,.018,.99);
}
@compute @workgroup_size(64) fn habitat(@builtin(global_invocation_id) gid:vec3u) {
    let i=gid.x;
    if i<arrayLength(&SeedNodes) {
        var p:vec3f; var parent=0u; var state=2.; var terminal=.065;
        if i<LEADER {
            p=stem(f32(i)/24.); parent=i-min(i,1u);
        } else {
            let k=(i-LEADER)/3u; let j=(i-LEADER)%3u; let l=branch_site(k);
            p=bough(l,array<f32,3>(.36,.58,.72)[j]);
            parent=select(i-1u,attach(k),j==0u); state=1.;
            terminal=mix(.023,.059,sprig_hash(k+103u))*(1.13-.35*f32(attach(k))/24.);
            if k<5u {terminal=.091+.034*sprig_hash(k);}
        }
        SeedNodes[i]=Node(vec4f(p,sky_open(p)),vec4f(f32(parent),state,terminal,0));
    }
    if i<arrayLength(&Attractors) {
        let k=i%LIMBS; let l=branch_site(k);
        let t=.51+.78*sprig_hash(i+191u);
        let fork=(sprig_hash(i+211u)-.5)*.94;
        let p=bough(l,t)+l.width*cross(l.ray,UP)*fork
              +UP*(.34*(sprig_hash(i+237u)-.5)-.20*abs(fork));
        Attractors[i]=vec4f(p,sky_open(p));
    }
}

struct Sample {
    p:vec3f, n:vec3f, uv:vec2f, collar:vec3f, age:f32, id:u32, material:u32
}
const FLOOR_M=0u; const BARK_M=1u; const CEDAR_M=2u; const FERN_M=3u;
const STONE_M=4u; const MOSS_M=5u; const SPORE_M=6u; const PEAT_M=7u; const NEEDLE_M=8u;
fn blank()->Sample {
    return Sample(vec3f(0,-100,0),UP,vec2f(0),vec3f(0),0.,0u,0u);
}
fn quad_uv(i:u32,w:u32,h:u32)->vec2f {
    let cell=i/6u; let c=i%6u;
    return vec2f(vec2u(cell%w,cell/w)+vec2u(u32(c==1u || c==2u || c==4u),u32(c==2u || c>=4u)))/vec2f(f32(w),f32(h));
}
fn branch_end(i:u32)->BranchEnd {
    let n=TreeNodes[i]; let s=Pipes[i];
    return BranchEnd(n.site_light.xyz,s.axis_radius.w,s.axis_radius.xyz,s.seam_arc.w,s.seam_arc.xyz,s.fork.w);
}
fn wood_sample(a:BranchEnd,b:BranchEnd,fork:bool,trunk:bool,dead:bool,leaf:bool,uv:vec2f)->WeldPoint {
    var profile=1.;
    if trunk {profile={{FLARE}}(max(0.,mix(a.center.y,b.center.y,uv.y)),uv.x,Pipes[0].axis_radius.w);}
    // Terminal sections close to a jagged weathered break or a fine live tip.
    if leaf {
        let rim=select(.47,.84+.09*sin(TAU*uv.x*3.+.3),dead);
        profile*=1.-.998*smoothstep(rim,1.,uv.y);
    }
    return {{BRANCH}}(a,b,fork,uv,profile);
}
fn wood_vertex(id:u32,uv:vec2f)->Sample {
    let nd=TreeNodes[id]; if nd.topology.y==0 || id==0u {return blank();}
    let parent=u32(nd.topology.x); let a=branch_end(parent); let b=branch_end(id);
    let lateral=Pipes[parent].fork.x!=f32(id); let trunk=nd.topology.y==2.;
    let dead=nd.topology.y==3.; let leaf=Pipes[id].fork.z==0.;
    let s=wood_sample(a,b,lateral,trunk,dead,leaf,uv);
    let du=wood_sample(a,b,lateral,trunk,dead,leaf,uv+vec2f(.0005,0)).p-s.p;
    let lo=vec2f(uv.x,max(0.,uv.y-.0005)); let hi=vec2f(uv.x,min(1.,uv.y+.0005));
    let dv=wood_sample(a,b,lateral,trunk,dead,leaf,hi).p-wood_sample(a,b,lateral,trunk,dead,leaf,lo).p;
    let normal=bw_unit(cross(du,dv),b.seam);
    return Sample(s.p,normal,s.bark_uv,vec3f(s.parent_uv,s.parent_weight),f32(dead)*smoothstep(.83,1.,uv.y),id,BARK_M);
}
const CEDAR_PAIRS=12u;
const FAN_PATCH=2u*4u*6u;
const FAN_VERTS=(1u+2u*CEDAR_PAIRS)*FAN_PATCH;
fn spray_vertex(vertex:u32)->Sample {
    let fan=vertex/FAN_VERTS; let local=vertex%FAN_VERTS;
    let id=fan/3u; let n=TreeNodes[id]; let k=fan%3u; let pipe=Pipes[id];
    if n.topology.y!=1 || pipe.fork.z>1 || (pipe.fork.z>0 && k==1u) || (id<LEADER+3u*LIMBS && (id-LEADER)%3u==0u) {return blank();}
    let p=TreeNodes[u32(n.topology.x)].site_light.xyz;
    let end=n.site_light.xyz;
    let forward=bw_unit(vec3f(end.x-p.x,0,end.z-p.z),vec3f(1,0,0));
    let side=cross(UP,forward);
    let fork=(f32(k)-1.)*.98+.38*(sprig_hash(fan+409u)-.5);
    let outward=normalize(forward+side*fork);
    let youth=sprig_hash(fan+113u);
    let length_m=(.38+.40*youth)*mix(1.12,.57,smoothstep(3.2,6.45,end.y));
    let leader=k==1u && pipe.fork.z==0.;
    let root=mix(p,end,select(.40+.28*f32(k),.94,leader));
    let age=.12+.49*(1.-n.site_light.w)+.36*pow(sprig_hash(id+89u),3.);
    let incoming=normalize(end-p);
    let lateral=normalize(outward+UP*(.15-.59*sprig_hash(fan+11u))+.33*incoming);
    let aim=select(lateral,normalize(.78*incoming+.22*outward),leader);
    let dir=aim*length_m;
    let width=length_m*(.28+.13*sprig_hash(fan+305u));
    let roll=.03+.82*sprig_hash(fan+131u);
    let across=normalize(cross(UP,outward)+UP*roll*select(-1.,1.,(fan&1u)==0u));
    let f=Frond(root,select(.10,.035,leader)*length_m,dir,width,across,age);
    let shell=normalize(vec3f(root.x*.46,.70,(root.z+.10)*.46));
    let pt={{CARD}}(f,local/FAN_PATCH,CEDAR_PAIRS,true,quad_uv(local%FAN_PATCH,2u,4u),shell,.43);
    return Sample(pt.p,pt.n_macro,pt.uv,vec3f(0),age,fan,CEDAR_M);
}

const FERN_PAIRS=19u;
const FERN_PATCH=2u*8u*6u;
const FROND_VERTS=(1u+2u*FERN_PAIRS)*FERN_PATCH;
fn fern_vertex(vertex:u32)->Sample {
    let id=vertex/FROND_VERTS; let local=vertex%FROND_VERTS; let k=sprig_hash(id+183u);
    let outer=f32(id)/19.;
    let age=clamp(.09+.89*outer*outer+.05*k,0.,1.);
    let angle=2.39996*f32(id)+.25*k;
    let v=vec3f(cos(angle),0,sin(angle)); let tx=cross(UP,v);
    let reach=.38+.83*outer+.22*k;
    let cluster=FERN+v*(.10*outer);
    let f=Frond(cluster,(.13+.38*(1.-outer))*(.84+.32*k),
       v*reach+UP*(1.04-.66*outer+.10*k),(.22+.10*k)*(1.-.30*outer),
       normalize(tx+UP*(k-.5)*.62),age);
    let pt={{CARD}}(f,local/FERN_PATCH,FERN_PAIRS,false,quad_uv(local%FERN_PATCH,2u,8u),normalize(UP+v*.72),.20);
    return Sample(pt.p,pt.n_macro,pt.uv,vec3f(0),age,id,FERN_M);
}
fn rock_site(d:vec3f)->vec3f {
    let bulge=.99+.09*sin(3.*d.z+2.*d.x+.6)*cos(4.*d.y-2.*d.x)
             +.041*sin(6.*d.x-4.*d.y)*sin(4.*d.z+1.5);
    let q=sign(d)*pow(abs(d),vec3f(.84,.75,.80));
    return ROCK+bulge*vec3f(q.x*1.02-.14*q.y,q.y*.61+.11*q.x,q.z*.72);
}
fn rock_normal(d:vec3f)->vec3f {
    let a=normalize(cross(select(UP,vec3f(1,0,0),abs(d.y)>.90),d)); let b=cross(d,a);
    return normalize(cross(rock_site(normalize(d+.002*a))-rock_site(normalize(d-.002*a)),
                           rock_site(normalize(d+.002*b))-rock_site(normalize(d-.002*b))));
}
fn moss_water(d:vec3f,n:vec3f)->f32 {
    return smoothstep(-.12,.57,n.y+.20*sin(d.x*6.+d.z*4.)+.15*cos(d.z*7.-d.y*3.)-.14*d.x);
}
fn stone_vertex(uv:vec2f)->Sample {
    let lat=3.14159*(uv.y-.5); let d=vec3f(cos(TAU*uv.x)*cos(lat),sin(lat),sin(TAU*uv.x)*cos(lat));
    let n=rock_normal(d);
    return Sample(rock_site(d),n,uv,vec3f(0),moss_water(d,n),0u,STONE_M);
}
const SITES=32768u;
fn moss_vertex(i:u32)->Sample {
    let id=i/24u; let sample={{SCATTER}}(id,SITES,233u);
    let y=mix(-.40,1.,sample.x); let r=sqrt(max(0.,1.-y*y));
    let d=vec3f(r*cos(TAU*sample.y),y,r*sin(TAU*sample.y)); let n=rock_normal(d);
    let wet=moss_water(d,n);
    if sprig_hash(id+65537u)>.013+.987*wet {return blank();}
    let pt={{SPRIG}}(rock_site(d),n,wet,.019+.037*wet,id+79u,i%24u);
    return Sample(pt.p,pt.normal,vec2f(0,pt.tip),vec3f(0),wet,id,MOSS_M+pt.form);
}

const BOLE_END=LEADER*48u*8u*6u;
const WOOD_END=BOLE_END+(640u-LEADER)*12u*6u*6u;
const CROWN_END=WOOD_END+640u*3u*FAN_VERTS;
const FERN_END=CROWN_END+20u*FROND_VERTS;
const ROCK_END=FERN_END+96u*48u*6u;
const MOSS_END=ROCK_END+SITES*24u;
fn geometry(i:u32)->Sample {
    if i<BOLE_END {let stride=48u*8u*6u;return wood_vertex(i/stride,quad_uv(i%stride,48u,8u));}
    if i<WOOD_END {let j=i-BOLE_END;let stride=12u*6u*6u;return wood_vertex(LEADER+j/stride,quad_uv(j%stride,12u,6u));}
    if i<CROWN_END {return spray_vertex(i-WOOD_END);}
    if i<FERN_END {return fern_vertex(i-CROWN_END);}
    if i<ROCK_END {return stone_vertex(quad_uv(i-FERN_END,96u,48u));}
    if i<MOSS_END {return moss_vertex(i-ROCK_END);}
    let uv=quad_uv(i-MOSS_END,1u,1u)-.5;
    return Sample(vec3f(130.*uv.x,-.025,130.*uv.y),UP,uv,vec3f(0),0.,0u,FLOOR_M);
}
const KEY=vec3f(-.55938,.71478,.41954);
fn light_clip(p:vec3f)->vec4f {
    let d=p-vec3f(0,2.6,0);let x=normalize(cross(UP,KEY));let y=cross(KEY,x);
    return vec4f(dot(d,x)/5.7,dot(d,y)/5.7,.5-dot(d,KEY)/18.,1);
}
struct Vertex {
    @builtin(position) clip:vec4f, @location(0) p:vec3f,@location(1) n:vec3f,
    @location(2) uv:vec2f,@location(3) collar:vec3f,@location(4) age:f32,
    @location(5) @interpolate(flat) id:u32,@location(6) @interpolate(flat) mat:u32,
}
fn view_dir()->vec3f {return normalize(vec3f(.13,.18,1));}
fn camera(p:vec3f)->vec4f {
    let eye=view_dir();let x=normalize(cross(UP,eye));let y=cross(eye,x);
    let d=p-vec3f(-.09,3.38,0);let aspect=.5*f32(frame.size.x)/f32(frame.size.y);
    let scale=max(4.34,3.12/aspect);
    return vec4f(dot(x,d)/(scale*aspect),dot(y,d)/scale,.5-dot(d,eye)/165.,1);
}
fn project(i:u32,shadow:bool)->Vertex {
    let s=geometry(i);
    var clip=camera(s.p);if shadow {clip=light_clip(s.p);}
    if s.p.y < -90. {clip=vec4f(0,0,2,1);}
    return Vertex(clip,s.p,s.n,s.uv,s.collar,s.age,s.id,s.material);
}
@vertex fn camera_vs(@builtin(vertex_index) i:u32)->Vertex {return project(i,false);}
@vertex fn shadow_vs(@builtin(vertex_index) i:u32)->Vertex {return project(i,true);}
fn leaf_edge(m:u32,uv:vec2f)->bool {
    if m==CEDAR_M {
        let s=abs(uv.x);
        // Each flattened spray carries paired ranks of scale-bearing twiglets.
        // The continuous midrib holds the narrower, oblique distal ranks.
        let rank=abs(fract(7.*uv.y-1.27*s+.17*sign(uv.x))-.5);
        return s>.085 && rank>mix(.45,.12,pow(s,.73));
    }
    if m==FERN_M {return abs(uv.x)>.86+.14*cos(TAU*(9.*uv.y-1.2*abs(uv.x)));}
    return false;
}
@fragment fn shadow_fs(v:Vertex) {if leaf_edge(v.mat,v.uv) {discard;}}
fn visibility(p:vec3f,n:vec3f,soft:f32)->f32 {
    let c=light_clip(p+.006*n); let uv=c.xy*vec2f(.5,-.5)+.5;
    if any(uv<vec2f(.001)) || any(uv>vec2f(.999)) {return 1.;}
    let dim=vec2f(textureDimensions(BotanicalShadow)); var lit=0.;
    for(var i=0u;i<16u;i++) {
        let h=f32(i)+.5;let a=h*2.399963;
        let q=clamp(uv*dim+sqrt(h/16.)*soft*vec2f(cos(a),sin(a)),vec2f(0),dim-1.);
        lit+=f32(c.z-.0008 <= textureLoad(BotanicalShadow,vec2i(q),0));
    }
    return lit/16.;
}
fn hash3(p:vec3f)->f32 {
    let c=vec3i(floor(p));let u=fract(p);let f=u*u*(3.-2.*u);
    var n=0.;
    for(var i=0u;i<8u;i++) {
        let k=vec3u(i&1u,(i>>1u)&1u,i>>2u);
        let h=bitcast<vec3u>(c)+k;let w=mix(1.-f,f,vec3f(k));
        n+=w.x*w.y*w.z*sprig_hash(h.x*1597u+h.y*105943u+h.z*3461u);
    }
    return n;
}
struct Diptych { @location(0) beauty:vec4f, @location(1) clay:vec4f }
@fragment fn specimen(v:Vertex)->Diptych {
    if leaf_edge(v.mat,v.uv) {discard;}
    let p=v.p; var n=normalize(v.n);let age=v.age;let h=sprig_hash(v.id+17u);
    var base=vec3f(.53,.49,.407);var occl=1.;var transmitted=0.;
    let indirect=.23+.21*max(n.y,0.);
    switch v.mat {
        case BARK_M: {
            let wood=cedar_bark_analytical_maps(v.uv,p.y,.44);
            let parent=cedar_bark_analytical_maps(v.collar.xy,p.y,.44);
            let cortex=mix(wood.albedo,parent.albedo,v.collar.z);
            let weather=.29+.36*hash3(p*vec3f(6,1.2,6));
            let silver=vec3f(.143,.132,.107)*(.64+.65*wood.cavity_ao);
            base=mix(cortex*1.51,silver,weather*.54);
            let grain=.86+.14*cos(44.*age+2.*sin(6.28318*v.uv.x));
            base=mix(base,vec3f(.254,.171,.103)*grain,smoothstep(.18,.72,age));
            let fiber=mix(wood.tangent_normal,parent.tangent_normal,v.collar.z);
            let side=bw_unit(cross(UP,n),vec3f(1,0,0));
            n=normalize(n+.45*side*fiber.x);occl=.78+.22*mix(wood.cavity_ao,parent.cavity_ao,v.collar.z);
        }
        case CEDAR_M: {
            let scale=.5+.5*cos(TAU*(7.*v.uv.y-1.27*abs(v.uv.x)));
            base=mix(vec3f(.012,.051,.035),vec3f(.150,.240,.077),.31*h+.43*v.uv.y+.19*scale);
            base=mix(base,vec3f(.154,.079,.031)*(.66+.34*scale),smoothstep(.58,.87,age));
            transmitted=.13; occl=.69+.27*v.uv.y;
        }
        case FERN_M: {
            let senescent=smoothstep(.70,.95,age);
            base=mix(mix(vec3f(.058,.164,.035),vec3f(.174,.322,.074),.35*h+.5*v.uv.y),
                     mix(vec3f(.22,.086,.027),vec3f(.39,.185,.056),v.uv.y),senescent);
            let rib=exp(-abs(v.uv.x)*18.);
            base*=.88+.17*rib+.09*cos(TAU*(7.*v.uv.y-1.6*abs(v.uv.x)));
            transmitted=.17;occl=.86+.14*v.uv.y;
        }
        case STONE_M: {
            let grain=.52*hash3(6.*p)+.30*hash3(25.*p)+.18*hash3(118.*p);
            let veins=smoothstep(.84,.97,sin(14.*p.y+2.9*p.x+3.*hash3(4.*p)));
            base=mix(vec3f(.069,.076,.068),vec3f(.26,.265,.22),grain)+.05*veins;
            base=mix(base,vec3f(.077,.102,.039),.85*age);
        }
        case MOSS_M: {base=mix(vec3f(.041,.081,.014),vec3f(.205,.292,.046),.61*v.uv.y+.33*h);occl=.63+.37*v.uv.y;}
        case SPORE_M: {base=mix(vec3f(.118,.083,.024),vec3f(.29,.151,.046),v.uv.y);}
        case PEAT_M: {base=mix(vec3f(.031,.023,.015),vec3f(.112,.069,.033),h);}
        case NEEDLE_M: {base=mix(vec3f(.119,.062,.022),vec3f(.245,.132,.048),h);}
        default: {
            let reach=length(p.xz*vec2f(.70,1.));
            base=mix(vec3f(.47,.435,.355),vec3f(.665,.64,.555),smoothstep(.7,9.,reach));
            occl=1.-.38*exp(-2.7*length(p.xz))-.32*exp(-2.6*length((p-ROCK).xz));
        }
    }
    let sh=visibility(p,n,select(2.9,12.,v.mat==FLOOR_M));
    let direct=max(dot(n,KEY),0.);
    let edge=pow(1.-abs(dot(n,view_dir())),3.);
    let light=vec3f(.84,.93,1.03)*indirect*occl
             +vec3f(1.22,1.10,.91)*sh*(direct+transmitted*max(-dot(n,KEY),0.));
    let beauty=base*light+.019*edge*sh*vec3f(.82,.92,.71);
    let clay_base=select(vec3f(.43,.385,.328),base,v.mat==FLOOR_M);
    let clay=clay_base*(vec3f(.73,.83,.95)*indirect*occl+vec3f(1.04,1.00,.94)*direct*sh);
    return Diptych(vec4f(beauty,1),vec4f(clay,1));
}
@vertex fn fullscreen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(vec2f(f32((i<<1u)&2u),f32(i&2u))*2.-1.,0,1);
}
@fragment fn plate(@builtin(position) px:vec4f)->@location(0) vec4f {
    let size=textureDimensions(BotanicalBeauty);let panel=u32(px.x)*2u>=size.x;
    let x=(2u*u32(px.x))%size.x;let a=vec2u(x,u32(px.y));let b=vec2u(min(x+1u,size.x-1u),a.y);
    var c=.5*(textureLoad(BotanicalClay,a,0).rgb+textureLoad(BotanicalClay,b,0).rgb);
    if panel {c=.5*(textureLoad(BotanicalBeauty,a,0).rgb+textureLoad(BotanicalBeauty,b,0).rgb);}
    if abs(px.x-.5*f32(size.x))<1. {c=vec3f(.29,.28,.25);}
    return vec4f(c/(.86+.27*c),1);
}
