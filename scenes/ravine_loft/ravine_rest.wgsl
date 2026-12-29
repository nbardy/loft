// SPDX-License-Identifier: Apache-2.0
//@import "ravine_common.wgsl"
//@import "../../stdlib/noise/bcc_field.wgsl"
//@import "../../stdlib/domains/bedded_rock.wgsl"

// Each Rest record is (position, moss cover) followed by (normal, contact AO).
// Spheres share two pole records. The last pair per longitude submits both cap triangles.
struct Chart { first:u32, base:u32, size:vec2u }
struct Record { p:vec4f, n:vec4f }
fn rock_slot(i:u32) -> u32 { // Self-inverse for chart_id. Rocks 4 and 6 both get 40×33.
    return array(0u,1u,2u,3u,4u,6u,5u,7u,8u,9u,10u,11u,12u,13u,14u,15u,16u,17u)[i];
}
fn chart(id:u32) -> Chart {
    if id==0u { return Chart(0,0,vec2u(176,224)); }
    if id<3u { return Chart(39424u+9600u*(id-1u),39825u+9801u*(id-1u),vec2u(120,80)); }
    if id==3u { return Chart(58624,59427,vec2u(64)); }
    if id==4u { return Chart(62720,63652,vec2u(48,32)); }
    if id>=23u { return Chart(78080u+96u*(id-23u),79129u+98u*(id-23u),vec2u(12,9)); }
    let j = rock_slot(id-5u);
    if j<6u { return Chart(64256u+1280u*j,65269u+1282u*j,vec2u(40,33)); }
    return Chart(71936u+512u*(j-6u),72961u+514u*(j-6u),vec2u(32,17));
}
fn chart_id(k:u32,record:bool) -> u32 {
    if k<select(39424u,39825u,record) { return 0u; }
    if k<select(58624u,59427u,record) { return 1u+u32(k>=select(49024u,49626u,record)); }
    if k<select(62720u,63652u,record) { return 3u; }
    if k<select(64256u,65269u,record) { return 4u; }
    if k<select(71936u,72961u,record) { return 5u+rock_slot((k-select(64256u,65269u,record))/select(1280u,1282u,record)); }
    if k<select(78080u,79129u,record) { return 5u+rock_slot(6u+(k-select(71936u,72961u,record))/select(512u,514u,record)); }
    return 23u+(k-select(78080u,79129u,record))/select(96u,98u,record);
}
fn record_at(ch:Chart,ij:vec2u,sphere:bool) -> u32 {
    if !sphere { return ch.base+ij.x+ij.y*(ch.size.x+1u); }
    if ij.y==0u { return ch.base; }
    if ij.y==ch.size.y { return ch.base+1u; }
    return ch.base+2u+(ij.y-1u)*ch.size.x+ij.x%ch.size.x;
}
fn rest_px(k:u32) -> vec2i { return vec2i(i32(2u*(k%256u)),i32(k/256u)); }
fn pos(k:u32) -> vec4f { return textureLoad(Rest,rest_px(k),0); }
fn normal_ao(k:u32) -> vec4f { return textureLoad(Rest,rest_px(k)+vec2i(1,0),0); }
fn vertex_record(id:u32,i:u32) -> u32 {
    let ch = chart(id);
    let q = i/6u-ch.first;
    let ij = vec2u(q%ch.size.x,q/ch.size.x);
    let c = vec2u(quad_uv(i));
    if id<5u { return record_at(ch,ij+c,false); }
    if ij.y+2u<ch.size.y { return record_at(ch,ij+c+vec2u(0,1),true); }
    let bottom = i%6u>=3u;
    if i%3u==0u { return ch.base+u32(bottom); }
    return record_at(ch,vec2u(ij.x+u32((i%3u==1u)==bottom),select(1u,ch.size.y-1u,bottom)),true);
}

const FLOOR_MIN = vec2f(-5,-19);
const FLOOR_SPAN = vec2f(10.5,25.4);
fn bed_uv(xz:vec2f) -> vec2f { return (xz-FLOOR_MIN)/FLOOR_SPAN; }
fn weights(f:vec2f) -> vec3f { return vec3f(1.-max(f.x,f.y),abs(f.x-f.y),min(f.x,f.y)); }
fn support(id:u32,uv:vec2f) -> Record {
    let ch = chart(id);
    let st = saturate(uv)*vec2f(ch.size);
    let ij = min(vec2u(st),ch.size-1u);
    let f = st-vec2f(ij);
    let a = record_at(ch,ij,id>=5u);
    let b = record_at(ch,ij+select(vec2u(0,1),vec2u(1,0),f.x>=f.y),id>=5u);
    let d = record_at(ch,ij+1u,id>=5u);
    let w = weights(f);
    let p = w.x*pos(a)+w.y*pos(b)+w.z*pos(d);
    return Record(p,w.x*normal_ao(a)+w.y*normal_ao(b)+w.z*normal_ao(d));
}
fn floor_site(xz:vec2f) -> vec3f { return support(0u,bed_uv(xz)).p.xyz; }
fn bed_at(xz:vec2f) -> vec3f {
    let st = saturate(bed_uv(xz))*vec2f(176,224);
    let ij = min(vec2u(st),vec2u(175,223));
    let f = st-vec2f(ij);
    let a = ij.x+177u*ij.y;
    let heights = vec3f(pos(a).y,pos(a+select(177u,1u,f.x>=f.y)).y,pos(a+178u).y);
    // The second triangle visits Z before X. Match the meniscus to its plane.
    let slope = heights.yz-heights.xy;
    return vec3f(dot(weights(f),heights),select(slope.yx,slope,f.x>=f.y)*vec2f(176,224)/FLOOR_SPAN);
}

// Fixed centres establish the footprints before the sand is banked.
fn stone(i:u32) -> vec4f {
    let h = unpack4x8unorm(hash_u(893u+i));
    let z = select(-9.8+13.4*h.x,-13.5+16.3*h.x,i>=48u);
    let x = creek(z)+select(1.06+1.62*h.y+.24*sin(.55*z),-1.35+2.8*h.y,i>=48u);
    let r = select(.08+.16*h.z*h.z,.16+.26*h.z,i>=48u);
    return vec4f(x,z,r*(1.15+.33*h.w),r*(.86+.28*h.z));
}
fn beach(xz:vec2f) -> f32 {
    let dx = xz.x-creek(xz.y)+.13*sin(2.8*xz.y);
    return smoothstep(.72,1.65,dx)*(1.-smoothstep(2.35,3.26,dx))*(1.-smoothstep(2.,5.,xz.y));
}
fn bed_node(uv:vec2f) -> vec4f {
    let xz = FLOOR_MIN+FLOOR_SPAN*uv;
    let z = xz.y;
    let dx = xz.x-creek(z);
    let pool = bell((z+15.8)/4.2);
    let u = dx/(1.67+.38*smoothstep(-10.,3.,z)+1.00*pool);
    let shore = smoothstep(.54,1.88,dx);
    let sand = -.33+.60*smoothstep(.78,2.48,dx)+.87*smoothstep(2.47,4.,dx);
    var y = mix(-(1.04+1.52*pool)*bell(u*1.14)+1.33*smoothstep(.71,1.57,-u),sand,shore);
    // Keep a shoulder of exposed sand visible through the bridge over the full dolly.
    let bar = bell((z+13.65)/1.12)*smoothstep(1.36,2.72,dx);
    y += .83*bar+2.8*(1.-smoothstep(-19.,-17.5,z));
    y += (.54*(cw_fbm2(.72*xz)-.49)+.15*(grain3(vec3f(2.7*xz,4))-.5))*(1.-.63*beach(xz));
    var delta = 0.;
    for(var i=0u;i<90u;i++) {
        var s:vec4f;
        if i<72u { s=stone(i); }
        else { let b=rock(i-72u); s=vec4f(b.xz,b.w*vec2f(1.14,1.03)); }
        if any(abs(xz-s.xy)>1.75*s.zw) { continue; }
        let r = min(s.z,s.w);
        let bank = ri_bank(xz,s.xy,s.zw,vec2f(.09,1));
        let pit = min(.032,.15*r)*(1.-smoothstep(.4,1.,length((xz-s.xy)/s.zw)));
        if abs(bank-pit)>abs(delta) { delta=bank-pit; }
    }
    return vec4f(xz.x,y+delta,z,1.);
}
fn cobble(i:u32,d:vec3f) -> RsPoint {
    let s = stone(i);
    let st = bed_uv(s.xy)*vec2f(176,224);
    let ij = floor(st);
    let f = fract(st);
    let right = f.x>=f.y;
    // No read from a neighbouring workgroup. Replay the three owning bed nodes exactly.
    let a = bed_node(ij/vec2f(176,224)).xyz;
    let b = bed_node((ij+select(vec2f(0,1),vec2f(1,0),right))/vec2f(176,224)).xyz;
    let c = bed_node((ij+1.)/vec2f(176,224)).xyz;
    let n = unit(cross(c-a,b-a)*select(-1.,1.,right));
    let t = rs_side(n,vec3f(1,0,0));
    let frame3 = mat3x3f(t,n,cross(t,n));
    let span = vec3f(s.z,s.w*(.49+.15*rnd(9u*i)),s.w);
    let seat = mat3x3f(a,b,c)*weights(f);
    let burial = .50+.12*rnd(481u+i);
    let p = seat+(1.-2.*burial)*span.y*n+frame3*(span*d);
    return RsPoint(p,unit(frame3*(d/span)),vec2f(0));
}

fn stratum(p:vec3f,d:vec3f) -> vec3f {
    let phase = dot(p,vec3f(.22,3.35,-.18))+.72*bcc_noise(.95*p,41u).x;
    let seam = 1.-smoothstep(0.,.24,abs(2.*fract(.5*phase)-1.));
    let h_raw = .032*sin(RS_PI*phase)-.058*seam*seam+.058*(.5-wh_ridge_sq_grad(3.55*p).x);
    let h = .075*h_raw*inverseSqrt(.075*.075+h_raw*h_raw);
    return p+d*smoothstep(.02,.36,sqrt(p.y*p.y+.002))*h;
}
fn spine(t:f32) -> vec3f {
    let a = mix(vec3f(1.12,-1.45,-10.66),vec3f(.93,2.58,-10.72),t);
    let b = mix(vec3f(.93,2.58,-10.72),vec3f(1.62,3.20,-11.31),t);
    let c = mix(vec3f(1.62,3.20,-11.31),vec3f(5.44,3.50,-11.46),t);
    return mix(mix(a,b,t),mix(b,c,t),t);
}
fn arch(uv:vec2f) -> vec3f {
    let t = uv.x;
    let d = unit(spine(t+.001)-spine(t-.001));
    let a = RS_TAU*fract(uv.y);
    let side = unit(cross(vec3f(0,0,1),d));
    let n = side*cos(a)+cross(d,side)*sin(a);
    let crag = grain3(vec3f(5.8*t,1.6*cos(a),1.6*sin(a)))-.5;
    let radius = .53+.21*abs(2.*t-1.)+.23*crag+.068*sin(3.*a+8.5*t);
    return stratum(spine(t)+n*radius*vec3f(.91,1.12,1.17),n);
}
fn radial(uv:vec2f) -> vec3f {
    if uv.y<=0. { return UP; }
    if uv.y>=1. { return -UP; }
    return heading(RS_TAU*fract(uv.x))*sin(RS_PI*uv.y)+cos(RS_PI*uv.y)*UP;
}
// The voxel inverse chart needs the same raised shoulder as the mesh.
fn rock_axes(i:u32) -> vec3f { return vec3f(1.16,select(.72,.84,i==6u),1.06); }
fn stone_seed(id:u32) -> u32 { return hash_u(0x3837u+id); }
fn boulder(i:u32,d:vec3f) -> vec3f {
    // Sample the cleaved hull on the same longitude/latitude chart as support().
    // br_bed is a vertical shear. Its inverse recovers the original joint
    // height for the mineral fill even on a recessed face.
    let b = rock(i);
    let radii = rock_axes(i)*b.w;
    let key = br_key(stone_seed(5u+i));
    let hull = br_block(d,key,.82,.78);
    let chipped = br_outcrop(d,key,.76,.86,.70);
    let scale = mix(hull.w,chipped.w,.38+.28*key.y);
    // Preserve the sight line across the low foreground crown.
    let q = d / mix(1.,scale,.79);
    let az = q.xz*inverseSqrt(max(1e-6,dot(q.xz,q.xz)));
    let s = vec3f(az.x,q.y,az.y);
    let cut = .56*br_recess(s,key,.85).w+.44*br_spall(s,key,.86,.92,.82).w;
    let lip = (1.-smoothstep(.62,.81,abs(q.y)))*cut;
    var local = radii*q*vec3f(1.-lip,select(.90,.80,i==1u),1.-lip);
    local.y += br_bed(local.xz,radii,key).w;
    let p = b.xyz+local;
    let pad = smoothstep(.26,.85,d.y)*smoothstep(.09,.34,p.y)*smoothstep(.29,.71,grain3(4.1*p));
    return p+.026*pad*unit(d/radii);
}
fn surface(id:u32,uv:vec2f) -> vec4f {
    let y = -2.+14.*uv.y;
    let z = -19.+25.4*uv.x;
    switch id {
        case 0u: { return bed_node(uv); }
        case 1u,2u: {
            let side = select(-1.,1.,id==2u);
            return vec4f(stratum(vec3f(wall(side,y,z),y,z),vec3f(-side,0,0)),1.);
        }
        case 3u: {
            let x = 12.*uv.x-6.;
            let h = -3.+uv.y*rear_height(x);
            return vec4f(x,h,back(x,h),1.);
        }
        case 4u: { return vec4f(arch(uv),1.); }
        default: { return vec4f(boulder(id-5u,radial(uv)),1.); }
    }
}
fn moss(p:vec3f,n:vec3f,curve:f32,id:u32) -> f32 {
    let wet = .62+.24*exp(-.78*max(p.y,0.))+.18*bell(distance(p,plunge())/2.6);
    let mat = rs_moss_edge(p,n,p.y,.46+.23*n.y,wet,1.);
    let land = smoothstep(.01,.19,p.y)*smoothstep(-.77,-.1,n.y);
    if id==0u { return land*mat.y*(1.-smoothstep(.16,.78,beach(p.xz)+.75*(grain3(4.1*p)-.5))); }
    let retain = .25+.67*smoothstep(-.36,.87,.78*n.y+.51*curve+.80*(mat.w-.5));
    let shelf = (id>=5u && id<=8u) || (id==3u && distance(p,LIP)<.98);
    let nap = select(0.,.18,shelf)*smoothstep(-.42,.42,n.y+.67*(mat.w-.5));
    // Capillary seepage feeds the pendent colony even below the equator.
    let drape = select(0.,.34*bell((n.y+.10)/.35)*smoothstep(.18,.87,mat.w),id==7u);
    return land*saturate(mix(retain,mat.y,.24)+nap+drape);
}
fn bake_corner(k:u32) -> Record {
    let id = chart_id(k,true);
    let ch = chart(id);
    let index = k-ch.base;
    let j = select(index,max(index,2u)-2u,id>=5u);
    let stride = ch.size.x+u32(id<5u);
    let step_uv = 1./vec2f(ch.size);
    var uv = vec2f(vec2u(j%stride,j/stride+u32(id>=5u)))/vec2f(ch.size);
    let pole = id>=5u && index<2u;
    if pole { uv=vec2f(0,f32(index)); }
    if id>=23u {
        let d = radial(uv);
        let s = cobble(id-23u,d);
        return Record(vec4f(s.p,0.),vec4f(s.n,.63+.37*smoothstep(-.1,.6,d.y)));
    }
    let p = surface(id,uv);
    var n = radial(uv);
    var curve = 0.;
    if !pole {
        let lo = select(max(vec2f(0),uv-step_uv),uv-step_uv,vec2(id>=5u,id==4u));
        let hi = select(min(vec2f(1),uv+step_uv),uv+step_uv,vec2(id>=5u,id==4u));
        let a = surface(id,vec2f(hi.x,uv.y)).xyz; let b = surface(id,vec2f(lo.x,uv.y)).xyz;
        let d = surface(id,vec2f(uv.x,hi.y)).xyz; let e = surface(id,vec2f(uv.x,lo.y)).xyz;
        n = unit(cross(a-b,d-e))*select(1.,-1.,id==0u || id==1u || id==4u);
        curve = clamp(dot(n,a+b+d+e-4.*p.xyz)/max(.04,.28*(distance(a,b)+distance(d,e))),-1.,1.);
    }
    let cover = moss(p.xyz,n,curve,id);
    return Record(vec4f(p.xyz,cover),vec4f(n,p.w));
}

// The two pole records provide the exact cobble centre even when the
// underlying bed is tilted. Store a broad-phase mask in the spare end of
// Rest, so shading visits only stones within four radii of the current tile.
// Four 24-bit words round-trip through rgba32f without NaN payloads.
const BANK_MASK_BASE = 86668u;
const BANK_TILES = vec2u(12,28);
fn bank_mask(k:u32) -> vec4f {
    let span = FLOOR_SPAN/vec2f(BANK_TILES);
    let centre = FLOOR_MIN+(vec2f(vec2u(k%BANK_TILES.x,k/BANK_TILES.x))+.5)*span;
    var bits = vec4u(0);
    for(var j=0u;j<90u;j++) {
        var xz:vec2f;
        var reach:f32;
        if j<72u {
            let s = stone(j);
            xz = s.xy;
            reach = 4.*max(s.z,s.w)+.12*s.w;
        } else {
            let r = rock(j-72u);
            xz = r.xz;
            reach = 4.*1.16*r.w;
        }
        let delta = max(vec2f(0),abs(xz-centre)-.5*span);
        if dot(delta,delta)<reach*reach { bits[j/24u] |= 1u<<(j%24u); }
    }
    return vec4f(bits);
}

fn segment(i:u32,j:u32) -> Record {
    let k = 86272u+18u*i+j;
    return Record(pos(k),normal_ao(k));
}
@fragment fn depth_fs() {}
