const MACRO=262144u;
const SPRIGS=6656u; // 5,376 tree sprays, 768 fern fronds and 512 shrub laterals
const MOSS_START=268800u;
const MOSS_COUNT=196608u;
const CAPACITY=524288u;
const EMPTY=0xffffffffu;
const UP=vec3f(0,1,0);
// Keep the sun disk aligned in the visibility bake, the Cinema hint and both cameras.
fn sun_axis()->vec3f {return normalize(vec3f(-.42,.84,-.39));}
fn sky_ray(k:u32)->vec3f {
    let az=.23+1.570796*f32(k);
    return normalize(vec3f(.78*cos(az),1.,.78*sin(az)));
}
fn sun_ray(k:u32)->vec3f {
    let s=sun_axis();let tangent=normalize(cross(UP,s));
    return normalize(s+.042*(tangent*select(-1.,1.,k%2u==0u)+cross(s,tangent)*select(-1.,1.,k>=2u)));
}
fn oct_xy(n:vec3f)->vec2f {
    let q=n/max(1.e-10,abs(n.x)+abs(n.y)+abs(n.z));
    return select(q.xy,(1.-abs(q.yx))*select(vec2f(-1),vec2f(1),q.xy>=vec2f(0)),q.z<0.);
}
fn oct_normal(xy:vec2f)->vec3f {
    let z=1.-abs(xy.x)-abs(xy.y);
    return safeunit(vec3f(xy+select(vec2f(1),vec2f(-1),xy>=vec2f(0))*max(-z,0.),z));
}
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
// Soil; shrine / bank / small / distant rocks; snag / hero / middle / distant
// boles; branches, lantern, cobbles, creek, skirt, shrubs, log, backdrop, beard.
const CHARTS=array<vec4u,19>(
    vec4u(0,128,96,1),vec4u(12288,96,112,1),vec4u(23040,96,32,3),
    vec4u(32256,48,24,4),vec4u(36864,16,8,104),vec4u(50176,192,72,1),
    vec4u(64000,256,128,2),vec4u(129536,56,32,6),vec4u(140288,16,8,87),
    vec4u(151424,8,5,672),vec4u(178304,128,12,20),vec4u(209024,6,4,1440),
    vec4u(243584,48,176,1),vec4u(252032,1,1,624),vec4u(252656,4,6,64),
    vec4u(254192,16,10,1),vec4u(254352,16,6,72),vec4u(261264,3,3,30),
    vec4u(261534,1,1,0));
// Select the first patch of a single organ for both meshing and plant attachment.
fn organ_grid(grid:vec4u,index:u32)->vec4u {
    return vec4u(grid.x+index*grid.y*grid.z,grid.yz,1u);
}
fn rock_grid(rock:u32)->vec4u {
    if rock==0u {return CHARTS[1];}
    if rock<4u {return organ_grid(CHARTS[2],rock-1u);}
    if rock<8u {return organ_grid(CHARTS[3],rock-4u);}
    return organ_grid(CHARTS[4],rock-8u);
}
const HERO_CEDARS=array<u32,2>(1u,6u);
const MIDDLE_BOLES=array<u32,6>(2u,3u,4u,5u,7u,8u);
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
