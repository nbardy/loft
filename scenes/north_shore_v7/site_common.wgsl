// SPDX-License-Identifier: Apache-2.0
//@import "../../stdlib/core/frame_uniform.wgsl"
//@import "../../stdlib/render/planar_mirror.wgsl"
//@import "../../stdlib/botany/rooted_sprays.wgsl"
//@import "../../stdlib/lighting/canopy_grid.wgsl"
//@import "../../stdlib/materials/habitat_pages.wgsl"

@group(0) @binding(2) var<storage,read> loft_params: array<vec4f>;
// Uniform scale and a right-handed orthonormal frame. Last lanes carry stem
// wind at the graft and the first quad in the prototype bank (exact integers).
struct PlantPose { origin:vec4f, along:vec4f, up:vec4f }
@group(1) @binding(1) var<storage,read> InstRead: array<PlantPose>;
@group(2) @binding(1) var<storage,read_write> InstWrite: array<PlantPose>;
@group(1) @binding(0) var<storage,read> FloraRead: array<FloraVertex>;
@group(2) @binding(0) var<storage,read_write> FloraWrite: array<FloraVertex>;
@group(3) @binding(0) var RestOut: texture_storage_2d<rgba32float,write>;
@group(3) @binding(1) var Rest: texture_2d<f32>;
@group(3) @binding(2) var VoxOut: texture_storage_2d<rgba16float,write>;
@group(3) @binding(3) var WaveOut: texture_storage_2d<rgba16float,write>;
@group(3) @binding(4) var Wave: texture_2d<f32>;
@group(3) @binding(5) var SunShadow: texture_depth_2d;
@group(3) @binding(6) var Mirror: texture_2d<f32>;
@group(3) @binding(7) var MirrorZ: texture_depth_2d;
@group(3) @binding(8) var Bounce: texture_2d<f32>;
@group(3) @binding(9) var Opening: texture_2d<f32>;
@group(3) @binding(10) var Linear: sampler;
@group(3) @binding(11) var Opaque: texture_2d<f32>;
@group(3) @binding(12) var WaterLayer: texture_2d<f32>;
@group(3) @binding(13) var FlowZ: texture_depth_2d;
@group(3) @binding(14) var AirOut: texture_storage_2d<rgba16float,write>;
@group(3) @binding(15) var Air: texture_2d<f32>;
@group(3) @binding(16) var IndirectLight: texture_2d<f32>;

// The contact resolve removes only sky and diffuse return. Its 45x45
// octahedral normal codes (0..2024) are exact integers in the half lane.
struct OpaqueLight { @location(0) color:vec4f, @location(1) indirect:vec4f }
fn opaque_light(rgb:vec3f,dist:f32,indirect_rgb:vec3f,n:vec3f)->OpaqueLight {
    var uv=n.xy/max(1e-8,dot(abs(n),vec3f(1)));
    if n.z<0. { uv=(1.-abs(uv.yx))*select(vec2f(-1),vec2f(1),uv>=vec2f(0)); }
    let code=dot(round((uv+1.)*22.),vec2f(1,45));
    return OpaqueLight(vec4f(rgb,dist),vec4f(indirect_rgb,code));
}

const NS_SHRINE_BASE = vec3f(.84,.74,.14);
const NS_FLAME_POS = NS_SHRINE_BASE + vec3f(0,.68,0);
const NS_FLAME_COL = vec3f(.95,.52,.12);
const NS_CAM2_EYE = vec3f(-.80,1.68,-.56);
const NS_SUN_DIR = vec3f(-.46485723,.7747654,-.4285398);
const NS_SUN_COL = vec3f(6.45,5.8,4.7);
const NS_SKY_COL = vec3f(.68,.83,1.02);
const WAVE_ORIGIN = vec2f(-6.4,-18.5);
fn seconds()->f32 { return 6.*loft_params[3].x; }
fn resolution()->vec2f { return vec2f(max(frame.size.xy,vec2u(1))); }
fn ns_unit(v:vec3f,fallback:vec3f)->vec3f { return select(fallback,rs_unit(v),dot(v,v)>1e-12); }
fn ns_cg_sky(g:CgLight,n:vec3f)->f32 {
    return cg_sky_soft(g,n,.14);
}
fn ns_ambient(g:CgLight,n:vec3f)->vec3f {
    return RS_PI*(g.bounce+NS_SKY_COL*ns_cg_sky(g,n));
}
fn azimuth(a:f32)->vec3f { return vec3f(cos(a),0,sin(a)); }
fn post(i:u32)->vec3f { return .223*azimuth(1.265+f32(i)*RS_PI*.5); }
fn flicker()->f32 { return 1.+.068*sin(seconds()*11.3)+.047*cos(seconds()*17.9+1.2); }
fn ns_lantern_light(p:vec3f,n:vec3f)->vec3f {
    let d=p-NS_FLAME_POS;
    let rr=dot(d,d);
    if rr>=3.30*3.30 { return vec3f(0); }
    let radius=length(d.xz);
    let upper=d.y>0.;
    let slope=select(.156,.240,upper)/max(.0001,abs(d.y));
    let rim=select(.295,.325,upper);
    let escape=smoothstep(rim-.052,rim+.049,slope*radius);
    var vis=mix(1.,escape,1.-smoothstep(.90,1.02,slope));
    for(var i=0u;i<4u;i++) {
        let off=post(i).xz;
        let t=dot(d.xz,off)/max(.00001,dot(d.xz,d.xz));
        if t>0. && t<.996 && t*d.y>=-.164 && t*d.y<=.25 {
            let penumbra=.006+.036*(1.-t);
            let width=.031-.016*t*d.y;
            vis*=smoothstep(width-penumbra,width+penumbra,distance(t*d.xz,off));
        }
    }
    let direct=vis*saturate(dot(n,rs_unit(-d)))*(1.+.46*(1.-smoothstep(.09,.30,rr)))/(.032+rr);
    let edge=vec3f(d.x,0,d.z)*(.285/max(.001,radius))-.15*RS_Y-d;
    let spill=(.24+.76*saturate(dot(n,rs_unit(edge))))/(.18+dot(edge,edge));
    let bounce=.06*spill*smoothstep(.08,.18,-d.y)*(1.-smoothstep(.26,.42,-d.y));
    // Scattering off the outer lip reaches the rock even where a straight
    // ray hits the sill. The radius gate leaves the pedestal waist neutral.
    let moss_pool=exp(-1.10*rr)*smoothstep(-.10,.65,n.y)*smoothstep(.24,.46,radius)
                  *smoothstep(-1.10,-.42,d.y)*(1.-smoothstep(-.36,-.12,d.y));
    let power=(direct+bounce+.72*moss_pool)*flicker()*(1.-smoothstep(1.35,3.30,sqrt(rr)));
    return vec3f(1.05,.56,.13)*(2.35*power);
}
fn sway(t:f32)->vec3f {
    return t*t*vec3f(.019*sin(7.4*seconds()+3.*t),.012*sin(9.1*seconds()),.013*cos(6.3*seconds()+2.*t));
}
fn corner(i:u32)->vec2u {
    let j=array(0u,1u,3u,0u,3u,2u)[i%6u];
    return vec2u(j&1u,j>>1u);
}
fn camera()->SrCam {
    let a=smoothstep(0.,1.,loft_params[4].x);
    let b=smoothstep(1.,2.,loft_params[4].x);
    let eye=mix(mix(vec3f(-1.28,1.76,5.45),vec3f(-1.15,1.05,3.18),a),NS_CAM2_EYE,b);
    let aim=mix(mix(vec3f(.16,.81,-1.25),vec3f(.52,1.14,.05),a),vec3f(-.72,1.07,-9.6),b);
    let f=rs_unit(aim-eye);
    let r=rs_unit(cross(f,RS_Y));
    return SrCam(eye,f,r,cross(r,f),tan(radians(21.5-.5*a+3.*b)),resolution().x/resolution().y,.08,55.);
}
fn project(cam:SrCam,p:vec3f)->vec4f {
    let d=p-cam.eye;
    let z=dot(d,cam.fwd);
    let xy=vec2f(dot(d,cam.right)/cam.aspect,dot(d,cam.up))/cam.tan_half_fov;
    return vec4f(xy,(z-cam.near_z)*cam.far_z/(cam.far_z-cam.near_z),z);
}
fn ns_mirror(cam:SrCam)->PmView {
    return pm_view(cam,pm_plane_slope_z(-.022,.08),vec2f(1.12));
}
fn ray(cam:SrCam,uv:vec2f)->vec3f {
    let d=(2.*uv-1.)*cam.tan_half_fov;
    return rs_unit(cam.fwd+cam.right*(cam.aspect*d.x)-cam.up*d.y);
}
fn gap(p:vec3f)->f32 {
    // Project along sunlight onto the riffle datum. The side opening follows
    // the sunward flank of the right redwood, above the bend in the creek.
    let slope=NS_SUN_DIR.xz/NS_SUN_DIR.y;
    let q=p.xz+(.35-p.y)*slope;
    let z=clamp(q.y,-9.46,-5.15);
    let riffle=distance(q,vec2f(ns_creek_x(z),z));
    let flank=q-vec2f(-.81,-5.86);
    let span=vec2f(3.06,2.32);
    let trunk=length(flank-span*saturate(dot(flank,span)/dot(span,span)));
    let fern=distance(q,vec2f(-2.128,2.125)+(.35-.763)*slope);
    return min(fern,min(riffle,1.24*trunk));
}
fn ns_sun_clip(p:vec3f)->vec4f {
    let r=rs_unit(cross(RS_Y,NS_SUN_DIR));
    let d=p-vec3f(-.3,2.,-4.5);
    return vec4f(dot(d,r)/12.,dot(d,cross(NS_SUN_DIR,r))/12.,.5-dot(d,NS_SUN_DIR)/52.,1.);
}
fn shadow(p:vec3f,n:vec3f)->f32 {
    let dim=vec2f(textureDimensions(SunShadow));
    let q=ns_sun_clip(p+(n*.88+NS_SUN_DIR*.37)*(24./dim.x));
    let xy=(.5+vec2f(.5,-.5)*q.xy)*dim;
    if any(xy<vec2f(0)) || any(xy>=dim) { return 1.; }
    // Quadratic B-spline centred on the nearest texel. The departing
    // tap has zero weight and slope where the three-tap window moves.
    let f=fract(xy);
    let lo=.5*(1.-f)*(1.-f);
    let hi=.5*f*f;
    let wx=vec3f(lo.x,1.-lo.x-hi.x,hi.x);
    let wy=vec3f(lo.y,1.-lo.y-hi.y,hi.y);
    let limit=vec2i(dim)-1;
    let x=clamp(vec3i(i32(xy.x))+vec3i(-1,0,1),vec3i(0),vec3i(limit.x));
    var visibility=0.;
    for(var i=0;i<3;i++) {
        let y=clamp(i32(xy.y)+i-1,0,limit.y);
        let z=vec3f(textureLoad(SunShadow,vec2i(x.x,y),0),textureLoad(SunShadow,vec2i(x.y,y),0),
                    textureLoad(SunShadow,vec2i(x.z,y),0));
        visibility+=wy[i]*dot(wx,step(vec3f(q.z),z));
    }
    return visibility;
}

fn ns_creek_x(z:f32)->f32 { return -.74+.68*sin(.39*z+.12)+.18*sin(.77*z-.6); }
fn ns_creek_dx_dz(z:f32)->f32 { return .2652*cos(.39*z+.12)+.1386*cos(.77*z-.6); }
fn ns_creek_half_width(z:f32)->f32 { return 1.47+.19*sin(.47*z+.6)+.22*smoothstep(-2.,4.,z); }
fn ns_water_mean_y(z:f32)->f32 {
    return .08-.022*z+.20*smoothstep(4.8,7.2,-z)+.22*smoothstep(9.6,12.,-z);
}
fn waterline(xz:vec2f)->f32 {
    // The grade curves through both riffles. Interpolate it on the same edges as the Wave mesh.
    let s=(xz.y-WAVE_ORIGIN.y)*10.;
    let z=WAVE_ORIGIN.y+.1*floor(s);
    let datum=mix(ns_water_mean_y(z),ns_water_mean_y(z+.1),fract(s));
    return ri_level(Wave,xz,WAVE_ORIGIN,.05,datum);
}
fn grade(z:f32)->f32 {
    let a=saturate((-z-4.8)/2.4);
    let b=saturate((-z-9.6)/2.4);
    return -.022-.50*a*(1.-a)-.55*b*(1.-b);
}
// Coherent colonies use the same metric fracture field for the skin and the shoots.
fn fault(p:vec3f)->f32 {
    let phase=3.35*p.y+.22*p.x-.18*p.z+.78*(grain3(1.12*p)-.5);
    return 1.-smoothstep(.015,.21,abs(2.*fract(.5*phase)-1.));
}
fn habitat(p:vec3f,n:vec3f,retention:f32)->f32 {
    let h=p.y-ns_water_mean_y(p.z);
    // Keep the seating pad clear while allowing moss on the stone ledges above it.
    let pad=max(smoothstep(.39,.55,distance(p.xz,NS_SHRINE_BASE.xz)),smoothstep(.02,.06,p.y-NS_SHRINE_BASE.y));
    let garden=rs_moss_edge(p,n,h,.43+.25*n.y,.53+.28*exp(-.26*max(h,0.)),pad);
    let colony=.57*grain3(2.75*p+garden.w*.21)+.28*grain3(6.7*p)+.15*garden.w;
    let crack=fault(p);
    let grip=smoothstep(.18,.78,n.y+.29*crack);
    let thrive=.68*colony+.27*grip+.14*crack+.11*garden.z;
    // Splash scour on the two steeper pitches keeps their low crowns broken up.
    let scour=.073*saturate(12.*(-grade(p.z)-.056));
    return retention*garden.x*smoothstep(.455,.750,thrive-scour);
}

struct NsBoulder { center:vec3f, radii:vec3f, yaw:f32 }
fn ns_boulder(id:u32)->NsBoulder {
    switch id {
        case 0u: { return NsBoulder(vec3f(0.84,0.23,0.14),vec3f(1.16,0.55,0.99),0.32); }
        case 1u: { return NsBoulder(vec3f(2.05,0.12,1.62),vec3f(0.93,0.53,0.82),-0.45); }
        case 2u: { return NsBoulder(vec3f(0.53,0.27,-1.24),vec3f(0.86,0.54,0.76),0.68); }
        case 3u: { return NsBoulder(vec3f(-2.73,0.17,2.16),vec3f(1.04,0.65,0.88),-0.28); }
        case 4u: { return NsBoulder(vec3f(-0.8,-0.28,1.85),vec3f(0.39,0.22,0.34),0.51); }
        case 5u: { return NsBoulder(vec3f(-2.19,0.08,-0.53),vec3f(0.56,0.32,0.49),-0.74); }
        case 6u: { return NsBoulder(vec3f(-3.16,0.28,-3.82),vec3f(0.72,0.41,0.57),0.19); }
        case 7u: { return NsBoulder(vec3f(0.49,0.23,-3.75),vec3f(0.89,0.54,0.74),-0.36); }
        case 8u: { return NsBoulder(vec3f(-0.86,0.244,-5.85),vec3f(0.56,0.285,0.46),0.82); }
        case 9u: { return NsBoulder(vec3f(-2.56,0.39,-6.63),vec3f(0.79,0.47,0.68),-0.15); }
        case 10u: { return NsBoulder(vec3f(0.95,0.69,-7.2),vec3f(0.85,0.48,0.69),0.44); }
        case 11u: { return NsBoulder(vec3f(0.6,-0.215,2.94),vec3f(0.34,0.19,0.29),1.15); }
        case 12u: { return NsBoulder(vec3f(-1.81,0.51,-9.63),vec3f(0.84,0.56,0.81),0.22); }
        case 13u: { return NsBoulder(vec3f(1.52,0.62,-10.4),vec3f(0.95,0.53,0.84),-0.58); }
        case 14u: { return NsBoulder(vec3f(-0.62,0.565,-10.55),vec3f(0.55,0.285,0.46),0.35); }
        case 15u: { return NsBoulder(vec3f(-2.07,0.08,3.61),vec3f(0.74,0.41,0.66),0.14); }
        case 16u: { return NsBoulder(vec3f(2.45,1.17,-1.65),vec3f(1.13,0.62,0.94),-0.22); }
        default: { return NsBoulder(vec3f(0.32,0.71,-14.38),vec3f(0.97,0.51,0.92),0.48); }
    }
}

fn valley(xz:vec2f)->f32 {
    let x=xz.x-ns_creek_x(xz.y);
    let d=abs(x)/ns_creek_half_width(xz.y);
    let bank=max(0.,abs(x)-ns_creek_half_width(xz.y));
    let shelf=smoothstep(.57,1.36,d)*(.12+.07*sin(.81*xz.y+1.37*xz.x));
    let relief=.041*sin(dot(xz,vec2f(2.13,-1.81)))+.028*cos(dot(xz,vec2f(4.14,2.79)));
    let ridge=smoothstep(16.75,19.3,-xz.y+.33*cos(2.*x))*(.96+.17*sin(3.*x));
    let hummock=smoothstep(.12,1.6,bank)*(.46*grain3(.94*vec3f(xz,2.1))+.19*grain3(vec3f(xz*3.2,.3))-.34);
    return ns_water_mean_y(xz.y)-.43+.48*smoothstep(.11,1.16,d)+bank*(.36+.046*min(bank,4.2))+shelf+relief+ridge+hummock;
}
struct NsTree { base:vec3f,radius:f32,height:f32 }
fn ns_tree(id:u32)->NsTree {
    let t=array(vec4f(-2.82,.46,.56,17),vec4f(-4.27,-1.74,.53,19),vec4f(-3.91,-5.07,.31,14),
        vec4f(-4.68,-7.24,.38,17),vec4f(-2.37,-8.75,.19,11),vec4f(-2.92,-11.4,.34,4.65),
        vec4f(3.15,1.17,.49,18),vec4f(4.24,-2.27,.39,16),vec4f(1.87,-6.93,.18,12),
        vec4f(4.16,-8.92,.36,16),vec4f(2.42,-12.03,.29,18),vec4f(-2.45,-14.12,.24,14),
        vec4f(.94,-14.83,.19,11),vec4f(-3.92,-16.87,.32,17),vec4f(3.56,-17.5,.28,14),
        vec4f(-.19,-19.05,.24,16),vec4f(.91,-4.85,.46,17),vec4f(3.06,-2.45,.14,9),
        vec4f(1.37,-9.57,.13,10),vec4f(-3.94,-3.05,.12,9))[id];
    return NsTree(vec3f(t.x,valley(t.xy)-.36,t.y),t.z,t.w);
}

// Rest stores position/cover then normal/cavity. Chart starts are (record, pair, sectors, side bands).
const CHARTS=array(
    vec4u(0,0,128,192),       vec4u(24897,24576,32,19), vec4u(29121,28416,16,11),
    vec4u(31809,30720,10,7),  vec4u(41409,38400,96,48), vec4u(60993,57216,48,20),
    vec4u(78657,73344,48,32), vec4u(80337,74928,64,18), vec4u(81681,76144,96,28),
    vec4u(84657,78928,12,8),  vec4u(85185,79360,20,11));
const BED_MIN=vec2f(-8.5,-20);
const BED_SIZE=vec2f(16,27.5);
const ROCKS=array(0u,1u,2u,3u,15u,16u,4u,5u,6u,7u,8u,9u,10u,11u,12u,13u,14u,17u);
const TREES=array(0u,1u,6u,16u,2u,3u,4u,5u,7u,8u,9u,10u,11u,12u,13u,14u,15u,17u,18u,19u,20u);
struct Site { p:vec3f,n:vec3f }
fn address(i:u32)->vec2i { return vec2i(vec2u(2u*(i%256u),i/256u)); }
// Only the open bed needs both endpoints. A closed chart aliases U=1 to
// the U=0 record while preserving the unwrapped UV for interpolation.
fn stride(g:vec4u)->u32 { return g.z+u32(g.x==0u); }
fn count(g:vec4u)->u32 { return stride(g)*(g.w+select(3u,1u,g.x==0u)); }
fn record(g:vec4u,id:u32,ij:vec2u)->u32 {
    return g.x+id*count(g)+ij.x%stride(g)+ij.y*stride(g);
}
fn seated(k:u32,id:u32,uv:vec2f)->Site {
    let g=CHARTS[k];
    let size=g.zw+vec2u(0,u32(k==1u || k==2u)*2u);
    let xy=saturate(uv)*vec2f(size);
    let ij=min(vec2u(xy),size-1u);
    let f=xy-vec2f(ij);
    let a=ij+vec2u(0,u32(k>=4u));
    let b=a+select(vec2u(0,1),vec2u(1,0),f.x>=f.y);
    let index=vec3u(record(g,id,a),record(g,id,b),record(g,id,a+1u));
    let w=vec3f(1.-max(f.x,f.y),abs(f.x-f.y),min(f.x,f.y));
    var s:Site;
    for(var i=0u;i<3u;i++) {
        let px=address(index[i]);
        s.p+=w[i]*textureLoad(Rest,px,0).xyz;
        s.n+=w[i]*textureLoad(Rest,px+vec2i(1,0),0).xyz;
    }
    return Site(s.p,rs_unit(s.n));
}
fn bed(xz:vec2f)->Site { return seated(0u,0u,(xz-BED_MIN)/BED_SIZE); }
fn rock(id:u32,uv:vec2f)->Site {
    if id<4u { return seated(1u,id,uv); }
    if id==15u || id==16u { return seated(1u,id-11u,uv); }
    return seated(2u,select(id-4u,11u,id==17u),uv);
}
fn timber(id:u32,uv:vec2f)->Site {
    if id==20u { return seated(6u,0u,uv); }
    if id<2u || id==6u || id==16u { return seated(4u,select(id,2u+u32(id==16u),id>=2u),uv); }
    return seated(5u,id-2u-u32(id>6u)-u32(id>16u),uv);
}
fn timber_v(id:u32,s:f32)->f32 {
    if id>=2u && id!=6u && id!=16u { return (sqrt(.0484+3.12*s)-.22)/1.56; }
    // Invert s=.14v+.86v³ for the same actual height in GI and grafts.
    let a=.14/(3.*.86);
    return 2.*sqrt(a)*sinh(asinh(s/(2.*.86*a*sqrt(a)))/3.);
}
