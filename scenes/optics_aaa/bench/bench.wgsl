// SPDX-License-Identifier: Apache-2.0
// All distances in millimetres except the light-wrap depth attachment.
//@import "../../../stdlib/materials/edge_optics.wgsl" as eo
//@import "../../../stdlib/materials/glass.wgsl" as glass
//@import "../../../stdlib/render/caustic_splat.wgsl" as cs

@group(3) @binding(0) var BeautyOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(1) var GuideOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(2) var Image: texture_2d<f32>;
@group(3) @binding(3) var EdgeDfg: texture_2d<f32>;
@group(3) @binding(4) var MeanOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(5) var Means: texture_2d<f32>;
@group(3) @binding(6) var GuideIn: texture_2d<f32>;

override SPP: u32 = 96u;
override ONLY_CAUSTIC: u32 = 0u;

const CUT = vec3f(31.,26.,57.);
const UP = vec3f(0.,1.,0.);
const PI = 3.14159265;
const FAR = 4000.;
const TABLE = 1u;
const GEM = 2u;
const STEEL = 3u;
const BRASS = 4u;
const COPPER = 5u;
const SEAL = 6u;
const BLOCK = 7u;
const DIFFUSER = 8u;

struct Hit { t:f32, normal:vec3f, id:u32, radius:f32 }

fn hash(i:u32) -> f32 {
    var x = i * 747796405u + 2891336453u;
    x = ((x >> ((x >> 28u) + 4u)) ^ x) * 277803737u;
    return f32((x >> 22u) ^ x) * 2.328306437e-10;
}

fn noise(q:vec2f) -> f32 {
    let ij = vec2u(vec2i(floor(q)));
    let i = ij.x + ij.y*68473u;
    let t = smoothstep(vec2f(0.),vec2f(1.),fract(q));
    return mix(mix(hash(i),hash(i+1u),t.x),mix(hash(i+68473u),hash(i+68474u),t.x),t.y);
}

// Clip with paired opposite support planes. The same planar cut, including
// both step facets, governs entrance, internal reflection and projection.
fn gem_hit(origin:vec3f,d:vec3f,inside:bool) -> Hit {
    let o = origin-CUT;
    var lo = -FAR;
    var hi = FAR;
    var face = vec3f(0.);
    var back = vec3f(0.);
    for (var j=0u; j<11u; j++) {
        let plane = array<vec4f,11>(
            vec4f(1,0,0,29),vec4f(0,1,0,26),vec4f(0,0,1,22),
            vec4f(1,0,1,42),vec4f(-1,0,1,42),
            vec4f(1,1,0,48),vec4f(-1,1,0,48),
            vec4f(0,1,1,41),vec4f(0,-1,1,41),
            vec4f(0,.32,1,25),vec4f(0,-.32,1,25)
        )[j];
        let h = dot(plane.xyz,d);
        let n = select(plane.xyz,-plane.xyz,h>0.);
        let v = max(abs(h),1e-9);
        let a = (dot(n,o)-plane.w)/v;
        let b = (dot(n,o)+plane.w)/v;
        if a>lo { lo=a; face=n; }
        if b<hi { hi=b; back=n; }
    }
    let t = select(lo,hi,inside);
    return Hit(select(FAR,t,hi>lo && t>.001),normalize(select(face,back,inside)),GEM,0.);
}

fn chart(p:vec3f) -> vec2f {
    return (p.xy-vec2f(18.,0.))/vec2f(64.,60.);
}

fn sigma() -> vec3f {
    return glass::glass_sigma_from_color(vec3f(.019,.76,.23),.032);
}

// Only this collimator contributes transmitted direct flux to the chart.
// Studio lights and diffuse returns in the eye pass never sample the beam.
@compute @workgroup_size(64)
fn photons(@builtin(global_invocation_id) i:vec3u) {
    let nm = cs::wavelength(i.x);
    let eta = glass::glass_cauchy_ior(1.61,42.,nm);
    // Scramble the film lattice so each wavelength covers the full aperture.
    let k = i.x>>8u;
    let u = (vec2f(f32(k%128u),f32(k/128u))+vec2f(hash(i.x),hash(i.x+3117u)))/vec2f(128,64);
    let divergence = vec2f(hash(i.x+912131u),hash(i.x+59319u))-.5;
    var d = normalize(vec3f(vec2f(.675,-.126)+.05*divergence,-1.));
    var o = vec3f(vec2f(19.,28.8)+(u-.5)*vec2f(27.,25.),79.)-65.*d;
    // Circular condenser stop with a soft penumbra, projected obliquely.
    let iris = length((u-.5)*2.+vec2f((u.y-.5)*.81,0.));
    var power = vec3f(1.-smoothstep(.2,.92,iris));
    for (var j=0; j<7; j++) {
        let inside = j>0;
        let h = gem_hit(o,d,inside);
        if h.t>=FAR { return; }
        o += d*h.t;
        if inside { power *= glass::glass_beer_lambert(sigma(),h.t*.001); }
        let event = cs::interface_ray(d,h.normal,select(1.,eta,inside),select(eta,1.,inside));
        d = event.xyz;
        if event.w<0. { continue; }
        power *= event.w;
        if inside {
            if d.z<-.0001 {
                let p = o+d*((4.-o.z)/d.z);
                let uv = chart(p);
                if all(uv>vec2f(0.)) && all(uv<vec2f(1.)) { cs::deposit(uv,nm,power); }
            }
            return;
        }
    }
}

// Cosine integral once for each roughness, independent of view.
@compute @workgroup_size(8,1)
fn means(@builtin(global_invocation_id) id:vec3u) {
    let e = eo::edge_dfg_mean(EdgeDfg,f32(id.x)/127.);
    textureStore(MeanOut,vec2i(id.xy),vec4f(e));
}

// The mounting stock is 190 by 61 by 48. Cut the counterbores through
// the front then mill a rounded slot between the two left bores.
fn stock(p:vec3f) -> f32 {
    let q = abs(p-vec3f(-3.,30.5,-20.));
    let box = q-vec3f(95.,30.5,24.);
    let bevel = max(box.x+box.z,max(box.y+box.z,box.x+box.y));
    var dist = max(max(box.x,max(box.y,box.z)),(bevel+4.)*.707107);
    let bore = length(vec2f(min(abs(abs(p.x+3.)-78.),abs(p.x+10.)),p.y-30.))-5.;
    let recess = max(bore-3.,-.5-p.z);
    let mouth = (bore-3.+2.8-p.z)*.707107;
    dist = max(dist,-min(bore,min(recess,mouth)));
    let slot = length(vec2f(max(abs(p.x+46.)-13.,0.),p.y-30.))-6.;
    return max(dist,-max(slot,-p.z-10.));
}

fn block_hit(o:vec3f,d:vec3f,prev:Hit) -> Hit {
    let inv = sign(d)/max(abs(d),vec3f(1e-8));
    let a = (vec3f(-98.,0.,-44.)-o)*inv;
    let b = (vec3f(92.,61.,4.)-o)*inv;
    let l = min(a,b);
    let r = max(a,b);
    var t = max(.009,max(l.x,max(l.y,l.z)));
    let end = min(prev.t,min(r.x,min(r.y,r.z)));
    for (var k=0;k<50;k++) {
        if t>end+.0001 { break; }
        let p = o+d*t;
        let s = stock(p);
        if s<.003 {
            let x = vec3f(.16,0.,0.);
            let n = normalize(vec3f(stock(p+x)-stock(p-x),stock(p+x.yxz)-stock(p-x.yxz),stock(p+x.yzx)-stock(p-x.yzx)));
            return Hit(t,n,BLOCK,0.);
        }
        t += s;
    }
    return prev;
}

// Closed annulus. Both lips, the blackened bore and the seat have a real
// silhouette at grazing angles. The lip normal rolls over the last .26 mm.
fn turned(o:vec3f,d:vec3f,r:f32,inner:f32,lo:f32,hi:f32,id:u32,prev:Hit) -> Hit {
    var best=prev;
    let a = max(dot(d.xz,d.xz),1e-8);
    let b = dot(o.xz,d.xz);
    let c = dot(o.xz,o.xz);
    let disc = b*b-a*(c-r*r);
    if disc<=0. { return best; }
    let t0 = (-b-sqrt(disc))/a;
    let t1 = (-b+sqrt(disc))/a;
    if t1<=.002 || t0>=best.t { return best; }
    let f = b*b-a*(c-inner*inner);
    let e = sqrt(max(f,0.));
    let dy = select(d.y,.000001,abs(d.y)<.000001);
    let ts = array<f32,6>(t0,t1,(-b-e)/a,(-b+e)/a,(lo-o.y)/dy,(hi-o.y)/dy);
    for (var j=0;j<6;j++) {
        let t=ts[j];
        if t<=.002 || t>=best.t { continue; }
        let p=o+t*d;
        let m=length(p.xz);
        if j<4 && (p.y<lo || p.y>hi) { continue; }
        if (j==2 || j==3) && f<=0. { continue; }
        if j>=4 && (m<inner || m>r) { continue; }
        let edge = vec2f(min(r-m,m-inner),min(hi-p.y,p.y-lo));
        let radial = normalize(vec3f(p.x,0.,p.z))*select(-1.,1.,m>(r+inner)*.5);
        let cap = UP*select(-1.,1.,p.y>(hi+lo)*.5);
        let n = normalize(radial*saturate(1.-edge.x/.26)+cap*saturate(1.-edge.y/.26));
        best=Hit(t,n,id,r);
    }
    return best;
}

fn scene(o:vec3f,d:vec3f,inside:bool,flags:bool) -> Hit {
    let gem = gem_hit(o,d,inside);
    if inside { return gem; }
    var hit = Hit(FAR,UP,0u,0.);
    if d.y<-.0001 && o.y>0. { hit=Hit(-o.y/d.y,UP,TABLE,0.); }
    if gem.t<min(hit.t,FAR) { hit=gem; }
    // Two close diffusers terminate reflected rays before they hit the floor.
    // Reflection cards are excluded from primary rays and the key's shadow test.
    let side=(select(-164.,164.,d.x>0.)-o.x)/max(abs(d.x),.0001)*sign(d.x);
    let front=(155.-o.z)/max(d.z,.0001);
    if flags && side>0. && side<hit.t {
        let p=o+d*side;
        if abs(p.z)<146. && p.y<220. { hit=Hit(side,UP,DIFFUSER,0.); }
    }
    if flags && front>0. && front<hit.t && d.z>0. {
        let p=o+d*front;
        if abs(p.x)<165. && p.y<220. { hit=Hit(front,UP,DIFFUSER,0.); }
    }
    hit = block_hit(o,d,hit);
    if (o.y<61. && d.y<=0.) || (o.y>128. && d.y>=0.) { return hit; }
    for (var j=0u;j<4u;j++) {
        let size = array<vec3f,4>(vec3f(-68.,16.,128.),vec3f(-25.,12.,114.),vec3f(10.,8.,105.),vec3f(37.,4.5,98.))[j];
        let q = o-vec3f(size.x,0.,-20.);
        let r = size.y;
        let h = size.z;
        let id = array<u32,4>(STEEL,BRASS,COPPER,STEEL)[j];
        let dist = q.x*d.z-q.z*d.x;
        if dist*dist>(r+5.)*(r+5.)*dot(d.xz,d.xz) { continue; }
        hit=turned(q,d,r,r*.72,61.,h,id,hit);
        hit=turned(q,d,r+4.5,r,61.,64.,SEAL,hit);
        hit=turned(q,d,r+3.,r,64.,70.,SEAL,hit);
        hit=turned(q,d,r+3.2,r,66.,67.1,id,hit);
        hit=turned(q,d,r+1.2,r,h-7.,h-4.,id,hit);
    }
    return hit;
}

// Meter-wide flags split the two standing softboxes. A warm diffusion
// strip hangs behind the assembly, just above the horizon.
fn card(p:vec2f,size:vec2f,blur:f32) -> f32 {
    let q=abs(p)-size;
    return 1.-smoothstep(-blur,blur,max(q.x,q.y));
}

fn studio(p:vec3f,v:vec3f,blur:f32) -> vec3f {
    let wall = p+v*((select(-300.,315.,v.x>0.)-p.x)/max(abs(v.x),.001)*sign(v.x));
    let far = p+v*((select(-340.,380.,v.z>0.)-p.z)/max(abs(v.z),.001)*sign(v.z));
    let ceil = p+v*((325.-p.y)/max(v.y,.001));
    var l = vec3f(.012,.016,.024)+vec3f(.055,.06,.068)*saturate(.4+v.y);
    if v.x<0. {
        l += vec3f(2.7,3.25,3.85)*card(wall.zy-vec2f(105.,150.),vec2f(106,205),blur);
        l += vec3f(1.6,2.,2.3)*card(wall.zy-vec2f(-75.,150.),vec2f(16,205),blur);
    } else {
        l += vec3f(2.8,1.85,1.1)*card(wall.zy-vec2f(-60.,150.),vec2f(68,205),blur);
        l += vec3f(.42,.53,.65)*card(wall.zy-vec2f(145.,150.),vec2f(100,205),blur);
    }
    if v.z<0. {
        l += vec3f(2.95,2.04,1.28)*card(far.xy-vec2f(-155.,216.),vec2f(225,33),blur);
        l += vec3f(.82,1.2,1.45)*card(far.xy-vec2f(130,42),vec2f(105,130),blur);
    } else {
        l += vec3f(.78,.75,.7)*card(far.xy-vec2f(-130.,130.),vec2f(44.,175.),blur);
    }
    if v.y>0. {
        l += vec3f(1.28,1.44,1.66)*card(ceil.xz-vec2f(25.,-85.),vec2f(160,90),blur);
    }
    return l;
}

fn panel(p:vec3f,blur:f32) -> vec3f {
    let t=saturate(p.y*.006);
    if p.z>150. {
        let arc=vec3f(.44,.48,.53)*exp(-abs(p.x+90.)*.012);
        return arc+vec3f(1.35,1.29,1.15)*card(vec2f(p.x+129.,0.),vec2f(14.,160.),blur)
            +vec3f(.34,.36,.38)*card(vec2f(p.x-65.,0.),vec2f(27.,160.),blur);
    }
    if p.x<0. {
        let strip=card(vec2f(p.z+99.,0.),vec2f(9.,140.),blur);
        let main=card(vec2f(p.z-31.,0.),vec2f(59.,140.),blur);
        let falloff=saturate(1.-(p.z+10.)*.008);
        return (.67+.33*t)*vec3f(1.9,2.32,2.76)*(strip+main*falloff)+.025;
    }
    let warm=card(vec2f(p.z-30.,0.),vec2f(23.,140.),blur);
    let fill=card(vec2f(p.z+79.,0.),vec2f(38.,140.),blur);
    return (.42+.58*t)*vec3f(2.7,1.86,1.12)*warm+vec3f(.44,.52,.68)*fill+.022;
}

fn visibility(p:vec3f,d:vec3f) -> f32 {
    let hit=scene(p,d,false,false);
    return select(0.,1.,hit.t>=FAR || hit.id==DIFFUSER);
}

fn ceramic(p:vec3f) -> vec3f {
    let q=p.xz/20.;
    let a=abs(fract(q)-.5);
    let edge=max(a.x,a.y);
    let white = fract(dot(floor(q),vec2f(.5)))>.25;
    let stone = noise(p.xz*vec2f(.13,.35))-.5;
    let pore = noise(p.xz*3.)-.5;
    let glaze = vec3f(.63,.576,.495)*(1.+.06*stone+.13*pore);
    let slate = vec3f(.05,.063,.08)*(1.+.44*stone+.31*pore);
    let inlay = select(slate,glaze,white && max(abs(p.x),abs(p.z))<140.);
    let seam = smoothstep(.486,.5,edge)*(1.-smoothstep(139.,141.,max(abs(p.x),abs(p.z))));
    return mix(inlay,vec3f(.016),seam);
}

fn metal_color(id:u32) -> vec3f {
    switch id {
        case BRASS: { return vec3f(.88,.61,.25); }
        case COPPER: { return vec3f(.94,.42,.22); }
        case SEAL: { return vec3f(.086,.092,.11); }
        case BLOCK: { return vec3f(.39,.424,.455); }
        default: { return vec3f(.59,.62,.68); }
    }
}

// Laser blackening on the face. A pair of half-depth hash marks separates
// the 50 mm gauge into centimetres and millimetres.
fn engraved(p:vec2f) -> f32 {
    let x=p.x+71.;
    let i=round(x);
    let tick=select(2.,4.,i%5.==0.)+select(0.,2.,i%10.==0.);
    let line=abs(x-i);
    let hashmark=select(0.,1.-smoothstep(.092,.166,line),i>=0. && i<=50. && p.y<=49. && p.y>=49.-tick);
    let rule=select(0.,1.-smoothstep(.043,.14,abs(p.y-49.)),i>=0. && i<=50.);
    return max(hashmark,rule);
}

fn projected(p:vec3f) -> vec3f {
    let uv=chart(p);
    var c=vec3f(0.);
    // Average over the footprint of the brushed face before gamut mapping.
    for (var j=0;j<9;j++) {
        c += cs::irradiance(uv+vec2f(f32(j%3)-1.,f32(j/3)-1.)*.0025,12500.,3840.,2097152u);
    }
    return c/9.;
}

struct Exposure { color:vec3f, depth:f32, n:vec3f }

fn path(eye:vec3f,ray:vec3f,seed:u32,s:u32,cone:f32,fast:bool,rotation:f32) -> Exposure {
    var o=eye;
    var d=ray;
    var l=vec3f(0.);
    var w=vec3f(1.);
    var medium=false;
    var depth=0.;
    var normal=vec3f(0.);
    let lambda=glass::glass_hero_wavelength_nm(fract(f32(s)*.618033989+hash(seed)));
    let eta=glass::glass_cauchy_ior(1.61,42.,select(lambda,550.,fast));
    var width=0.;
    var spread=cone;
    var bounce=0u;
    for (var j=0u;j<12u;j++) {
        let h=scene(o,d,medium,j>0u);
        if h.id==0u {
            if ONLY_CAUSTIC==0u { l += w*studio(o,d,select(5.,max(7.,spread*460.),fast)); }
            break;
        }
        width+=spread*h.t;
        let p=o+h.t*d;
        let n=h.normal;
        if j==0u {
            depth=h.t*.001;
            // Mark only the rough fast receiver for reflection filtering.
            normal=n*select(1.,2.,fast && h.id==BLOCK);
        }
        let salt=seed+283u*j;
        let u=fract(vec2f(hash(salt+23u),hash(salt+51u))+f32(s)*vec2f(.75487766,.56984029));
        let v=hash(salt+93u+s*1471u);
        if h.id==DIFFUSER {
            if ONLY_CAUSTIC==0u { l+=w*panel(p,select(3.,6.+spread*150.,fast)); }
            break;
        }
        if h.id==GEM {
            if medium { w*=glass::glass_beer_lambert(sigma(),h.t*.001); }
            let before=select(1.,eta,medium);
            let after=select(eta,1.,medium);
            if fast {
                let sn=glass::glass_refract_dir(-d,n,before,after);
                if sn.is_tir==1u { d=reflect(d,n); }
                else {
                    if ONLY_CAUSTIC==0u && !medium {
                        let reflected=reflect(d,n);
                        var card_rgb=studio(p,reflected,9.);
                        // The polished table facet can see the tube mouths.
                        if n.y>.9 {
                            let rim=scene(p+reflected*.01,reflected,false,true);
                            if rim.id>=STEEL && rim.id<=BLOCK {
                                let r=reflect(reflected,rim.normal);
                                card_rgb=metal_color(rim.id)*studio(p+reflected*rim.t,r,14.);
                            }
                        }
                        l+=w*sn.fresnel*card_rgb;
                    }
                    d=sn.wt;
                    w*=1.-sn.fresnel;
                    medium=!medium;
                }
            } else {
                let frame=eo::edge_orthonormal_frame(n,UP);
                let event=glass::sample_glass_bsdf(transpose(frame)*(-d),before,after,vec2f(0.),
                    glass::GLASS_TRANSPORT_RADIANCE,vec3f(u,v));
                d=frame*event.wi;
                w*=event.weight;
                if event.event==glass::GLASS_EVENT_DELTA_TRANSMIT { medium=!medium; }
            }
            o=p+d*.003;
            continue;
        }
        o=p+n*.012;
        if h.id==TABLE {
            let footprint=select(width*1.8,0.,!fast || bounce==0u);
            let albedo=mix(ceramic(p),vec3f(.275,.261,.249),smoothstep(1.8,11.,footprint));
            let fade=exp(-dot(p.xz,p.xz)/46000.);
            let backlight=vec3f(.036,.063,.092)*exp(-abs(p.z+255.)/180.-abs(p.x+130.)/210.);
            let light=normalize(vec3f(-.6,.97,.45)+vec3f(u.x-.5,0.,u.y-.5)*.47);
            let sun=visibility(o,light);
            let gap=max(stock(p),0.);
            let contact=(.38+.62*smoothstep(0.,16.,gap))*(.46+.54*smoothstep(22.,40.,length(p.xz-CUT.xz)));
            if ONLY_CAUSTIC==0u {
                l+=w*backlight+w*fade*contact*(albedo*(vec3f(.52,.57,.67)*sun+.095)+.018*studio(p,reflect(d,n),108.));
            }
            if fast { break; }
            // Cosine-weighted diffuse continuation. Direct key above and
            // flags in studio() are distinct sources.
            let phi=u.x*6.2831853;
            d=vec3f(cos(phi)*sqrt(u.y),sqrt(1.-u.y),sin(phi)*sqrt(u.y));
            w*=albedo*fade*.32;
            spread=.55;
        } else {
            let base=metal_color(h.id);
            let f0=eo::edge_gulbrandsen_nk_rgb(base,vec3f(.82,.86,.95));
            let brush=h.id==BLOCK;
            if brush && p.z>3.99 {
                let ink=engraved(p.xy);
                w*=1.-.93*ink;
                // A change of guide length protects engraved ticks from
                // broadening with the neighbouring rough reflections.
                if fast && j==0u { normal*=1.+ink*.75; }
            }
            if h.id>=STEEL && h.id<=COPPER && abs(n.y)<.5 && p.y>71. {
                let band=abs(p.y-75.);
                let cut=abs(fract(band/.96)-.5)*.96;
                w*=1.-.62*(1.-smoothstep(.082,.166,cut))*(1.-smoothstep(1.85,2.1,band));
            }
            let xy=select(vec2f(p.x+p.z,p.y-61.),vec2f(p.x,p.y+p.z),brush);
            let cuts=noise(xy*vec2f(.065,4.6))-.5;
            let land=noise(xy*vec2f(.018,.91))-.5;
            let grooves=cuts*.7+land*.3;
            let gg=normalize(n+select(UP,vec3f(0.,1.,.3),brush)*grooves*.044);
            let axes=eo::edge_orthonormal_frame(gg,UP);
            let rough=select(.172,.321,brush)+.105*grooves;
            let alpha=rough*rough;
            let curv=select(0.,1./max(h.radius,.5),!brush);
            let shape=EdgeShapeOp(vec4f(0.,0.,0.,curv),1u,0u,0u,0u);
            let filt=eo::edge_ray_cone_footprint(vec2f(alpha*1.18,alpha*.79),gg,axes[0],axes[1],d,width,shape,.5,.22);
            let frame=mat3x3f(filt.major_tangent,filt.bitangent,gg);
            let wo=transpose(frame)*(-d);
            let mu=max(wo.z,.001);
            let mean=textureLoad(Means,vec2i(i32(round(rough*127.)),0),0).x;
            let ms=eo::edge_ggx_kulla_conty_dfg(EdgeDfg,mu,.72,rough,mean,eo::edge_fresnel_avg_schlick(base));
            if ONLY_CAUSTIC==0u {
                l+=w*(ms*.81+base*select(.019,.038,brush))*(1.+.37*grooves);
            }
            // The grit-blasted front carries a diffuse oxide component.
            if brush && abs(p.z-4.)<.006 && n.z>.98 {
                l+=w*projected(p)*(.16/PI)*(1.+.42*grooves);
            }
            if fast {
                // Reuse four camera strata for four visible GGX normals.
                // Rotate on the brushed face where neighbours share a
                // tangent plane. Lock cylindrical strata to steady the rims.
                let rotate=select(.27,rotation,brush);
                let radius=select(.42,.98,brush);
                let xi=vec2f(fract(rotate+f32(s)*.25),radius*(.1+.25*f32((s*3u)%4u)));
                let m=glass::glass_sample_vndf(wo,filt.alpha_xy,xi);
                let wi=reflect(-wo,m);
                if wi.z<=0. { break; }
                d=frame*wi;
                w*=eo::edge_conductor_fresnel_rgb(dot(m,wo),f0.n,f0.k)*(1.+.21*grooves);
                spread=max(spread,alpha);
                // Hemispheric fill for tails outside the four GGX strata.
                if ONLY_CAUSTIC==0u && brush {
                    l+=w*.062;
                    w*=.76;
                }
            } else {
                let m=glass::glass_sample_vndf(wo,filt.alpha_xy,u);
                let wi=reflect(-wo,m);
                if wi.z<=0. { break; }
                d=frame*wi;
                w*=eo::edge_conductor_fresnel_rgb(dot(m,wo),f0.n,f0.k)*glass::glass_g2_over_g1(wo,wi,filt.alpha_xy);
                spread=max(spread,alpha*.32);
            }
            if dot(d,n)<=0. { break; }
        }
        bounce++;
        if fast && bounce>=2u {
            if ONLY_CAUSTIC==0u { l+=w*studio(o,d,spread*440.); }
            break;
        }
        if j>=4u {
            let keep=clamp(max(w.x,max(w.y,w.z)),.1,.95);
            if v>=keep { break; }
            w/=keep;
        }
    }
    return Exposure(l,depth,normal);
}

@compute @workgroup_size(8,8)
fn camera(@builtin(global_invocation_id) id:vec3u) {
    let size=textureDimensions(BeautyOut);
    if any(id.xy>=size) { return; }
    let eye=vec3f(175.,184.,393.);
    let fwd=normalize(vec3f(0.,50.,6.)-eye);
    let right=normalize(cross(fwd,UP));
    let up=cross(right,fwd);
    let scale=2./(4.7*f32(size.y));
    var rgb=vec3f(0.);
    var guide=vec4f(0.);
    let seed=(id.x+size.x*id.y)*1693u;
    for (var s=0u;s<SPP;s++) {
        var off=fract(f32(s)*vec2f(.61803399,.41421356)+vec2f(hash(seed+2u),hash(seed+3u)));
        if SPP==4u {
            off=array<vec2f,4>(vec2f(.125,.375),vec2f(.375,.875),vec2f(.625,.125),vec2f(.875,.625))[s];
        }
        let q=(vec2f(id.xy)+off-.5*vec2f(size))*scale;
        let d=normalize(fwd+q.x*right-q.y*up);
        let a=6.2831853*fract(f32(s)*.75487766+hash(seed+73u));
        let r=1.3*sqrt(fract(f32(s)*.56984029+hash(seed+79u)));
        var lens=r*(cos(a)*right+sin(a)*up);
        if SPP==4u { lens=right*(off.y-.5)+up*(off.x-.5); }
        let focus=d*(428./dot(d,fwd));
        let rotation=fract(dot(vec2f(id.xy),vec2f(.75487766,.56984029)));
        let sample=path(eye+lens,normalize(focus-lens),seed,s,scale,SPP==4u,rotation);
        rgb+=sample.color;
        if s==0u { guide=vec4f(sample.n,sample.depth*dot(fwd,d)); }
    }
    textureStore(BeautyOut,vec2i(id.xy),vec4f(rgb/f32(SPP),1.));
    textureStore(GuideOut,vec2i(id.xy),guide);
}

@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0.,1.);
}

@fragment fn print_film(@builtin(position) p:vec4f) -> @location(0) vec4f {
    let px=vec2i(p.xy);
    let dims=vec2i(textureDimensions(Image));
    let src=textureLoad(Image,px,0).rgb;
    let center=textureLoad(GuideIn,px,0);
    var sum=vec3f(0.);
    var norm=0.;
    let rough=length(center.xyz)>1.5;
    let reach=select(2,4,rough);
    for (var j=-reach;j<=reach;j++) {
        for (var i=-reach;i<=reach;i++) {
            let pos=clamp(px+vec2i(i,j),vec2i(0),dims-1);
            let g=textureLoad(GuideIn,pos,0);
            let v=textureLoad(Image,pos,0).rgb;
            let delta=(v-src)/(.16+abs(src)*.54);
            let spatial=select(.28,.135,rough);
            let range=select(.088,.021,rough);
            let weight=exp(-spatial*f32(i*i+j*j)-range*dot(delta,delta)-12.*length(g.xyz-center.xyz)-340.*abs(g.w-center.w));
            sum+=v*weight;
            norm+=weight;
        }
    }
    let uv=p.xy/vec2f(dims)-.5;
    let x=max(vec3f(0.),mix(src,sum/norm,select(.88,.956,rough))*.87*exp(-.77*dot(uv,uv)));
    let mapped=x*(2.51*x+.03)/(x*(2.43*x+.59)+.14);
    return vec4f(saturate(mapped),1.);
}
