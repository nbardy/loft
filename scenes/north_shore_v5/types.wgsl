const MACRO=262144u;
const SPRIGS=6656u; // 5,376 tree sprays, 768 fern fronds and 512 shrub laterals
const MOSS_START=268800u;
const MOSS_COUNT=196608u;
const CAPACITY=524288u;
const EMPTY=0xffffffffu;
const UP=vec3f(0,1,0);
const PROTO_PATCHES=512u;
const TWIG=40u;
const NEEDLE=41u;
const SORREL_PLANT=42u;
const RIBBON=43u;
const BUBBLES=44u;
const SHED_FAN=45u;
const BANK_MOSS=MOSS_START+MOSS_COUNT;
const BANK_LITTER=BANK_MOSS+16384u;
const ROCK_LITTER=BANK_LITTER+12288u;
const FACE_MOSS=ROCK_LITTER+16384u;
const TIMBER=FACE_MOSS+1920u;
const WAKE=TIMBER+4096u;
const DRESSED_END=WAKE+5376u;
struct Node { lo:vec3f,link:u32,hi:vec3f,id:u32 }
fn basis(p:Patch)->mat3x3f {return mat3x3f(p.p[1].xyz,p.p[2].xyz,p.p[3].xyz);}
fn dual(b:mat3x3f)->mat3x3f {
    return mat3x3f(b[0]/dot(b[0],b[0]),b[1]/dot(b[1],b[1]),b[2]/dot(b[2],b[2]));
}
// Layout (start patch, circumferential cells, longitudinal cells, organ count).
const CHARTS=array<vec4u,16>(
    vec4u(0,128,96,1),vec4u(12288,96,32,8),vec4u(36864,16,8,104),
    vec4u(50176,96,32,1),vec4u(53248,144,64,8),vec4u(126976,24,12,87),
    vec4u(152032,8,5,672),vec4u(178912,128,12,20),vec4u(209632,6,4,1440),
    vec4u(244192,48,176,1),vec4u(252640,1,1,624),vec4u(253264,4,6,64),
    vec4u(254800,16,10,1),vec4u(254960,16,6,72),vec4u(261872,3,3,30),vec4u(262142,1,1,0));
fn prototype_index(p:Patch)->u32 {return u32(p.n[1].w);}
fn empty_node()->Node {return Node(vec3f(1e8),0u,vec3f(-1e8),EMPTY);}
fn combine(a:Node,b:Node,link:u32)->Node {return Node(min(a.lo,b.lo),link,max(a.hi,b.hi),EMPTY);}
fn patch_box(p:Patch,id:u32)->Node {
    if p.n[0].w==0. {return empty_node();}
    return Node(min(min(p.p[0].xyz,p.p[1].xyz),min(p.p[2].xyz,p.p[3].xyz))-.00002,0,
                max(max(p.p[0].xyz,p.p[1].xyz),max(p.p[2].xyz,p.p[3].xyz))+.00002,id);
}
fn spray_frame(view:u32)->mat3x3f {
    let az=6.2831853*f32(view%8u)/8.;let el=(f32(view/8u)-2.)*.69;
    let d=vec3f(sin(az)*cos(el),sin(el),cos(az)*cos(el));
    let x=vec3f(cos(az),0,-sin(az));return mat3x3f(x,cross(d,x),d);
}
