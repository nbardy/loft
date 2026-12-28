// Coordinates in metres. +Y up. Camera and light use the same compass.
@group(1) @binding(0) var<storage,read> Controls:array<vec4f>;
const UP=vec3f(0,1,0);
const TURN=6.28318530718;
const CLAY=2u;
const BED=170u;
const SECTION=171u;
const DEPOSITS=149056u;
const TIMBER=172u;
const BLADE=65536u;
const BARK=32768u;
fn woody(tag:u32)->bool {return tag==TIMBER || (tag>=BARK && tag<BLADE);}
fn trunk_code(radius:f32,span:f32)->u32 {
    let x=u32(round(clamp(radius*400.,0.,127.)));
    let y=u32(round(clamp(span*25.5,0.,255.)));
    return BARK+(x<<8u)+y;
}
const HERO_RES=80u;
const HERO_RADIUS=vec3f(.86,.48,.63);
const HERO_CENTRE=vec3f(0.,.317,0.);

fn studio()->u32 {return u32(round(Controls[0].x));}
fn sample_mode()->u32 {return u32(round(Controls[5].x));}
fn seed_of_bank()->u32 {return u32(round(Controls[1].x));}
fn level()->f32 {return Controls[1].y;}
fn clock_s()->f32 {return Controls[1].z;}
fn safe_unit(v:vec3f)->vec3f {return v*inverseSqrt(max(1e-18,dot(v,v)));}
fn compass(degrees:vec2f)->vec3f {
    let a=degrees*(TURN/360.);
    return vec3f(sin(a.x)*cos(a.y),sin(a.y),cos(a.x)*cos(a.y));
}
fn rand(k:u32)->f32 {
    var a=k*747796405u+2891336453u;
    a=((a>>((a>>28u)+4u))^a)*277803737u;
    return f32((a>>22u)^a)/4294967296.;
}
fn polar(a:f32)->vec2f {return vec2f(cos(a),sin(a));}
fn horizontal(d:vec2f,y:f32)->vec3f {return vec3f(d.x,y,d.y);}
fn quad(i:u32)->vec2f {
    let k=i%6u;
    return vec2f(f32(k==1u || k==2u || k==4u),f32(k==2u || k>=4u));
}
fn yaw_matrix(yaw:f32)->mat3x3f {
    let x=horizontal(polar(yaw),0.);
    return mat3x3f(x,UP,cross(x,UP));
}
fn oct(v:vec3f)->vec2f {
    let n=v/max(1e-10,dot(abs(v),vec3f(1)));
    return select(n.xy,(1.-abs(n.yx))*select(vec2f(-1),vec2f(1),n.xy>=vec2f(0)),n.z<0.);
}
fn un_oct(q:vec2f)->vec3f {
    let h=1.-abs(q.x)-abs(q.y);
    return normalize(vec3f(q+select(vec2f(1),vec2f(-1),q>=vec2f(0))*max(-h,0.),h));
}

struct BankVertex { pos:vec4f, data:vec4f }
// Six words per submitted vertex. Keep the positions at full precision
// so a root computed from the triangle cannot drift on a moving camera.
struct Vertex { x:f32, y:f32, z:f32, tag:u32, normal:u32, chart:u32 }
fn pack_vertex(v:BankVertex)->Vertex {
    return Vertex(v.pos.x,v.pos.y,v.pos.z,u32(v.pos.w),pack2x16snorm(v.data.xy),pack2x16unorm(v.data.zw));
}
fn position(v:Vertex)->vec3f {return vec3f(v.x,v.y,v.z);}
fn normal_of(v:Vertex)->vec3f {return un_oct(unpack2x16snorm(v.normal));}
struct Root { pos:vec4f, axis:vec4f }
struct Stone { centre:vec3f, size:vec3f, yaw:f32, key:u32 }
fn shore(xz:vec2f)->f32 {
    if wilderness() {return valley_floor(xz);}
    let x=xz.x;let z=xz.y;
    let beach=x+.36*z-.21*cos(2.5*z)+.093*cos(4.1*x+1.3*z);
    let bar=exp(-.72*dot(xz-vec2f(.68,.49),xz-vec2f(.68,.49)));
    let border=1.48*max(0.,-x-1.59)+.44*max(0.,x-1.09);
    let far=clamp((-.84-z)*.54,0.,1.);
    return -.28+.26*bar+.142*beach+.135*far+border
        +.024*sin(8.7*x+2.3*z)*sin(6.3*z-1.4*x)+.011*cos(22.*x+16.5*z);
}
fn stone(id:u32)->Stone {
    if wilderness() {return valley_stone(id);}
    let seed=seed_of_bank();
    if id==1u {return Stone(HERO_CENTRE,HERO_RADIUS,0.,seed);}
    let k=seed+id*641u;
    if id<10u {
        // A piece displaced along strike, then several separate shelves.
        let centres=array<vec3f,8>(vec3f(-.73,.088,-.02),vec3f(.82,.122,.117),
            vec3f(.49,.265,-.49),vec3f(1.42,.41,-.57),vec3f(-1.9,.23,-.92),
            vec3f(-1.17,.218,-1.94),vec3f(.61,.27,-2.7),vec3f(-2.1,.18,1.15));
        let axes=array<vec3f,8>(vec3f(.46,.255,.453),vec3f(.32,.223,.426),
            vec3f(.532,.411,.562),vec3f(.735,.662,.778),vec3f(.783,.592,.744),
            vec3f(.556,.456,.638),vec3f(.948,.782,.818),vec3f(.671,.506,.728));
        return Stone(centres[id-2u],axes[id-2u],(rand(k+318u)-.5)*1.41,k);
    }
    if id>=173u {
        let xz=vec2f(-4.86+1.26*f32(id-173u),-4.78+rand(k+1u)*.65);
        let radii=vec3f(.94+rand(k+4u)*.7,1.63+1.51*rand(k+2u),1.02+rand(k+3u));
        return Stone(horizontal(xz,.44*radii.y),radii,.9*rand(k),k);
    }
    let pebble=id>=42u;
    let a=rand(k)*TURN;
    let d=polar(a);
    let r=select(.15+.12*rand(k+1u),.018+.065*pow(rand(k+1u),2.),pebble);
    var xz=d*vec2f(1.32,.97)*(.61+.74*rand(k+2u));
    if pebble {
        let edge=vec2f(.63+.58*cos(1.46*a),.542+.25*sin(a));
        xz=mix(xz,edge,.57*step(.42,rand(k+23u)));
    }
    let axes=r*vec3f(1.,.31+.59*rand(k+3u),.47+.53*rand(k+4u));
    return Stone(horizontal(xz,shore(xz)+axes.y*(.12+.53*rand(k+5u))),axes,
        2.91*rand(k+6u),k);
}

// The wide scene fits in a 32.768 m cube. A 20-bit fixed-point coordinate
// steps by 31.25 micrometres. Capabilities left in the other four fields
// are twelve bits per octahedral coordinate, eleven per UV axis and
// twenty-two for the tag. Losing the high bits would turn flowers and
// aquatic leaves into opaque rocks or empty triangles.
// Keep the near study in the full-precision table for millimetre closeups.
fn pack_bank(v:BankVertex)->vec4u {
    let xyz=vec3u(round((v.pos.xyz+16.384)*32000.));
    let code=vec4u(xyz,u32(v.pos.w));
    let uv=vec4f(.5+.5*v.data.xy,v.data.zw);
    let upper=vec4u(round(saturate(uv)*vec4f(4095.,4095.,2047.,2047.)));
    let high=code.w>>20u;
    return (code&vec4u(1048575u))|(upper<<vec4u(20u))|vec4u(0u,0u,high<<31u,high<<30u);
}
fn unpack_bank(bits:vec4u)->Vertex {
    let code=bits&vec4u(1048575u);
    let p=vec3f(code.xyz)*(1./32000.)-16.384;
    let top=bits>>vec4u(20u);
    let uv=vec4f(top&vec4u(4095u,4095u,2047u,2047u))/vec4f(4095.,4095.,2047.,2047.);
    let high=(bits.z>>31u)|((bits.w>>30u)&2u);
    return Vertex(p.x,p.y,p.z,code.w|(high<<20u),pack2x16snorm(uv.xy*2.-1.),pack2x16unorm(uv.zw));
}
