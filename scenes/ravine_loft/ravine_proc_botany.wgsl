// SPDX-License-Identifier: Apache-2.0
//@import "ravine_rest.wgsl"
//@import "../../stdlib/botany/understory.wgsl"
//@import "../../stdlib/botany/stream_orchid.wgsl"
//@import "../../stdlib/botany/maidenhair.wgsl"
//@import "../../stdlib/botany/river_bamboo.wgsl"
//@import "../../stdlib/botany/cuticle.wgsl"

// A separate root keeps the site's tables independent of the legacy Flora atlas.
struct BryoSite { pos_size:vec4f, n_tone:vec4f }
@group(1) @binding(0) var<storage,read> BryoRead:array<BryoSite>;
@group(2) @binding(0) var<storage,read_write> BryoOut:array<BryoSite>;
@group(1) @binding(1) var<storage,read> ProcRead:array<BryoSite>;
@group(2) @binding(1) var<storage,read_write> ProcOut:array<BryoSite>;

const STARS = 1536u;
const SHOOTS = 1024u;
const FIBRES = 1792u;
const SHOOT_START = STARS*US_STAR_VERTICES;
const FIBRE_START = SHOOT_START+SHOOTS*US_BRYOPHYTE_VERTICES;
const ORCHIDS = 12u;
const FANS = 14u;
const CANES = 16u;
const FAN_START = ORCHIDS*SO_VERTICES;
const CANE_START = FAN_START+FANS*mh_vertices;

// Select the habit at load time. On the hanging face, favour feather shoots
// whose lateral axis points down the wall. Seeds fit exactly in a float.
fn shoot_seed(i:u32, hanging:bool) -> f32 {
    let k = 0x62b4d1u+557u*i;
    if hanging {
        for(var j=0u; j<18u; j++) {
            let roll = us_random(k+j+17u);
            if roll>=.77 && roll<.962 && abs(us_random(k+j+4u)-.5)<.21 {
                return f32(k+j);
            }
        }
    }
    return f32(k);
}

fn bryo_site(i:u32) -> BryoSite {
    // Per-rock populations are (576,448,512), (320,384,320) and (640,640,512).
    let layer = u32(i>=STARS)+u32(i>=STARS+SHOOTS);
    let host = u32(i>=array(576u,1856u,3200u)[layer])+u32(i>=array(1024u,2240u,3840u)[layer]);
    let bounds = array(vec4f(.72,.10,.96,.44),vec4f(.80,.42,1.,.72),vec4f(.75,.04,1.50,.48))[host];
    let min_ny = array(.12,-.35,.15)[host];
    let eye = vec3f(.68,.92,2.05);
    let fwd = unit(vec3f(-1.28,.42,-1.85)-eye);
    let right = unit(cross(fwd,UP));
    let up = cross(right,fwd);
    let key = hash_u(0x91e10du+19u*i);
    var best:Record;
    var best_score = -10.;
    var vigour = 0.;
    // Rank eight sites. Probe further only when every candidate is below
    // the pool or on a downward-facing cut that cannot hold this colony.
    for(var j=0u; j<24u; j++) {
        if j>=8u && best_score>=0. { break; }
        let k = key+149u*j;
        let st = vec2f(rnd(k+1u),rnd(k+2u));
        var uv = mix(bounds.xy,bounds.zw,st);
        uv.x = fract(uv.x);
        let r = support(6u+host,uv);
        let n = unit(r.n.xyz);
        let delta = r.p.xyz-eye;
        let z = max(.01,dot(fwd,delta));
        let ndc = vec2f(dot(right,delta),dot(up,delta))/(z*vec2f(.700,.394));
        let framed = 1.-smoothstep(.97,1.08,max(abs(ndc.x),abs(ndc.y)));
        let face = dot(n,-unit(delta));
        let rim = (1.-abs(face))*smoothstep(-.22,.03,face);
        let wide = saturate(dot(n,unit(vec3f(-.1,1.4,4.35)-r.p.xyz)));
        let colony = grain3(8.2*r.p.xyz);
        // The crown retention baked into Rest falls off on a soffit. A damp
        // rock 2 can carry pendent growth even below its widest latitude.
        let h = select(max(.22,r.p.w)*(.55+.45*colony),.42+.58*colony,host==1u);
        let focus = array(bell((uv.x-.88)/.063),bell((uv.y-.58)/.067),1.)[host];
        let viable = r.p.y>.02 && n.y>min_ny;
        let score = h*(.24+.26*focus+.84*rim+.19*wide+.66*framed)
                    +.22*face+select(-4.,0.,viable);
        if score>best_score { best=r; best_score=score; vigour=h; }
    }
    let n = unit(best.n.xyz);
    let span = array(.011,.016,.006)[layer]+array(.018,.026,.011)[layer]*rnd(key+7u);
    let size = span*array(.82,1.08,1.)[host]*sqrt(vigour);
    var tone = saturate(.32+.68*grain3(19.3*best.p.xyz));
    var axis = n;
    if layer==1u {
        let hanging = host==1u && n.y<.22;
        tone = shoot_seed(i,hanging);
        if hanging { axis=unit(n-.42*UP); }
    }
    return BryoSite(vec4f(best.p.xyz-.0014*n,size),vec4f(axis,tone));
}

fn orchid_site(i:u32) -> BryoSite {
    // Small, uneven groups on the crown, the fracture above it and the next
    // wet ledge. Keep the nearest flowers short so the rock edge still reads.
    let chart_uv_size = array(
        vec4f(6,.794,.236,.163), vec4f(6,.824,.219,.194), vec4f(6,.913,.274,.149),
        vec4f(7,.946,.434,.281), vec4f(7,.968,.452,.221), vec4f(7,.987,.426,.319),
        vec4f(7,.886,.479,.244), vec4f(8,.957,.217,.271), vec4f(8,.984,.245,.231),
        vec4f(8,.119,.291,.276), vec4f(8,.153,.266,.219), vec4f(8,.141,.225,.344)
    )[i];
    let s = support(u32(chart_uv_size.x),chart_uv_size.yz);
    // The scape turns toward the open stream, independent of camera motion.
    let axis = unit(unit(s.n.xyz)+vec3f(.52,.29,.43));
    return BryoSite(vec4f(s.p.xyz,chart_uv_size.w),vec4f(axis,0.));
}

fn fan_site(i:u32) -> BryoSite {
    let k = hash_u(3107u+i);
    var s:Record;
    if i<6u {
        let host = array(7u,7u,8u,9u,11u,12u)[i];
        let uv = array(vec2f(.955,.555),vec2f(.890,.415),vec2f(.049,.321),
                       vec2f(.091,.40),vec2f(.197,.29),vec2f(.103,.41))[i];
        s = support(host,uv);
    } else {
        let z = -16.4+1.66*(f32(i-6u)+.62*rnd(k));
        let y = 1.28+1.92*rnd(k+1u);
        s = support(1u+i%2u,vec2f((z+19.)/25.4,(y+2.)/14.));
    }
    let n = unit(s.n.xyz);
    let size = (.42+.41*rnd(k+2u))*select(1.,.71,i<3u);
    return BryoSite(vec4f(s.p.xyz-.004*n,size),vec4f(n,0.));
}

fn cane_site(i:u32) -> BryoSite {
    // Uneven stands along the east margin. Set the heel on the same triangle
    // that is drawn and keep the leaning tip inside the flared wall.
    let k = hash_u(0x40bb0u+i);
    let stand = min(i/3u,4u);
    let z = array(-8.94,-6.21,-3.13,-.91,2.32)[stand]
            +.34*(f32(i-3u*stand)-1.)+.14*(rnd(k)-.5);
    let wall_x = support(2u,vec2f((z+19.)/25.4,2.8/14.)).p.x;
    let x = min(wall_x-.21,creek(z)+3.58)-.61*rnd(k+1u);
    let base = floor_site(vec2f(x,z));
    let height = 4.2+2.2*rnd(k+2u);
    let lean = vec2f(-.69-1.14*rnd(k+3u),1.62*(rnd(k+4u)-.5));
    return BryoSite(vec4f(base,height),vec4f(lean,0,0));
}

@compute @workgroup_size(64) fn bryo_bake_cs(@builtin(global_invocation_id) id:vec3u) {
    let i = id.x;
    if i<ORCHIDS { ProcOut[i]=orchid_site(i); }
    else if i<ORCHIDS+FANS { ProcOut[i]=fan_site(i-ORCHIDS); }
    else if i<ORCHIDS+FANS+CANES { ProcOut[i]=cane_site(i-ORCHIDS-FANS); }
    if i<STARS+SHOOTS+FIBRES { BryoOut[i]=bryo_site(i); }
}

// Three folded diamonds per root. Each pair of triangles shares its costa.
fn fibre_vertex(i:u32,k:u32,p:vec3f,n:vec3f,span:f32,tone:f32) -> UnderstoryVertex {
    let j = i/6u;
    let key = k+271u*j;
    let across = rs_side(n,UP);
    let a = RS_TAU*us_random(k)+f32(j)*2.14+us_random(key+33u)*.41;
    let radial = cos(a)*across+sin(a)*cross(n,across);
    let width = cross(n,radial);
    let h = span*(.61+.53*us_random(key+37u));
    let pole = unit(n+radial*(.43+.83*us_random(key+16u))+.24*UP);
    let axis = unit(cross(pole,width));
    let c = quad_uv(i);
    let t = .5*(c.x+c.y);
    let x = c.y-c.x;
    let q = p+h*(t*pole+.13*x*width+.72*t*(1.-t)*axis);
    let norm = unit(axis+pole*(1.44*t-.72)+.39*x*width);
    return UnderstoryVertex(q,norm,vec2f(.5+.5*x,t),2.,.19+.56*us_random(key+34u),
                            .65*tone+.35*us_random(key+53u));
}

struct ProcV {
    @builtin(position) clip:vec4f, @location(0) p:vec3f, @location(1) n:vec3f,
    @location(2) uv:vec2f, @location(3) tissue:vec4f, // kind, age, tone, root height
}
fn proc_project(v:UnderstoryVertex,root_y:f32) -> ProcV {
    let c = rav_camera();
    var shown = v.p;
    // Match solid_vs exactly so even the waterline fibres stay on their host.
    shown.y = sr_apparent_lift_y(c.eye.y,v.p.y,distance(c.eye.xz,v.p.xz));
    return ProcV(rav_project(c,shown),v.p,v.n,v.uv,vec4f(v.kind,v.age,v.tone,root_y));
}

@vertex fn bryo_vs(@builtin(vertex_index) i:u32) -> ProcV {
    var site:BryoSite;
    var v:UnderstoryVertex;
    if i<SHOOT_START {
        let j = i/US_STAR_VERTICES;
        site = BryoRead[j];
        v = star_moss_vertex(i%US_STAR_VERTICES,0x31a5b9u+557u*j,site.pos_size.xyz,
                             site.n_tone.xyz,site.pos_size.w,site.n_tone.w);
    } else if i<FIBRE_START {
        let local = i-SHOOT_START;
        site = BryoRead[STARS+local/US_BRYOPHYTE_VERTICES];
        v = bryophyte_vertex(local%US_BRYOPHYTE_VERTICES,u32(site.n_tone.w),site.pos_size.xyz,
                             site.n_tone.xyz,site.pos_size.w,rav_time());
    } else {
        let local = i-FIBRE_START;
        let j = STARS+SHOOTS+local/18u;
        site = BryoRead[j];
        v = fibre_vertex(local%18u,0x8f19c3u+557u*j,site.pos_size.xyz,
                         site.n_tone.xyz,site.pos_size.w,site.n_tone.w);
    }
    return proc_project(v,site.pos_size.y);
}

// All three macro draws replay the same time, seed, support and attachment.
fn proc_vertex(i:u32) -> UnderstoryVertex {
    if i<FAN_START {
        let j = i/SO_VERTICES;
        let s = ProcRead[j];
        return stream_orchid_vertex(i%SO_VERTICES,4277u+157u*j,s.pos_size.xyz,s.n_tone.xyz,
                                    s.pos_size.w,rav_time());
    }
    if i<CANE_START {
        let j = ORCHIDS+(i-FAN_START)/mh_vertices;
        let s = ProcRead[j];
        let v = maidenhair_vertex((i-FAN_START)%mh_vertices,9143u+617u*j,s.pos_size.xyz,
                                  s.n_tone.xyz,s.pos_size.w,rav_time());
        return UnderstoryVertex(v.p,v.n,v.uv,v.kind,v.age,v.tone);
    }
    let j = ORCHIDS+FANS+(i-CANE_START)/BMB_VERTICES;
    let s = ProcRead[j];
    return river_bamboo_vertex((i-CANE_START)%BMB_VERTICES,31453u+449u*j,s.pos_size.xyz,
                               s.n_tone.xy,s.pos_size.w,rav_time());
}
@vertex fn proc_shadow_vs(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return sun_clip(proc_vertex(i).p);
}
@vertex fn proc_vs(@builtin(vertex_index) i:u32) -> ProcV {
    return proc_project(proc_vertex(i),0.);
}
@vertex fn mirror_proc_vs(@builtin(vertex_index) i:u32) -> ProcV {
    let v = proc_vertex(i);
    return ProcV(pm_clip(rav_mirror(),v.p),v.p,v.n,v.uv,vec4f(v.kind,v.age,v.tone,0.));
}

fn proc_light(p:vec3f,v:vec3f,n:vec3f,leaf:UnderstoryLeaf,ao:f32,coat:f32) -> vec3f {
    let a = cg_sample(Bounce,Opening,Linear,p+.018*n,n);
    let b = cg_sample(Bounce,Opening,Linear,p-.018*n,-n);
    let nl = dot(n,SUN);
    let sun = SOLAR*rav_vis(p,select(-n,n,nl>0.));
    let lit = gorge_light(a,n)+sandbar_bounce(p,n)+sun*(max(0.,nl)/RS_PI);
    let through = gorge_light(b,-n)+sandbar_bounce(p,-n)+sun*(max(0.,-nl)/RS_PI);
    let gloss = gf_ggx_spec(n,v,SUN,leaf.rough,.028);
    let wet = gf_ggx_spec(n,v,SUN,.23,.021);
    let rim = pow(1.-saturate(dot(v,n)),3.2)*coat;
    return (leaf.albedo*lit+leaf.transmission*through)*ao
        +sun*min(.22,mix(gloss,wet,coat))+SKY*(a.opening*rim*.16);
}

@fragment fn bryo_fs(f:ProcV) -> @location(0) vec4f {
    let fp = max(fwidth(f.uv.y),.22*fwidth(f.uv.x));
    let eye = rav_camera().eye;
    let v = unit(eye-f.p);
    let back_face = dot(f.n,v)<0.;
    let n = unit(select(f.n,-f.n,back_face));
    let age = f.tissue.y;
    let tone = f.tissue.z;
    var leaf = understory_leaf(f.uv,f.tissue.x,age,tone,fp,back_face);
    let wet = saturate(1.-smoothstep(.04,.26,f.tissue.w)+.45*bell(distance(f.p,plunge())/2.4));
    let opening = smoothstep(.041,.984,f.uv.y);
    let ao = mix(.261,1.,opening)*(.746+.254*tone);
    if round(f.tissue.x)==2. {
        let shift = mix(vec3f(.713,.51,.31),vec3f(1.06,.855,.48),tone);
        let ripe = smoothstep(.53,.94,age-.221*tone);
        let warm = mix(vec3f(.062,.028,.008),vec3f(.196,.109,.024),opening);
        let green = leaf.albedo*shift*(.439+.542*opening+.204*leaf.vein);
        leaf.albedo = mix(green,warm,.74*ripe);
        leaf.transmission *= vec3f(.87,.68,.91)*(.371+.612*opening);
    }
    leaf.albedo *= mix(vec3f(1),vec3f(.62,.74,.64),wet);
    leaf.rough = mix(leaf.rough,.28,wet);
    let rgb = proc_light(f.p,v,n,leaf,ao,mix(.05,.22,wet)*opening);
    return vec4f(rgb,distance(eye,f.p));
}

fn cane_skin(uv:vec2f,age:f32,tone:f32,du:vec2f) -> UnderstoryLeaf {
    // Keep the axial fibre contrast from the waxy skin. Age should never
    // turn the green internode into the tan pigment of its papery sheath.
    let skin = bmb_skin(uv,age,tone,du);
    let node = us_stripe(uv.y-.021,.054,du.y);
    let pigment = mix(vec3f(.055,.112,.038),vec3f(.17,.19,.11),node);
    return UnderstoryLeaf(pigment*clamp(.64+2.23*skin.albedo.y,.68,1.24),vec3f(0),.34,skin.vein);
}
fn proc_leaf(uv:vec2f,kind:u32,age:f32,tone:f32,du:vec2f,under:bool) -> UnderstoryLeaf {
    switch kind {
        case 1u: { return us_stalk_tissue(uv,age,tone,max(du.y,.22*du.x)); }
        case 10u: {
            var fan = maidenhair_leaf(uv,age,tone,du,under);
            fan.albedo *= vec3f(.62,.51,.68);
            fan.transmission *= vec3f(.62,.49,.67);
            return fan;
        }
        case 11u: { return UnderstoryLeaf(vec3f(.018,.012,.008),vec3f(0),.39,0.); }
        case 19u: { return cane_skin(uv,age,tone,du); }
        case 20u,21u: {
            var blade = river_bamboo_leaf(uv,kind,age,tone,du,under);
            blade.albedo *= vec3f(.79,.73,.91);
            blade.transmission *= vec3f(.71,.63,.89);
            return blade;
        }
        default: { return stream_orchid_leaf(uv,kind,age,tone,du,under); }
    }
}

fn proc_shade(f:ProcV,eye:vec3f,mirror:bool) -> vec4f {
    // Both views differentiate the same petal chart before clipping or
    // material selection. Otherwise the dew would move with the reflection.
    let dx = dpdx(f.p);
    let dy = dpdy(f.p);
    let u = dpdx(f.uv);
    let w = dpdy(f.uv);
    let du = abs(u)+abs(w);
    if mirror && f.p.y<0. { discard; }
    let v = unit(eye-f.p);
    let under = dot(f.n,v)<0.;
    var n = unit(select(f.n,-f.n,under));
    let kind = u32(round(f.tissue.x));
    let age = f.tissue.y;
    let tone = f.tissue.z;
    var leaf = proc_leaf(f.uv,kind,age,tone,du,under);
    var coat = 0.;
    if kind>=12u && kind<=16u {
        let hand = select(-1.,1.,u.x*w.y>=w.x*u.y);
        let across = hand*unit(dx*w.y-dy*u.y);
        let along = hand*unit(dy*u.x-dx*w.x);
        let scale = select(vec2f(.736,1.),vec2f(.232,1.),kind==12u);
        let q = scale*(f.uv-vec2f(.5,.244));
        let pixel = max(scale.x*du.x,du.y);
        let key = kind*571u+u32(round(tone*255.));
        let fold = cu_field(q*vec2f(1.,.381),31.7,pixel,key);
        let bead = cu_bead(.61*q,.61*pixel,key+5u)*f32(!under);
        let slope = select(1.,-1.,under)*vec2f(.155,.059)*fold.yz+bead.yz;
        let tilt = across*slope.x+along*slope.y;
        n = unit(n-(tilt-n*dot(n,tilt)));
        coat = saturate(.083*(1.-age)+bead.x);
        leaf.albedo *= (1.+vec3f(.151,.283,.212)*fold.x)*(1.-.154*coat);
    }
    return vec4f(proc_light(f.p,v,n,leaf,1.,coat),distance(eye,f.p));
}
@fragment fn proc_fs(f:ProcV) -> @location(0) vec4f {
    return proc_shade(f,rav_camera().eye,false);
}
@fragment fn mirror_proc_fs(f:ProcV) -> @location(0) vec4f {
    return proc_shade(f,rav_mirror().cam.eye,true);
}
