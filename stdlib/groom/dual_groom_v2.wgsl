// SPDX-License-Identifier: Apache-2.0
//@import "../core/frame_uniform.wgsl"
//@import "curve.wgsl" as fiber
//@import "../character/portrait_lens.wgsl"

// Millimetres in the portrait frame (+Y up, +Z anterior). Recipe order is
// subject ABI v2. No groom data needs to be shipped per mesh. The scene writes
// the 16 rows of dg_config into its own table before calling the schedules.
const DG_PI = 3.14159265359;
const DG_POSED_STRIDE = 4u;
const DG_TUY_BIT = 0x80000000u;
const DG_DETAIL_BIT = 0x40000000u;
const DG_STRAND_MASK = 0x003fffffu;
const DG_VELLUS_MAX_TRIS = 16384u;
const DG_VELLUS_MAX_STRANDS = 24000u;
const DG_VELLUS_SEG_BASE = 424000u;
const DG_COIL_SEGS = 12u;
const DG_COIL_STRIDE = DG_COIL_SEGS+3u;
const DG_COIL_CAP = 38000u;
const DG_VOL_SIZE = vec3u(96,88,64);
const DG_MIN_SPAN_PX = 2.03;
const DG_SIGMA_PX = 0.56;
const DG_LUMA = vec3f(.2126,.7152,.0722);

// Keep slots 0..3 and texture slots 0..7 free for the portrait shader.
// The skin path takes a value DG_Cfg, so only HairVol and HairRootMap
// need binding there. All scratch buffers below are entry-point local.
@group(1) @binding(4) var<storage,read> DG_HairVol: array<u32>;
@group(1) @binding(5) var<storage,read> DG_GroomCfg: array<vec4f>;
@group(1) @binding(6) var<storage,read> DG_HeadPosed: array<vec4f>;
// The directory, CP offsets and bind indices are integer words. As floats
// these include subnormals and packed UVs can even have NaN bit patterns.
@group(1) @binding(7) var<storage,read> DG_HeadTopo: array<vec4u>;
@group(1) @binding(8) var<storage,read> DG_StrandMeta: array<vec4u>;
@group(1) @binding(9) var<storage,read> DG_StrandCPs: array<vec4f>;
@group(1) @binding(10) var<storage,read> DG_VellusTris: array<vec4u>;
@group(1) @binding(11) var<storage,read> DG_CoilsBuf: array<vec4f>;
@group(1) @binding(12) var<storage,read> DG_Mass: array<u32>;
@group(1) @binding(13) var<storage,read> DG_Density: array<u32>;
@group(1) @binding(14) var<storage,read> DG_ScreenSegs: array<vec4f>;
@group(1) @binding(15) var<storage,read> DG_MetaIn: array<u32>;
@group(1) @binding(16) var<storage,read> DG_CountsIn: array<u32>;
@group(1) @binding(17) var<storage,read> DG_OffsetsIn: array<u32>;
@group(1) @binding(18) var<storage,read> DG_IdsIn: array<u32>;
@group(1) @binding(19) var<storage,read> DG_ReplayStateIn: array<vec4f>;

@group(2) @binding(3) var<storage,read_write> DG_MassOut: array<u32>;
@group(2) @binding(4) var<storage,read_write> DG_MetaOut: array<vec4u>;
@group(2) @binding(5) var<storage,read_write> DG_CPsOut: array<vec4f>;
@group(2) @binding(6) var<storage,read_write> DG_VellusOut: array<vec4u>;
@group(2) @binding(7) var<storage,read_write> DG_DensityOut: array<atomic<u32>>;
@group(2) @binding(8) var<storage,read_write> DG_VolOut: array<u32>;
@group(2) @binding(9) var<storage,read_write> DG_CoilsOut: array<vec4f>;
@group(2) @binding(10) var<storage,read_write> DG_ScreenOut: array<vec4f>;
@group(2) @binding(11) var<storage,read_write> DG_TileCounts: array<atomic<u32>>;
@group(2) @binding(12) var<storage,read_write> DG_TileOffsets: array<u32>;
@group(2) @binding(13) var<storage,read_write> DG_TileCursors: array<atomic<u32>>;
@group(2) @binding(14) var<storage,read_write> DG_TileSegIds: array<u32>;
// [0..7] segment count, refs, peak, overflow tiles, replay tiles, dropped,
// vellus count, solid segment extent. [8..10] deposited roots, roots with
// volume deposits, uncovered tiles. [16..] replay flags, then depth bounds.
@group(2) @binding(15) var<storage,read_write> DG_BinMeta: array<atomic<u32>>;
@group(2) @binding(16) var<storage,read_write> DG_ReplayStateOut: array<vec4f>;
@group(2) @binding(17) var<storage,read_write> DG_BakeJobs: array<vec4u>;

@group(3) @binding(8) var DG_HairRootMap: texture_2d<f32>;
@group(3) @binding(9) var DG_NpOut: texture_storage_2d<rgba16float,write>;
@group(3) @binding(10) var DG_AlbumOut: texture_storage_2d<rgba16float,write>;
@group(3) @binding(11) var DG_RootOut: texture_storage_2d<rgba16float,write>;
@group(3) @binding(12) var DG_HairNpLut: texture_2d<f32>;
@group(3) @binding(13) var DG_HairAlbumLut: texture_2d<f32>;
@group(3) @binding(14) var DG_KeyZ: texture_depth_2d;
@group(3) @binding(15) var DG_Z: texture_depth_2d;
@group(3) @binding(16) var DG_Plate: texture_2d<f32>;
@group(3) @binding(17) var DG_AlbedoPlate: texture_2d<f32>;
@group(3) @binding(18) var DG_HairResolved: texture_storage_2d<rgba16float,write>;
@group(3) @binding(19) var DG_HairAccum: texture_2d<f32>;
@group(3) @binding(20) var DG_HairTau: texture_2d<f32>;

struct DG_Cfg {
    cam: vec4f,          // angle, closeup, yaw degrees, recipe
    key_dir_i: vec4f, key_col_sp: vec4f, // intensity, angular variance
    rim_dir_b: vec4f, rim_col_fl: vec4f, // boost, silhouette floor
    sky_bounce: vec4f,
    rim_glow_tier: vec4f, // w = HeadTopo tier
    scar_xy: vec4f,      // optional exclusion line in rest mm, zero length disables
    tutam_a: vec4f, tutam_b: vec4f, tutam_warm_vy: vec4f,
    vol_min_sig: vec4f, vol_scale_ao: vec4f,
    ellip_ctr_bx: vec4f, ellip_inv_by: vec4f, // anatomical frame + tip spring
    misc: vec4f,         // spring Z, path (0 tile, 1 coils), vellus gain, part
}

struct DG_Recipe {
    root: vec3f, tip: vec3f, coat: vec3f, fuzz: vec3f,
    pigment: vec3f,      // eumelanin, pheomelanin, silver fraction
    beta: vec2f,         // longitudinal and azimuthal roughness
    clump: vec3f,        // cell diameter, elongation, tip gather
    border: vec4f,       // transition width and three scallop amplitudes
    mass: vec4f,         // scalp tau, face density/cm², vellus limit, lip suppression
    part: f32, has_tusks: bool, coils: bool,
}
const DG_RECIPES = array<DG_Recipe,5>(
    // Fair-58, brushed silver wings and feathered jaw
    DG_Recipe(vec3f(.038,.026,.018),vec3f(.115,.088,.064),vec3f(.082,.068,.056),vec3f(1.24,1.16,1.02),
        vec3f(.34,.18,.30),vec2f(.30,.34),vec3f(2.60,.52,.55),vec4f(11,3.6,1.8,.85),vec4f(.92,360,24000,0),-24,false,false),
    // Dark Male, crown coils, tapered beard and short hairline scrolls
    DG_Recipe(vec3f(.011,.0085,.0068),vec3f(.022,.0165,.0125),vec3f(.012,.0088,.0068),vec3f(.72,.64,.58),
        vec3f(.94,.08,.06),vec2f(.36,.42),vec3f(1.75,.38,.32),vec4f(7.5,2.1,1,.5),vec4f(1.25,280,14000,.25),0,false,true),
    // Silvan Elf, copper waterfall with twin temporal plaits
    DG_Recipe(vec3f(.165,.052,.024),vec3f(.345,.128,.058),vec3f(.096,.062,.040),vec3f(1.38,1.20,.93),
        vec3f(.18,.82,0),vec2f(.24,.28),vec3f(2.35,.68,.78),vec4f(11.5,3.6,1.9,.85),vec4f(1.05,380,24000,.85),-6,false,false),
    // Scarred Orc, low swept tie, plait and draped beard
    DG_Recipe(vec3f(.028,.024,.018),vec3f(.072,.062,.044),vec3f(.024,.025,.018),vec3f(.68,.65,.48),
        vec3f(.72,.24,.18),vec2f(.42,.46),vec3f(3,.50,.72),vec4f(13,4.8,2.4,1.1),vec4f(.85,220,16000,.10),0,true,false),
    // Elder-74F, silver nape chignon and translucent temple wisps
    DG_Recipe(vec3f(.32,.31,.30),vec3f(.56,.545,.525),vec3f(.148,.142,.136),vec3f(1.36,1.32,1.24),
        vec3f(.08,.06,.88),vec2f(.33,.38),vec3f(2.4,.72,.68),vec4f(13.5,3.2,1.6,.8),vec4f(.50,420,24000,.40),-12,false,false)
);

fn dg_config(subject: u32, shot: vec3f, tier: u32, key: vec3f, rim: vec3f,
             key_rgb: vec3f, rim_rgb: vec3f, scar_xy: vec4f) -> DG_Cfg {
    let r = DG_RECIPES[subject];
    let a = array<vec4f,5>(vec4f(2.4,.65,.18,.58),vec4f(2,.38,.24,.43),
        vec4f(2.15,.44,.72,.30),vec4f(2.2,.72,.35,.68),vec4f(1.95,.38,.65,.22))[subject];
    let b = array<vec2f,5>(vec2f(.08,.72),vec2f(.24,.83),vec2f(.30,1.05),vec2f(.18,.78),vec2f(.45,.95))[subject];
    let lo = vec3f(-96,158,-106);
    return DG_Cfg(vec4f(shot,f32(subject)),vec4f(normalize(key),1),vec4f(key_rgb,.042),
        vec4f(normalize(rim),1.2),vec4f(rim_rgb,.38),vec4f(.085,.092,.108,.72),
        vec4f(rim_rgb,f32(tier)),scar_xy,a,vec4f(b,.10,r.clump.z),vec4f(1.1,.93,.78,r.mass.w),
        vec4f(lo,.52),vec4f(vec3f(DG_VOL_SIZE)/(vec3f(96,444,166)-lo),.05),
        vec4f(0,300,32,0),vec4f(1./80.,1./110.,1./96.,0),
        vec4f(0,select(0.,1.,r.coils),1,select(.7,0.,r.coils)));
}

fn dg_config_rows(c: DG_Cfg) -> array<vec4f,16> {
    return array<vec4f,16>(c.cam,c.key_dir_i,c.key_col_sp,c.rim_dir_b,c.rim_col_fl,c.sky_bounce,
        c.rim_glow_tier,c.scar_xy,c.tutam_a,c.tutam_b,c.tutam_warm_vy,c.vol_min_sig,c.vol_scale_ao,
        c.ellip_ctr_bx,c.ellip_inv_by,c.misc);
}
fn dg_cfg() -> DG_Cfg {
    return DG_Cfg(DG_GroomCfg[0],DG_GroomCfg[1],DG_GroomCfg[2],DG_GroomCfg[3],
        DG_GroomCfg[4],DG_GroomCfg[5],DG_GroomCfg[6],DG_GroomCfg[7],DG_GroomCfg[8],
        DG_GroomCfg[9],DG_GroomCfg[10],DG_GroomCfg[11],DG_GroomCfg[12],DG_GroomCfg[13],
        DG_GroomCfg[14],DG_GroomCfg[15]);
}
fn dg_camera(c: DG_Cfg) -> PLENS_Camera {
    return plens_build_camera(u32(c.cam.x),u32(c.cam.y),c.cam.z,vec2f(frame.size.xy));
}
fn dg_hash(x: u32) -> u32 {
    var z = x*747796405u+2891336453u;
    z = ((z >> ((z >> 28u)+4u)) ^ z)*277803737u;
    return z ^ (z >> 22u);
}
fn dg_rand(x: u32) -> f32 { return f32(dg_hash(x) & 0xffffffu)/16777216.; }
fn dg_tangent(n: vec3f, v: vec3f) -> vec3f {
    let axis = select(vec3f(0,1,0),vec3f(0,0,1),abs(n.y)>.9);
    return fiber::safely(v-dot(v,n)*n,normalize(cross(n,axis)));
}

// tutamKod. Evaluate at rest, 65% along the visible lock. Bits 15,14:12,
// 11:8,7:4,3:0 are mode, weight, boundary, transverse offset and tuft seed.
fn dg_tutam_encode(root: vec3f, h: vec3f, n: vec3f, len: f32, cell: vec3f, pay: f32) -> u32 {
    let w = u32(round(7.*saturate(pay)));
    if w == 0u { return 0u; }
    let p = root + .65*len*h;
    let base = vec3i(floor(p/cell.x-.5));
    var f1 = 1e9; var f2 = 1e9; var dv = 0.; var seed = 0u;
    for (var k=0u; k<8u; k++) {
        let g = base+vec3i(vec3u(k,k>>1u,k>>2u)&vec3u(1u));
        let b = bitcast<vec3u>(g);
        let z = dg_hash((b.x*73856093u) ^ (b.y*19349663u) ^ (b.z*83492791u));
        let jitter = vec3f(vec3u(z,z>>10u,z>>20u)&vec3u(1023u))*(.7/1023.);
        let m = (vec3f(g)+.15+jitter)*cell.x-p;
        let along = dot(m,h);
        let d = dot(m,m)-cell.y*along*along;
        if d<f1 {
            f2=f1; f1=d; dv=dot(m,cross(n,h)); seed=(z>>5u)&15u;
        } else { f2=min(f2,d); }
    }
    let edge = u32(round(15.*sqrt(saturate(f1/max(f2,1e-6)))));
    let lat = u32(round(7.5+7.5*clamp(dv/1.6,-1.,1.)));
    return 0x8000u | (w<<12u) | (edge<<8u) | (lat<<4u) | seed;
}
fn dg_tutam_shade(code: u32, t: f32, strand: f32, a: vec4f, b: vec4f, warm: vec3f) -> vec3f {
    if (code&0x8000u)==0u { return vec3f(1); }
    let seed = f32(code&15u)/15.;
    let edge = f32((code>>8u)&15u)/15.;
    let open = pow(saturate((t-b.z)/max(1.-b.z,1e-4)),b.y);
    let f = (1.+a.y*(2.*seed-1.))*(1.+a.z*(1.2*strand-.6))*
        (1.-a.w*smoothstep(.35,1.,edge))*mix(b.x,1.,open);
    let rgb = a.x*f*mix(warm,vec3f(1),smoothstep(0.,.8,f));
    let excess = max(dot(rgb,DG_LUMA)-.24,0.);
    let knee = (.24+.16*excess/(.16+excess))/(.24+excess);
    return mix(vec3f(1),rgb*knee,f32((code>>12u)&7u)/7.);
}

// max 8 families per recipe. Each record describes a whole cohort, with
// physical ranges in micrometres and mm. Cohorts concatenate without padding.
const DG_SWEEP = 0u;
const DG_BABY = 1u;
const DG_BEARD = 2u;
const DG_MOUSTACHE = 3u;
const DG_STUBBLE = 4u;
const DG_BROW = 5u;
const DG_LASH = 6u;
const DG_FADE = 7u;
const DG_FLOW = 8u;
const DG_BRAID = 9u;
const DG_WISP = 10u;
const DG_KNOT = 11u;
const DG_TAIL = 12u;
const DG_BUN = 13u;
const DG_PIN = 14u;
const DG_CROWN = 15u;
// The pinned sweep and the spiral meet at (0,296,-70) in the default frame.
const DG_CHIGNON = vec3f(0,-4./110.,-102./96.);

struct DG_Family {
    kind: u32, count: u32, segs: u32, radius: vec2f, len: vec2f, turns: f32,
}
const DG_FAMILIES = array<DG_Family,40>(
    DG_Family(DG_SWEEP,30000,6,vec2f(32,44),vec2f(32,95),0),
    DG_Family(DG_BABY,8000,4,vec2f(14,26),vec2f(6,22),0),
    DG_Family(DG_BEARD,14000,4,vec2f(42,58),vec2f(5,18),0),
    DG_Family(DG_MOUSTACHE,3500,4,vec2f(36,50),vec2f(6,14),0),
    DG_Family(DG_STUBBLE,4500,3,vec2f(24,38),vec2f(1.2,5.5),0),
    DG_Family(DG_BROW,2100,3,vec2f(22,36),vec2f(4.5,13.5),0),
    DG_Family(DG_LASH,270,3,vec2f(16,24),vec2f(5.5,9.5),0),DG_Family(),

    DG_Family(DG_CROWN,18500,12,vec2f(220,275),vec2f(10.5,16.5),1.85),
    DG_Family(DG_FADE,4200,12,vec2f(125,165),vec2f(1.4,9),1.05),
    DG_Family(DG_BABY,1500,12,vec2f(75,115),vec2f(2.5,6.5),.75),
    DG_Family(DG_BEARD,9000,12,vec2f(170,215),vec2f(5,11.5),1.45),
    DG_Family(DG_MOUSTACHE,2000,12,vec2f(120,145),vec2f(3,7),.95),
    DG_Family(DG_STUBBLE,1400,12,vec2f(85,125),vec2f(1,4),.70),
    // Individual orbital hairs keep the coil tessellation and pixel filter.
    DG_Family(DG_BROW,900,12,vec2f(34,52),vec2f(4,10),.22),
    DG_Family(DG_LASH,300,12,vec2f(22,34),vec2f(5,9),.15),

    DG_Family(DG_FLOW,34000,9,vec2f(28,40),vec2f(170,360),0),
    DG_Family(DG_BRAID,4800,10,vec2f(26,36),vec2f(220,285),0),
    DG_Family(DG_WISP,1800,6,vec2f(14,22),vec2f(35,190),0),
    DG_Family(DG_BABY,4500,4,vec2f(11,20),vec2f(5,26),0),
    DG_Family(DG_BROW,1500,3,vec2f(16,24),vec2f(3.5,9),0),
    DG_Family(DG_LASH,360,3,vec2f(18,26),vec2f(6.5,11.5),0),DG_Family(),DG_Family(),

    DG_Family(DG_KNOT,22000,7,vec2f(48,74),vec2f(85,210),0),
    DG_Family(DG_TAIL,2400,8,vec2f(46,70),vec2f(95,190),2),
    DG_Family(DG_FADE,9000,3,vec2f(42,60),vec2f(1.5,6.5),0),
    DG_Family(DG_BROW,2400,4,vec2f(40,62),vec2f(7.5,22),0),
    DG_Family(DG_BEARD,9500,5,vec2f(52,82),vec2f(10,34),0),
    DG_Family(DG_LASH,240,3,vec2f(24,36),vec2f(4.5,7.5),0),DG_Family(),DG_Family(),

    DG_Family(DG_PIN,32000,9,vec2f(28,40),vec2f(120,240),0),
    DG_Family(DG_BUN,9000,8,vec2f(28,40),vec2f(90,185),1.25),
    DG_Family(DG_BABY,5000,5,vec2f(9,18),vec2f(8,42),0),
    DG_Family(DG_BROW,1300,3,vec2f(14,22),vec2f(3.5,8),0),
    DG_Family(DG_LASH,320,3,vec2f(17,24),vec2f(4.5,8),0),DG_Family(),DG_Family(),DG_Family()
);

fn dg_vertex(i: u32, row: u32) -> vec3f { return DG_HeadPosed[DG_POSED_STRIDE*i+row].xyz; }
fn dg_interp(ids: vec3u, bary: vec3f, row: u32) -> vec3f {
    return dg_vertex(ids.x,row)*bary.x + dg_vertex(ids.y,row)*bary.y + dg_vertex(ids.z,row)*bary.z;
}
fn dg_jacobian(a: vec3f, b: vec3f, d: vec3f, a0: vec3f, b0: vec3f, d0: vec3f) -> f32 {
    return length(cross(b-a,d-a))/max(length(cross(b0-a0,d0-a0)),1e-8);
}
fn dg_stretch(ids: vec3u) -> f32 {
    return dg_jacobian(dg_vertex(ids.x,0),dg_vertex(ids.y,0),dg_vertex(ids.z,0),
        dg_vertex(ids.x,2),dg_vertex(ids.y,2),dg_vertex(ids.z,2));
}
fn dg_pair(uv: vec2f) -> u32 {
    let q = vec2u(round(saturate(uv)*65535.));
    return q.x | (q.y<<16u);
}
fn dg_uv(q: u32) -> vec2f { return vec2f(f32(q&65535u),f32(q>>16u))/65535.; }
fn dg_bary(q: u32) -> vec3f {
    let b = dg_uv(q);
    return vec3f(max(0.,1.-b.x-b.y),b)/max(1.,b.x+b.y);
}
fn dg_patch(c: DG_Cfg, face: u32) -> u32 {
    let header = DG_HeadTopo[1u+u32(c.rim_glow_tier.w)];
    if face>=header.z/3u || header.x+3u*face+2u>=arrayLength(&DG_HeadTopo) { return 0u; }
    return header.x+3u*face;
}
fn dg_indices(i: u32) -> vec3u {
    let words = vec3u(DG_HeadTopo[i].x,DG_HeadTopo[i+1u].x,DG_HeadTopo[i+2u].x);
    return vec3u(bitcast<vec3f>(words));
}
fn dg_local(p: vec3f, c: DG_Cfg) -> vec3f {
    return (p-c.ellip_ctr_bx.xyz)*c.ellip_inv_by.xyz;
}
fn dg_scar_weight(p: vec3f, c: DG_Cfg) -> f32 {
    let v = c.scar_xy.zw-c.scar_xy.xy;
    if dot(v,v)<1e-6 { return 0.; }
    let q = p.xy-c.scar_xy.xy;
    let d = length(q-v*saturate(dot(q,v)/dot(v,v)));
    return (1.-smoothstep(1.1,3.9,d))*smoothstep(75.,102.,p.z);
}
fn dg_scallop(u: f32, amp: vec3f) -> f32 {
    return dot(amp,vec3f(.62*sin(.19*u)+.38*cos(.11*u-.7),
        .58*sin(.64*u+1.9)+.42*sin(.93*u-1.3),.65*sin(2.45*u+3.1)+.35*cos(3.1*u+.4)));
}

// Across the canthi (-1 to 1) and signed height above their chord.
// Root distribution, growth direction and taper share the tilted split.
fn dg_lid_coords(q: vec3f) -> vec2f {
    let u = (abs(q.x)-.4015)/.148;
    return vec2f(u,q.y-.006-.0022*u);
}

// Anatomical fields in the caller's skull frame. Shared by both surface tiers.
// The face chart masks are upper lip, lower lip, ear. The tissue ID excludes
// intraoral surfaces, tooth rows (including tusks), globes and socket lining.
struct DG_Zones {
    hair: f32, jaw: f32, brow: f32, lash: f32, moustache: f32, ear: f32,
    temporal: f32, fuzz: f32, upper_lip: f32, can_grow: bool, cheek_edge: f32,
}
fn dg_zones(p: vec3f, mask: vec3f, c: DG_Cfg, r: DG_Recipe) -> DG_Zones {
    let q = dg_local(p,c);
    let x = abs(q.x);
    let temple = smoothstep(.35,.8,x);
    let front = smoothstep(.05,.7,q.z);
    let u = atan2(q.x,q.z)*80.;
    let border = mix(-.45,.57,front) + front*(.08*temple + .16*(.6-r.pigment.x)*.5)
        + .25*temple*(1.-front);
    let scar = dg_scar_weight(p,c);
    let hair = (q.y-border)/c.ellip_inv_by.y + dg_scallop(u,r.border.yzw)-18.*scar;
    let face = smoothstep(.28,.61,q.z);
    // The dry root rows sit about 1 mm outside the GNM lid apex and nadir.
    // The old upper arc reached the supratarsal fold at the pupil.
    let eye = dg_lid_coords(q);
    let arc = sqrt(max(0.,1.-eye.x*eye.x));
    let lid = eye.y-select(-.040,.064,eye.y>=0.)*arc;
    let lash = (1.-smoothstep(.003,.014,abs(lid)))*(1.-smoothstep(.82,1.02,abs(eye.x)))*face;
    let brow_u = (x-.38)/.25;
    let brow_y = .216-.037*brow_u-.027*brow_u*brow_u;
    let brow_width = mix(.042,.023,smoothstep(.18,1.,brow_u));
    let brow = (1.-smoothstep(.007,brow_width,abs(q.y-brow_y)))*
        (1.-smoothstep(.19,.285,abs(x-.38)))*face;
    let lip = length(vec2f(x/.36,(q.y+.596)/.103));
    let lip_mask = smoothstep(.02,.18,max(mask.x,mask.y));
    // Measure from the paired canine exits in skull coordinates. Keep
    // signed distances continuous even where no follicle can be bound.
    let tusk_d = length(vec2f((x-.24)/.115,(q.y+.63)/.135));
    let tusk_mask = select(0.,face*(1.-smoothstep(.72,1.35,tusk_d)),r.has_tusks);
    let nose = face>.5 && x<.218 && q.y> -.405 && q.y< -.242;
    let lip_y = q.y+.12*smoothstep(.22,.48,x);
    let upper = face*(1.-smoothstep(.34,.54,x))*smoothstep(-.55,-.46,lip_y)*
        (1.-smoothstep(-.43,-.36,lip_y))*(1.-tusk_mask)*(1.-lip_mask)*smoothstep(1.12,1.36,lip);
    let cheek = -.56+.41*smoothstep(.24,.97,x);
    let rear_z = mix(-.18,.14,smoothstep(-.92,-.18,q.y));
    var scallop = dg_scallop(80.*q.x+55.*q.y,vec3f(4.2,2.1,1.1));
    var cheek_edge = 0.;
    if c.cam.w==0. {
        // Skull azimuth keeps the scallops moving along both cheeks. A
        // diagonal XY projection nearly stops on the rising left edge.
        let depth = 110.*(cheek-q.y);
        let cheek_band = smoothstep(.29,.48,x)*smoothstep(.02,.28,q.z)*
            (1.-smoothstep(12.,27.,abs(depth)));
        if cheek_band>0. {
            scallop=mix(scallop,dg_scallop(u+.12*depth,vec3f(6.8,3.3,1.55)),cheek_band);
            let gaps = .58*sin(.29*u+.22*depth)+.42*cos(.47*u-.35*depth);
            cheek_edge=cheek_band*(.35+.65*smoothstep(-.65,.68,gaps));
        }
    }
    var jaw = min(min(cheek-q.y,q.y+.992),.72*(q.z-rear_z))*110.+scallop;
    let margin = select(lip-1.12,min(lip-1.12,tusk_d-1.),r.has_tusks);
    jaw = mix(jaw,min(jaw,14.*margin),face)-18.*(lip_mask+scar);
    let ear = smoothstep(.25,.75,mask.z);
    let can_grow = !nose && scar<=.35 && tusk_mask<.5 && max(mask.x,mask.y)<=.035 &&
        (face<=.5 || lip>=1.12);
    // Vellus clears the whole socket, independent of the lash row width.
    let socket = (x-.39)/.19;
    let bare = (abs(socket)>1.2 || abs(q.y-.03-.009*socket)>.105) && hair<0. && q.y> -1.12;
    let temple_uv = vec2f((x-.735+.24*(q.y-.50))/.22,(q.y-.50)/.29);
    let temple_patch = (1.-smoothstep(.30,1.,length(temple_uv)))*front*smoothstep(-8.,9.,hair);
    return DG_Zones(hair,jaw,brow*(1.-scar),lash,upper,ear,temple_patch,
        select(0.,1.,can_grow && (bare || ear>.5)),upper,can_grow,cheek_edge);
}
fn dg_beard_tufts(q: vec3f, r: DG_Recipe) -> f32 {
    if !r.has_tusks { return 1.; }
    let tufts = .35+.65*smoothstep(-.3,.4,sin(q.x*21.+q.y*8.)+cos(q.y*17.));
    return tufts*(1.-smoothstep(-.9,-.55,q.y));
}
fn dg_weight(k: u32, z: DG_Zones, q: vec3f, r: DG_Recipe) -> f32 {
    if !z.can_grow || z.ear>=.5 { return 0.; }
    let w = r.border.x;
    let beard_width = select(mix(14.,16.,1.-smoothstep(-.96,-.72,q.y)),9.,r.coils)+5.*z.cheek_edge;
    let fade = smoothstep(0.,beard_width,z.jaw);
    let scalp = pow(smoothstep(-.1*w,1.5*w,z.hair),1.4);
    switch k {
        case DG_BABY: { return pow(smoothstep(-w,0.,z.hair),1.8)*(1.-smoothstep(0.,w,z.hair)); }
        case DG_BEARD: { return fade*dg_beard_tufts(q,r)*(1.-.56*z.cheek_edge); }
        case DG_STUBBLE: {
            let outer = -.28*beard_width-4.*z.cheek_edge;
            return smoothstep(outer,0.,z.jaw)*(1.-fade)*(1.-.68*z.cheek_edge);
        }
        case DG_MOUSTACHE: { return z.moustache*mix(.55,1.,smoothstep(0.,.08,abs(q.x))); }
        case DG_BROW: { return z.brow; }
        case DG_LASH: { return z.lash*select(.46,1.,dg_lid_coords(q).y>=0.); }
        case DG_BRAID, DG_WISP: { return z.temporal; }
        case DG_FADE: { return smoothstep(-.5*w,.5*w,z.hair)*(1.-smoothstep(8.,24.,z.hair)); }
        case DG_KNOT: { return scalp*smoothstep(-.15,.25,q.y); }
        case DG_TAIL: { return scalp*(1.-smoothstep(.12,.34,length(q.xy-vec2f(0,.22))))*step(q.z,-.55); }
        case DG_BUN: { return scalp*(1.-smoothstep(.14,.46,length(q.xy-DG_CHIGNON.xy)))*step(q.z,0.); }
        case DG_CROWN: { return scalp*smoothstep(5.,24.,z.hair); }
        default: { return scalp; }
    }
}

// The fourth word of each UV bin is spare. The first two track successful
// deposits across the entire bake, independent of the view and of clay mode.
const DG_ROOT_COUNT = 3u;
const DG_VOLUME_ROOT_COUNT = 7u;
const DG_BLOCK = 128u;
const DG_FACE_CAP = 147456u;

@compute @workgroup_size(1)
fn dg_invalidate_bake() {
    DG_BakeJobs[0]=vec4u(0);
}

// Indirect dispatch reads xyz only. Validate the cache against the actual
// configured subject and tier after the rig and config producers have run.
// A consumed dirty flag alone cannot certify a populated strand buffer.
@compute @workgroup_size(1)
fn dg_prepare_bake() {
    let subject = u32(DG_GroomCfg[0].w);
    let subject_key = 1u+subject;
    let tier = u32(DG_GroomCfg[6].w);
    let cached = DG_BakeJobs[0].w==subject_key && DG_BakeJobs[1].w==tier &&
        DG_Density[DG_ROOT_COUNT]!=0u && (DG_StrandMeta[1].y&127u)!=0u &&
        (!DG_RECIPES[subject].coils || DG_Density[DG_VOLUME_ROOT_COUNT]!=0u);
    let run = select(1u,0u,cached);
    let strands = (arrayLength(&DG_StrandMeta)/2u+63u)/64u;
    DG_BakeJobs[0]=vec4u(run*(DG_FACE_CAP/64u),1,1,subject_key);
    DG_BakeJobs[1]=vec4u(run*(9u*DG_FACE_CAP/DG_BLOCK/64u),1,1,tier);
    DG_BakeJobs[2]=vec4u(run,1,1,0);
    DG_BakeJobs[3]=vec4u(run*strands,1,1,0);
    DG_BakeJobs[4]=vec4u(run*(DG_VELLUS_MAX_TRIS/64u),1,1,0);
    DG_BakeJobs[5]=vec4u(run*((arrayLength(&DG_Density)+127u)/128u),1,1,0);
    DG_BakeJobs[6]=vec4u(run*128u,128,1,0);
    DG_BakeJobs[7]=vec4u(run*(DG_VOL_SIZE.x/4u),DG_VOL_SIZE.yz/4u,0);
}

// Nine inclusive integer CDFs over rest area. Write every face once, even
// the zero tail after the last corner of the active tier. Scan that tail too
// so each distribution ends in its total on both the small and large cage.
@compute @workgroup_size(64)
fn dg_patch_mass(@builtin(global_invocation_id) gid: vec3u) {
    let face = gid.x;
    if face>=DG_FACE_CAP { return; }
    let c = dg_cfg();
    let s = u32(c.cam.w);
    let r = DG_RECIPES[s];
    let i = dg_patch(c,face);
    if i==0u || DG_HeadTopo[i].w!=0u {
        for (var k=0u; k<9u; k++) { DG_MassOut[k*DG_FACE_CAP+face]=0u; }
        return;
    }
    let ids = dg_indices(i);
    let a = dg_vertex(ids.x,2);
    let b = dg_vertex(ids.y,2);
    let d = dg_vertex(ids.z,2);
    let p = (a+b+d)/3.;
    let q = dg_local(p,c);
    var z = dg_zones(p,dg_interp(ids,vec3f(1./3.),3),c,r);
    let normal = cross(b-a,d-a);
    let area = length(normal);
    // The exterior chart wraps inside the palpebral rim. Reject that
    // back wall before sampling so emergence cannot push into the globe.
    z.lash *= smoothstep(0.,.40,normal.z/max(area,1e-8));
    for (var k=0u; k<8u; k++) {
        let f = DG_FAMILIES[s*8u+k];
        var mass = 0u;
        if f.count!=0u { mass=u32(round(128.*area*dg_weight(f.kind,z,q,r))); }
        DG_MassOut[k*DG_FACE_CAP+face]=mass;
    }
    DG_MassOut[8u*DG_FACE_CAP+face]=u32(z.fuzz);
}
@compute @workgroup_size(64)
fn dg_patch_blocks(@builtin(global_invocation_id) gid: vec3u) {
    let base = DG_BLOCK*gid.x;
    var sum = 0u;
    for (var j=0u; j<DG_BLOCK; j++) {
        sum+=DG_MassOut[base+j];
        DG_MassOut[base+j]=sum;
    }
}
@compute @workgroup_size(9)
fn dg_patch_prefix(@builtin(local_invocation_index) lane: u32) {
    var sum = 0u;
    for (var i=DG_BLOCK-1u; i<DG_FACE_CAP; i+=DG_BLOCK) {
        let addr = lane*DG_FACE_CAP+i;
        sum+=DG_MassOut[addr];
        DG_MassOut[addr]=sum;
    }
}
fn dg_face_at(slot: u32, pick: u32) -> u32 {
    let base = slot*DG_FACE_CAP;
    var lo = 0u; var hi = DG_FACE_CAP/DG_BLOCK-1u;
    loop {
        if lo>=hi { break; }
        let mid = (lo+hi)/2u;
        if DG_Mass[base+(mid+1u)*DG_BLOCK-1u]<=pick { lo=mid+1u; } else { hi=mid; }
    }
    lo*=DG_BLOCK;
    hi=lo+DG_BLOCK-1u;
    var local = pick;
    if lo>0u { local-=DG_Mass[base+lo-1u]; }
    loop {
        if lo>=hi { break; }
        let mid = (lo+hi)/2u;
        if DG_Mass[base+mid]<=local { lo=mid+1u; } else { hi=mid; }
    }
    return lo;
}

// Sample the rest surface for both engines. A strand owns two header rows:
// u32x4 vertex triplet + barycentric pair, then first CP, packed
// [tutam:16 | family:8 | CP count:8], chart UV, half2(grey, density).
// Two rows/CP: orthonormal local offset + radius, then rest xyz + taper t.
// Encoded offsets are independent of expression stretch. No CP header gaps.
fn dg_flow(k: u32, q: vec3f, r: DG_Recipe, coin: f32) -> vec3f {
    let side = select(-1.,1.,q.x>0.);
    let lateral = saturate((abs(q.x)-.12)*1.9);
    switch k {
        case DG_SWEEP: { return vec3f(.75*sign(q.x-r.part/80.),.32,-1); }
        case DG_BROW: {
            let lift = mix(1.35,-.21,lateral)+select(0.,1.42,r.has_tusks && coin<.20);
            return vec3f(side,lift,.18);
        }
        case DG_LASH: { return vec3f(side*(.13+.35*lateral),select(-.64,.55,dg_lid_coords(q).y>=0.),1); }
        case DG_MOUSTACHE: { return vec3f(side,-.9,.25); }
        case DG_BEARD, DG_STUBBLE: { return vec3f(-.28*side,-1,.16); }
        case DG_BRAID, DG_WISP: { return vec3f(side*.25,-1,.08); }
        case DG_BABY: { return mix(vec3f(side,.17,-.65),vec3f(.55*side,-.62,.44),smoothstep(.32,.75,q.z)); }
        default: { return vec3f(.19*side,.24,-1); }
    }
}
struct DG_Guide {
    p: vec3f, n: vec3f, h: vec3f, b: vec3f,
    len: f32, lat: f32, phase: f32, strand: u32, seed: f32, line: f32,
    root_gap: f32,
}
// All three bundles cross at the same heights even with staggered roots
// and tips. A 110 mm pitch leaves about four controls per revolution.
fn dg_braid_phase(y: f32, strand: u32) -> f32 {
    return -y*(2.*DG_PI/110.)+f32(strand%3u)*2.0943951;
}
fn dg_plait(g: DG_Guide, f: DG_Family, t: f32, spine: vec3f, radius: f32) -> vec3f {
    let u = t*smoothstep(0.,28.,t*g.len);
    let phase = f32(g.strand%3u)*2.0943951;
    let theta = select(2.*DG_PI*f.turns*u+phase,dg_braid_phase(spine.y,g.strand),f.kind==DG_BRAID);
    let sub = g.phase+1.8*theta;
    let cinch = select(.42+.58*smoothstep(.0,.082,abs(t-.9)),1.,f.kind==DG_BRAID);
    let env = radius*mix(1.,.58,pow(t,1.3))*cinch;
    let twist = vec2f(cos(theta),.62*sin(theta))+.36*vec2f(cos(sub),sin(sub));
    return spine+env*smoothstep(0.,.115,t)*vec3f(twist.x,0,twist.y);
}
fn dg_sweep_curve(g: DG_Guide, k: u32, t: f32, c: DG_Cfg) -> vec3f {
    let q = dg_local(g.p,c);
    let dest = select(DG_CHIGNON,vec3f(0,.18,-1.04),k==DG_KNOT)+vec3f(.1*sin(g.phase),.08*g.seed,0);
    // A normalized chord accelerates sharply when a frontal root is
    // opposite the tie. Space both kinds of sweep by angle along the skull.
    let part = DG_RECIPES[u32(c.cam.w)].part;
    let side = select(-1.,1.,g.p.x-c.ellip_ctr_bx.x>part);
    let loose = smoothstep(120.,240.,g.len);
    let a = normalize(q);
    let b = normalize(dest);
    let angle = acos(clamp(dot(a,b),-1.,1.));
    let bow = sin(DG_PI*t);
    let spread = select(.07+.15*loose,.035,k==DG_KNOT);
    let arch = vec3f(side*spread,.08,0)*bow;
    let dir = normalize(a*cos(angle*t)+dg_tangent(a,b)*sin(angle*t)+arch);
    let shell = mix(length(q),length(dest),t)+(.024+.022*g.seed+.012*loose)*bow;
    return c.ellip_ctr_bx.xyz+dir*shell/c.ellip_inv_by.xyz;
}
fn dg_curve(g: DG_Guide, f: DG_Family, t: f32, c: DG_Cfg) -> vec3f {
    let k = f.kind;
    let s = g.len*select(t,pow(t,1.3),k==DG_FLOW);
    let side = select(-1.,1.,g.p.x>c.ellip_ctr_bx.x);
    let wiggle = sin(g.phase+6.28*t)-sin(g.phase);
    let bend = g.b*(g.lat*t*t+.016*g.len*wiggle);
    let q = dg_local(g.p,c);
    switch k {
        case DG_FLOW: {
            let part = DG_RECIPES[u32(c.cam.w)].part+1.3*sin(.16*g.p.z)+.65*sin(g.phase);
            let part_side = select(-1.,1.,g.p.x-c.ellip_ctr_bx.x>part);
            // Keep the order of the follicles around the head. Rear locks
            // fill the nape, while the temples sweep to either side of it.
            let ripple = sin(19.*q.x+11.*q.z+4.*q.y);
            let layer = smoothstep(-.18,1.13,.73*abs(q.x)+.44*q.z+.28+.08*ripple+.12*(g.seed-.5));
            let az = 1.11*layer;
            // Low rear roots already face the fall. Keep their short arc
            // descending instead of turning back up toward the ear.
            let nape = 1.-smoothstep(-.80,-.32,q.z);
            let dest = vec3f(part_side*sin(az),min(q.y+.025-.31*nape,.12+.075*layer),-cos(az));
            let a = normalize(q);
            let b = normalize(dest);
            let angle = acos(clamp(dot(a,b),-1.,1.));
            let arc_mm = max(mix(94.,138.,smoothstep(-.74,.23,q.z)),102.*angle);
            let u = saturate(s/arc_mm);
            let fringe = smoothstep(.45,.8,q.z);
            let arch = vec3f(.14*part_side,.12-.15*fringe,0)*sin(DG_PI*u)*smoothstep(0.,.78,angle);
            let dir = normalize(a*cos(angle*u)+dg_tangent(a,b)*sin(angle*u)+arch);
            let shell = mix(length(q),1.03,u)+(.024+.022*g.seed)*sin(DG_PI*u);
            let crown = c.ellip_ctr_bx.xyz+dir*shell/c.ellip_inv_by.xyz;
            let fall = max(0.,s-(arc_mm-30.));
            // Let the outer layers roll forward beside the neck, then
            // back over the shoulders. The long wave spans 3+ segments.
            let drape = smoothstep(0.,96.,fall);
            let shoulder = smoothstep(95.,182.,fall);
            let wave = .038*fall+9.*layer+.8*ripple+.5*part_side;
            let spread = (16.+10.*g.seed)*layer+6.*sin(wave);
            let depth = 18.*layer+7.*cos(wave)+10.*(g.seed-.5);
            let p = crown+vec3f(part_side*spread*drape,-fall,depth*drape-30.*shoulder-.047*fall)
                +.55*bend+g.b*(3.5*t*sin(.038*s+g.phase));
            // The fitted hull excludes the pinnae. Sweep up on approach
            // and behind the ear as the curtain falls past the helix.
            let ear = p-c.ellip_ctr_bx.xyz-vec3f(part_side*78.,-4,-21);
            let tuck = (1.-smoothstep(18.,45.,length(ear)))*smoothstep(0.,.18,t);
            let arc = mix(vec3f(0,10,-27),vec3f(0,27,-10),smoothstep(-18.,14.,ear.z));
            return p+tuck*arc;
        }
        case DG_BRAID, DG_WISP: {
            // The plaits pass in front of the helix while the curtain
            // travels behind it. Keep room for the full plait radius.
            let y = g.p.y-s-c.ellip_ctr_bx.y;
            let sway = sin(.039*(y+20.)+.44*side);
            let cheek_x = side*(68.+6.5*sway+7.*smoothstep(65.,155.,-y));
            let cheek_z = 24.-28.*smoothstep(16.,95.,-y)-24.*smoothstep(112.,185.,-y);
            let axis = c.ellip_ctr_bx.xyz+vec3f(cheek_x,y,cheek_z);
            let spine = mix(g.p+g.h*s,axis,smoothstep(0.,43.,s));
            if k==DG_WISP {
                let flutter = g.phase+.052*s;
                let loose = vec3f(side*(13.*(g.seed-.5)+7.*sin(flutter)),0,7.*cos(flutter));
                return spine+smoothstep(0.,38.,s)*loose+.55*bend;
            }
            // Offset the whole cross section before twisting it. Projecting
            // every strand to the same plane flattens the under-crossings.
            let radius = 6.3+1.7*g.seed;
            let axis_clear = dg_skull_repel(spine+.23*bend,g,t,radius+3.,c);
            return dg_plait(g,f,t,axis_clear,radius);
        }
        case DG_TAIL: {
            let axis = mix(g.p,vec3f(0,320,-78),smoothstep(0.,32.,s))+vec3f(0,-.92*s,-.07*s);
            return dg_plait(g,f,t,axis,8.5)+.32*bend;
        }
        case DG_BEARD: {
            let gravity = smoothstep(5.,26.,s);
            let axis = g.p+s*mix(.79*g.h+.46*g.n,vec3f(0,-1,.09),gravity);
            if c.cam.w==3. {
                // Five segments resolve at most 1.4 turns on the longest
                // guards. Keep the curl off the skin as gravity takes over.
                let theta = g.phase+.17*s+.9*t;
                let curl = g.b*sin(theta)+g.n*(.62+.55*cos(theta));
                return axis+smoothstep(0.,.4,t)*(g.b*g.lat+min(.14*g.len,3.8)*curl);
            }
            return axis+.65*bend;
        }
        case DG_PIN, DG_KNOT: { return dg_sweep_curve(g,k,t,c)+bend; }
        case DG_BUN: {
            let hub = c.ellip_ctr_bx.xyz+DG_CHIGNON/c.ellip_inv_by.xyz;
            let start = atan2(g.p.y-hub.y,g.p.x-hub.x)+.35*(g.seed-.5);
            let a = start+t*smoothstep(0.,.25,t)*f.turns*2.*DG_PI;
            let loop_r = g.len/8.+3.*cos(3.*a)+select(0.,6.*t,g.seed<.15);
            let p = hub+vec3f(loop_r*cos(a),.88*loop_r*sin(a),-11.+7.*sin(3.*a+g.phase));
            return mix(g.p,p,smoothstep(0.,.25,t))+.24*bend;
        }
        case DG_LASH: {
            // A J curl leaves the lid almost straight. The cubic bends
            // the distal third upward as forward growth slows. Sample the
            // same guide at three segments for tiles or twelve for coils.
            let outer = smoothstep(.26,.55,abs(q.x));
            let out = normalize(vec3f(side*(.04+.31*outer+.12*g.seed),0,1));
            let fan = 1.-.24*(1.-smoothstep(.25,.39,abs(q.x)));
            if dg_lid_coords(q).y>=0. {
                let hook = t*t*(.86+.14*g.seed);
                return g.p+s*fan*((1.-.30*hook)*out+vec3f(0,.11+.39*hook,0))+.10*bend;
            }
            return g.p+.64*s*fan*((1.-.12*t)*out-vec3f(0,.28+.24*t,0))+.07*bend;
        }
        case DG_BROW: {
            // The lateral tail lies flatter. Scale its fall by strand
            // length so a new, short hair cannot turn back into the brow.
            let tail = smoothstep(.39,.63,abs(q.x));
            let comb = g.h+mix(.21,.12,tail)*g.n;
            return g.p+s*comb+bend-vec3f(0,s*t*(.11+.09*tail),0);
        }
        case DG_BABY: {
            let arc = select(1.1+g.seed*1.4,2.*DG_PI*(f.turns+.13*(g.seed-.5)),f.turns>0.);
            let angle = arc*t;
            let a = g.len/arc;
            return g.p+a*(g.h*sin(angle)+g.b*(1.-cos(angle)))+
                g.n*min(.27*s,1.1+.06*s)+.44*bend;
        }
        case DG_SWEEP: {
            let theta = s/93.;
            return g.p+93.*sin(theta)*g.h+g.n*(93.*(cos(theta)-1.)+3.8*sin(t*2.5))+bend;
        }
        default: { return g.p+s*(g.h*(.81-.17*t)+g.n*(.59-.22*t))+bend; }
    }
}
fn dg_coil_curve(g: DG_Guide, f: DG_Family, t: f32, c: DG_Cfg) -> vec3f {
    if f.kind==DG_LASH || f.kind==DG_BABY { return dg_curve(g,f,t,c); }
    if f.kind==DG_BROW {
        let curl = sin(2.*DG_PI*t*f.turns+g.phase)-sin(g.phase);
        return dg_curve(g,f,t,c)+.48*curl*g.b;
    }
    let fade = select(1.,smoothstep(-3.,24.,g.line),f.kind==DG_FADE);
    let high = f.kind==DG_CROWN || f.kind==DG_FADE;
    let axis = normalize(mix(g.h,g.n,select(.43,.86,high)));
    let a = dg_tangent(axis,g.b);
    let b = cross(axis,a);
    let theta = 2.*DG_PI*t*(f.turns+.14*(g.seed-.5))+g.phase;
    let curl = a*(cos(theta)-cos(g.phase))+b*(sin(theta)-sin(g.phase));
    let height = mix(1.4,g.len,fade);
    let gather = select(.52,.14,g.seed<.22);
    return g.p+axis*height*t+g.b*g.lat*t*gather+curl*min(1.55,.19*height)*smoothstep(0.,.32,t);
}
fn dg_attach(ids: vec3u, row: u32) -> mat3x3f {
    return fiber::basis(dg_vertex(ids.x,row),dg_vertex(ids.y,row),dg_vertex(ids.z,row));
}
fn dg_cell(r: DG_Recipe, k: u32) -> vec3f {
    switch k {
        case DG_BEARD, DG_MOUSTACHE, DG_STUBBLE: {
            if r.coils { return vec3f(1.95,.42,.52); }
            return select(vec3f(2.4,.65,.48),vec3f(2.8,.58,.62),r.has_tusks);
        }
        case DG_BROW: { return select(vec3f(1.8,.70,.38),vec3f(2.1,.58,.68),r.has_tusks); }
        default: { return r.clump; }
    }
}
// Convert a correlated mixture back to a uniform variate. Direct thresholding
// of the triangular distribution nearly erases an eight-percent silver cohort.
fn dg_silver(code: u32, seed: u32, r: DG_Recipe, k: u32, q: vec3f, beard: bool) -> f32 {
    if k==DG_LASH || (r.coils && k==DG_BROW) || r.pigment.z==0. { return 0.; }
    let x = .55*(f32(code&15u)+.5)/16.+.45*dg_rand(seed);
    let d = max(vec2f(x)-vec2f(.55,.45),vec2f(0));
    let percentile = saturate((x*x-dot(d,d))/(2.*.55*.45));
    let temple = .26*smoothstep(.47,.85,abs(q.x));
    let chin = select(.18,.06,r.coils)*(1.-smoothstep(-.84,-.61,q.y));
    var fraction = r.pigment.z;
    if beard { fraction+=chin; }
    if k==DG_SWEEP { fraction+=temple; }
    if k==DG_BROW { fraction*=.82; }
    return smoothstep(.97,1.03,percentile+min(1.,fraction));
}
fn dg_cranial(k: u32) -> bool {
    switch k {
        case DG_SWEEP, DG_FLOW, DG_PIN, DG_BUN, DG_KNOT, DG_TAIL, DG_BRAID, DG_WISP: { return true; }
        default: { return false; }
    }
}

fn dg_skull_plane(p: vec3f, g: DG_Guide, c: DG_Cfg) -> vec4f {
    let center = c.ellip_ctr_bx.xyz+vec3f(0,4,-6);
    let axes = vec3f(78,102,96);
    let q = (p-center)/axes;
    let n = fiber::safely(q/axes,g.n);
    let scale = clamp(length((g.p-center)/axes),.985,1.08);
    // Legacy topologies use the tangent to the root-scaled ellipsoid.
    var plane = vec4f(n,dot(center,n)+scale*length(axes*n));
    let info = DG_HeadTopo[3];
    let first = info.x+u32(c.cam.w)*info.w;
    if info.w==544u && first+544u<=arrayLength(&DG_HeadTopo) {
        // The nearest support plane bounds both tiers, even between
        // vertices. Search near the ellipsoid normal to avoid a hull scan.
        let az = i32(round(atan2(n.x,n.z)*(16./DG_PI)));
        let el = i32(round(asin(clamp(n.y,-1.,1.))*(16./DG_PI)))+8;
        var best = -1e6;
        for (var y=max(0,el-2); y<=min(16,el+2); y++) {
            for (var x=az-2; x<=az+2; x++) {
                let candidate = bitcast<vec4f>(DG_HeadTopo[first+u32(y*32+((x+32)%32))]);
                let gap = dot(candidate.xyz,p)-candidate.w;
                if gap>best { best=gap; plane=candidate; }
            }
        }
    }
    return plane;
}
fn dg_skull_repel(p: vec3f, g: DG_Guide, t: f32, clear_mm: f32, c: DG_Cfg) -> vec3f {
    if t==0. { return g.p; }
    let plane = dg_skull_plane(p,g,c);
    // Measure concavity once at the follicle. Measuring the root against
    // a later control's plane would also subtract the curvature of the skull.
    let clear_t = mix(.45,clear_mm,smoothstep(0.,.32,t));
    let support = plane.w-g.root_gap*(1.-smoothstep(0.,.35,t));
    var lifted = p+max(0.,clear_t+support-dot(p,plane.xyz))*plane.xyz;
    let neck = lifted-c.ellip_ctr_bx.xyz-vec3f(0,-65,-20);
    if neck.y<0. {
        let outwards = fiber::safely(vec3f(neck.x,0,neck.z),vec3f(0,0,-1));
        lifted+=outwards*max(0.,56.+clear_t-length(neck.xz))*smoothstep(0.,12.,-neck.y);
    }
    return lifted;
}

@compute @workgroup_size(64)
fn dg_bake_strands(@builtin(global_invocation_id) gid: vec3u) {
    let id = gid.x;
    if id>=arrayLength(&DG_MetaOut)/2u { return; }
    DG_MetaOut[2u*id+1u]=vec4u(0);
    let c = dg_cfg();
    let s = u32(c.cam.w);
    let r = DG_RECIPES[s];
    var ordinal = id;
    var first = 0u;
    var slot = 0u;
    var f: DG_Family;
    for (; slot<8u; slot++) {
        f=DG_FAMILIES[8u*s+slot];
        if ordinal<f.count { break; }
        ordinal-=f.count;
        first+=f.count*(f.segs+1u);
    }
    if slot==8u { return; }
    first+=ordinal*(f.segs+1u);
    // Even a disabled strand retains its CP extent. Its slots are invalidated
    // during projection so a recipe switch cannot expose stale segments.
    let k = f.kind;
    let tag = (k<<8u)|(f.segs+1u);
    DG_MetaOut[2u*id+1u]=vec4u(first,tag|0x80u,0,0);
    if f.segs==0u || f.segs>15u || first+f.segs>=arrayLength(&DG_CPsOut)/2u { return; }
    if r.coils && (id>=DG_COIL_CAP || f.segs!=DG_COIL_SEGS) { return; }
    let seed = dg_hash(id+3541u);
    let mass = DG_Mass[(slot+1u)*DG_FACE_CAP-1u];
    if mass==0u { return; }
    let u = (f32(ordinal)+dg_rand(seed))/f32(f.count);
    let face = dg_face_at(slot,min(mass-1u,u32(u*f32(mass))));
    let i = dg_patch(c,face);
    if i==0u { return; }
    let ids = dg_indices(i);
    var ab = fract(vec2f(.75487767,.56984029)*f32(id)+.09*vec2f(dg_rand(seed+1u),dg_rand(seed+2u)));
    if ab.x+ab.y>1. { ab=vec2f(1)-ab; }
    // A positive triangle weight certifies its centroid only. Contract the
    // jitter toward it and retest the *quantized* bind, including scar cuts.
    var bary: vec3f;
    var root: vec3f;
    var q: vec3f;
    var z: DG_Zones;
    for (var attempt=0u; attempt<5u; attempt++) {
        bary=dg_bary(dg_pair(ab));
        root=dg_interp(ids,bary,2);
        q=dg_local(root,c);
        z=dg_zones(root,dg_interp(ids,bary,3),c,r);
        if dg_weight(k,z,q,r)>0. { break; }
        if attempt==4u { return; }
        ab=mix(ab,vec2f(1./3.),select(.58,1.,attempt==3u));
    }
    let uv = bitcast<vec2f>(DG_HeadTopo[i].yz)*bary.x+bitcast<vec2f>(DG_HeadTopo[i+1u].yz)*bary.y+
        bitcast<vec2f>(DG_HeadTopo[i+2u].yz)*bary.z;
    let frame0 = dg_attach(ids,2);
    let n = frame0[2];
    let coin = dg_rand(seed+3u);
    let h = dg_tangent(n,dg_flow(k,q,r,coin));
    let b = cross(n,h);
    let face_hair = k==DG_BEARD || k==DG_MOUSTACHE || k==DG_STUBBLE;
    let short = k==DG_BROW || face_hair || k==DG_BABY;
    let cell = dg_cell(r,k);
    let code = dg_tutam_encode(root,h,n,min(.5*(f.len.x+f.len.y),28.),cell,select(.64,.32,k==DG_WISP));
    let pull = select(c.tutam_b.w,cell.z,face_hair || k==DG_BROW);
    var lat = (f32((code>>4u)&15u)/7.5-1.)*1.6*pull;
    // The clump that shades together also turns together. Let boundary
    // hairs escape the guide. Keep individual phases on fine orbital
    // hairs and wisps.
    let tuft = code&15u;
    let edge = f32((code>>8u)&15u)/15.;
    let loose = k==DG_BROW || k==DG_LASH || k==DG_WISP || k==DG_BABY;
    let gather = select(pull*(1.-smoothstep(.52,1.,edge)),0.,loose);
    let wave = dg_rand(seed+4u);
    // Take the shortest arc on the phase circle across the 0/1 seam.
    let turn = fract(dg_rand(tuft+173u)-wave+.5)-.5;
    var phase = (wave+gather*turn)*2.*DG_PI;
    let lift = mix(coin,(f32(tuft)+.5)/16.,gather);
    var growth = select(select(1.,.46,coin<.24),1.48,coin>.92);
    if s==3u && k==DG_BEARD {
        // Gather toward the long centres of irregular locks around the
        // jaw. Use rest arc length so a short neighbour follows the same
        // curl until it ends, even on a moving chin.
        let arc = 80.*atan2(q.x,q.z);
        let lock_angle = .34*arc+.86*sin(.16*arc+.065*root.y);
        let length_bias = .46*coin+.54*(.5+.5*cos(lock_angle));
        growth=mix(.55,1.35,smoothstep(.10,.90,length_bias));
        lat-=1.95*sin(lock_angle);
        phase=.13*arc+.65*sin(.21*arc)+.52*sin(phase);
    }
    var len = mix(f.len.x,f.len.y,dg_rand(seed+5u))*select(1.,growth,short);
    var feather = 1.;
    if s==0u && (k==DG_BEARD || k==DG_STUBBLE) {
        let sprout = smoothstep(0.,.42,z.cheek_edge)*(1.-smoothstep(-4.,16.,z.jaw));
        // Scale the transverse clump pull too. It can exceed the entire
        // length of a newly emerged bristle.
        len*=1.-.76*sprout;
        lat*=1.-.76*sprout;
        feather=1.-.48*sprout;
    }
    let strand = select(ordinal,id,k==DG_BRAID);
    var guide = DG_Guide(root,n,h,b,len,lat,phase,strand,lift,z.hair,0.);
    if dg_cranial(k) {
        let plane = dg_skull_plane(root,guide,c);
        guide.root_gap=max(0.,plane.w-dot(root,plane.xyz));
    }
    let grey = dg_silver(code,seed+6u,r,k,q,face_hair);
    let r0 = mix(f.radius.x,f.radius.y,dg_rand(seed+7u))*.001;
    if k==DG_BABY { feather=mix(.50,1.,smoothstep(-r.border.x,r.border.x,z.hair)); }
    if k==DG_BROW { feather=1.-.30*smoothstep(.46,.65,abs(q.x)); }
    let lash = k==DG_LASH;
    let upper = lash && dg_lid_coords(q).y>=0.;
    let taper = select(select(.76,.88,k==DG_BROW || k==DG_BABY),.96,lash);
    let density = select(select(1.8,.75,face_hair),.28,short && !face_hair)*feather;
    DG_MetaOut[2u*id]=vec4u(ids,dg_pair(ab));
    DG_MetaOut[2u*id+1u]=vec4u(first,tag|(code<<16u),dg_pair(uv),fiber::pack_half2(vec2f(grey,density)));
    for (var j=0u; j<=f.segs; j++) {
        let t = f32(j)/f32(f.segs);
        var p: vec3f;
        if r.coils { p=dg_coil_curve(guide,f,t,c); } else { p=dg_curve(guide,f,t,c); }
        // Conserve subpixel coverage through the radius, including the
        // fine tip. A separate alpha taper would attenuate it twice.
        let radius = r0*feather*(.72+.28*smoothstep(0.,.14,t))
                   * (1.-taper*pow(t,select(1.48,1.20,upper)));
        var offset = transpose(frame0)*(p-root);
        // Keep emergence on the exterior side of the supporting plane.
        // Long locks later follow the skull, short lashes never cross the lid.
        if j==0u {
            offset=vec3f(0);
        } else if dg_cranial(k) {
            let clearance = select(2.6+1.8*guide.seed,1.2,k==DG_BRAID);
            p = dg_skull_repel(p,guide,t,clearance,c);
            if k==DG_FLOW {
                // Add loft after fitting the hull so replotted controls
                // keep the extra 4-6 mm. Leave the follicle and fall pinned.
                let radial = fiber::safely(dg_local(p,c)*c.ellip_inv_by.xyz,n);
                let loft = 5.+.65*sin(19.*q.x+11.*q.z+4.*q.y)+.7*(lift-.5);
                p+=radial*(loft*smoothstep(0.,.22,t)*smoothstep(-18.,24.,p.y-c.ellip_ctr_bx.y));
            }
            offset = transpose(frame0)*(p-root);
        } else if j<=1u || k==DG_LASH || short || r.coils {
            offset.z=max(offset.z,radius+.035+select(0.,.16*t*len,k==DG_LASH));
        }
        DG_CPsOut[2u*(first+j)]=vec4f(offset,radius);
        DG_CPsOut[2u*(first+j)+1u]=vec4f(root+frame0*offset,t);
    }
}

// One fixed-point histogram for the UV chart and the rest-space canopy.
// No floating point reduction and no workgroup memory in the bakes.
const DG_ROOT_WORDS = 4194304u;
fn dg_voxel(q: vec3u) -> u32 { return (q.z*DG_VOL_SIZE.y+q.y)*DG_VOL_SIZE.x+q.x; }
fn dg_inside(q: vec3i) -> bool { return all(q>=vec3i(0)) && all(q<vec3i(DG_VOL_SIZE)); }
fn dg_tint(r: DG_Recipe, t: f32, grey: f32) -> vec3f {
    let silver = select(vec3f(.54,.52,.49),vec3f(.16,.15,.14),r.coils);
    return mix(mix(r.root,r.tip,t),silver*(.85+.28*t),grey);
}
fn dg_part(p: vec3f, c: DG_Cfg, r: DG_Recipe) -> f32 {
    return (1.-smoothstep(.5,3.,abs(p.x-c.ellip_ctr_bx.x-r.part)))*c.misc.w;
}
@compute @workgroup_size(128)
fn dg_clear_density(@builtin(global_invocation_id) gid: vec3u) {
    if gid.x<arrayLength(&DG_DensityOut) { atomicStore(&DG_DensityOut[gid.x],0u); }
}
@compute @workgroup_size(64)
fn dg_deposit(@builtin(global_invocation_id) gid: vec3u) {
    if gid.x>=arrayLength(&DG_StrandMeta)/2u { return; }
    let h = DG_StrandMeta[gid.x*2u+1u];
    let count = h.y&255u;
    if count<2u || count>16u { return; }
    let c = dg_cfg();
    let r = DG_RECIPES[u32(c.cam.w)];
    let k = (h.y>>8u)&255u;
    let chart = vec2u(dg_uv(h.z)*1023.99);
    let detail = k==DG_LASH || k==DG_BROW;
    let beard = k==DG_BEARD || k==DG_STUBBLE || k==DG_MOUSTACHE;
    let p0 = DG_StrandCPs[2u*h.x+1u].xyz;
    let part = dg_part(p0,c,r);
    let ch = select(select(0u,1u,beard),2u,detail);
    // Sparse stubble contributes pits without the optical mass of a curl.
    let weight = select(1.,.33,k==DG_BABY || k==DG_STUBBLE)*select(1.-part,1.,detail||beard);
    atomicAdd(&DG_DensityOut[4u*(chart.y*1024u+chart.x)+ch],u32(round(256.*weight)));
    atomicAdd(&DG_DensityOut[DG_ROOT_COUNT],1u);
    if !r.coils || detail { return; }
    let grey = fiber::unpack_half2(h.w).x;
    var prev = p0;
    var contributed = false;
    for (var j=1u; j<count; j++) {
        let cp = DG_StrandCPs[2u*(h.x+j)+1u];
        let radius = DG_StrandCPs[2u*(h.x+j)].w;
        let q = vec3i(floor((.5*(prev+cp.xyz)-c.vol_min_sig.xyz)*c.vol_scale_ao.xyz));
        if dg_inside(q) {
            let mass = 2048.*radius*distance(cp.xyz,prev);
            let add = vec4u(round(mass*vec4f(dg_tint(r,cp.w,grey),1)));
            contributed = contributed || add.w!=0u;
            for (var i=0u; i<4u; i++) {
                atomicAdd(&DG_DensityOut[DG_ROOT_WORDS+4u*dg_voxel(vec3u(q))+i],add[i]);
            }
        }
        prev=cp.xyz;
    }
    if contributed { atomicAdd(&DG_DensityOut[DG_VOLUME_ROOT_COUNT],1u); }
}
@compute @workgroup_size(8,8)
fn dg_bake_root_maps(@builtin(global_invocation_id) gid: vec3u) {
    let p = vec2i(gid.xy);
    var sum = vec3f(0);
    var pit = 0.;
    for (var y= -6; y<=6; y++) {
        for (var x= -6; x<=6; x++) {
            let q = clamp(p+vec2i(x,y),vec2i(0),vec2i(1023));
            let a = 4u*u32(q.y*1024+q.x);
            let d = vec3f(f32(DG_Density[a]),f32(DG_Density[a+1u]),f32(DG_Density[a+2u]))/256.;
            sum+=d*(.35*exp(-.045*f32(x*x+y*y)));
            if x==0 && y==0 { pit=.35*saturate(dot(d,vec3f(.44,1.3,.9))); }
        }
    }
    let r = DG_RECIPES[u32(DG_GroomCfg[0].w)];
    let masks = vec3f(1)-exp(-sum*vec3f(.34,.22,.33));
    let tau = .90*r.mass.x*masks.x+.30*masks.y+.12*masks.z;
    textureStore(DG_RootOut,p,vec4f(tau,masks.x,masks.y+.4*masks.z,pit));
}
@compute @workgroup_size(4,4,4)
fn dg_bake_volume(@builtin(global_invocation_id) gid: vec3u) {
    var sum = vec4f(0);
    for (var i=0; i<27; i++) {
        let d = vec3i(i%3,(i/3)%3,i/9)-1;
        let q = vec3i(gid)+d;
        if !dg_inside(q) { continue; }
        let a = DG_ROOT_WORDS+4u*dg_voxel(vec3u(q));
        let weight = f32((2-abs(d.x))*(2-abs(d.y))*(2-abs(d.z)));
        sum+=weight*vec4f(vec4u(DG_Density[a],DG_Density[a+1u],DG_Density[a+2u],DG_Density[a+3u]));
    }
    let cell = vec4f(sum.rgb/max(sum.w,1.),1.-exp(-sum.w/(64.*2048.*.85)));
    DG_VolOut[dg_voxel(gid)]=pack4x8unorm(sqrt(saturate(cell)));
}

struct DG_RootSkinMod {
    direct_vis: f32, ambient_vis: f32, albedo_mul: vec3f, scalp_desat: f32, undercoat_mask: f32,
}
fn dg_skin_root_couple_packed(root: vec4f, nl: f32, jacobian_j: f32, forward: f32) -> DG_RootSkinMod {
    let inv_j = 1./max(.25,jacobian_j);
    let tau = root.x*inv_j;
    let sd = smoothstep(.08,.92,root.y);
    let kok = (vec3f(1)-vec3f(.11,.10,.12)*sd)*(vec3f(1)-vec3f(.09,.075,.065)*root.z)*
        (1.-.22*root.w);
    let vis = exp(-tau*vec2f(1./max(.15,nl),1.55*.785));
    return DG_RootSkinMod(mix(forward,1.,vis.x),mix(forward,1.,vis.y),
        pow(max(kok,vec3f(.01)),vec3f(inv_j)),sd,saturate(sd+root.z));
}
fn dg_root_map(uv: vec2f) -> vec4f {
    let size = vec2i(textureDimensions(DG_HairRootMap));
    let p = clamp(uv*vec2f(size)-.5,vec2f(0),vec2f(size-1));
    return dg_bilinear(DG_HairRootMap,p,size-1);
}
fn dg_skin_root_couple(uv: vec2f, nl: f32, jacobian_j: f32, forward: f32) -> DG_RootSkinMod {
    return dg_skin_root_couple_packed(dg_root_map(uv),nl,jacobian_j,forward);
}

// Keep scalp support across parting seams. Facial hair needs local root
// deposits even inside a fully eligible jaw. The chart's Z channel also
// includes brows and lashes, which must never seed a volumetric coat.
fn dg_anatomical_roots(uv: vec2f, p: vec3f, mask: vec3f, nl: f32, c: DG_Cfg) -> DG_RootSkinMod {
    let r = DG_RECIPES[u32(c.cam.w)];
    let z = dg_zones(p,mask,c,r);
    let deposited = dg_root_map(uv);
    let scalp = smoothstep(2.,14.+r.border.x,z.hair)*(1.-.85*dg_part(p,c,r));
    let jaw = smoothstep(-2.,11.,z.jaw)*dg_beard_tufts(dg_local(p,c),r);
    let beard = max(jaw,z.moustache)*saturate(deposited.z);
    let grain = sin(dot(p,vec3f(7.13,3.84,5.23)))*cos(dot(p,vec3f(2.54,-6.83,3.72)));
    let zones = vec2f(scalp,beard)*(1.-z.ear)*(.85+.045*grain);
    let field = mix(deposited.yz,zones,vec2f(.35,.15));
    let tau = mix(deposited.x,.72*r.mass.x*zones.x+.15*zones.y,.35);
    var roots = dg_skin_root_couple_packed(vec4f(tau,field,deposited.w),nl,1.,.24);
    roots.undercoat_mask = saturate(max(roots.scalp_desat,zones.x)+zones.y);
    return roots;
}

// Chiang/Marschner. Each column tile is one absorption sample. Integrate
// uniformly over projected cylinder height, including internal reflection
// orders p>=3 as a geometric residual. Medulla redistributes TT azimuthally.
const DG_ETA = 1.55;
const DG_ALPHA_CUTICLE = .04363323;
fn dg_sigma_a(eu: f32, pheo: f32) -> vec3f {
    return eu*vec3f(.419,.697,1.37)+max(0.,pheo)*vec3f(.187,.40,1.05)+max(0.,-pheo)*vec3f(1,1.04,1.12);
}
fn dg_azimuth(phi: vec3f, scale: f32) -> vec3f {
    let d = abs(phi-2.*DG_PI*round(phi/(2.*DG_PI)));
    let e = exp(-d/scale);
    return e/(scale*(1.+e)*(1.+e)*tanh(.5*DG_PI/scale));
}
@compute @workgroup_size(8,8)
fn dg_bake_np_lut(@builtin(global_invocation_id) gid: vec3u) {
    let phi = DG_PI*f32(gid.x%64u)/63.;
    let so = .99987*f32(gid.y%32u)/31.;
    let co = sqrt(1.-so*so);
    let eta_p = sqrt(DG_ETA*DG_ETA-so*so)/co;
    let ct = sqrt(1.-so*so/(DG_ETA*DG_ETA));
    let a = f32(gid.x/64u)/15.;
    let sigma = 8.*a*a;
    let medulla = select(0.,.42,gid.y>=32u);
    var sum = vec4f(0);
    for (var j=0u; j<64u; j++) {
        let h = (f32(j)+.5)/32.-1.;
        let go = asin(h);
        let gt = asin(h/eta_p);
        let ci = co*sqrt(1.-h*h);
        let cr = sqrt(1.-(1.-ci*ci)/(DG_ETA*DG_ETA));
        let f = vec2f(ci-DG_ETA*cr,DG_ETA*ci-cr)/vec2f(ci+DG_ETA*cr,DG_ETA*ci+cr);
        let fr = .5*dot(f,f);
        let tr = exp(-2.*sigma*cos(gt)/ct);
        let tt = (1.-fr)*(1.-fr)*tr;
        let trt = tt*fr*tr;
        let rest = trt*fr*tr/max(1.-fr*tr,1e-6);
        let n = dg_azimuth(vec3f(phi+2.*go)-vec3f(0,1,2)*(DG_PI+2.*gt),.148);
        sum+=vec4f(fr*n.x,tt*mix(n.y,.5/DG_PI,medulla),trt*n.z,rest*.5/DG_PI);
    }
    textureStore(DG_NpOut,vec2i(gid.xy),sum/64.);
}
@compute @workgroup_size(8,8)
fn dg_bake_album_lut(@builtin(global_invocation_id) gid: vec3u) {
    let tile = vec2u(64u*(gid.y%16u),32u*(gid.y/16u)+gid.x);
    var sum = vec2f(0);
    for (var j=0u; j<64u; j++) {
        let np = textureLoad(DG_HairNpLut,vec2i(tile+vec2u(j,0)),0);
        let w = select(1.,.5,j==0u || j==63u);
        sum+=w*vec2f(dot(np,vec4f(1)),np.y+.5*np.w);
    }
    textureStore(DG_AlbumOut,vec2i(gid.xy),vec4f(saturate(sum*(2.*DG_PI/63.)),0,0));
}
fn dg_bilinear(tex: texture_2d<f32>, p: vec2f, last: vec2i) -> vec4f {
    let a = vec2i(p);
    let b = min(last,a+1);
    let f = fract(p);
    return mix(mix(textureLoad(tex,a,0),textureLoad(tex,vec2i(b.x,a.y),0),f.x),
        mix(textureLoad(tex,vec2i(a.x,b.y),0),textureLoad(tex,b,0),f.x),f.y);
}
fn dg_np(phi: f32, so: f32, sigma: f32, grey: bool) -> vec4f {
    let origin = vec2i(i32(round(15.*sqrt(saturate(sigma/8.))))*64,select(0,32,grey));
    let p = vec2f(origin)+saturate(vec2f(phi/DG_PI,abs(so)))*vec2f(63,31);
    return dg_bilinear(DG_HairNpLut,p,origin+vec2i(63,31));
}
fn dg_longitudinal(theta: f32, variance: f32) -> vec4f {
    let v = variance*vec4f(1,.5,2,4);
    let d = theta+DG_ALPHA_CUTICLE*vec4f(2,-1,-4,0);
    return exp(-.5*d*d/v)*inverseSqrt(2.*DG_PI*v);
}
fn dg_key_visibility(p: vec3f, l: vec3f) -> f32 {
    let right = dg_tangent(l,cross(vec3f(0,1,0),l));
    let d = p-vec3f(0,268,66);
    let uv = .5+vec2f(dot(d,right),-dot(d,cross(l,right)))/480.;
    if any(uv<vec2f(0)) || any(uv>=vec2f(1)) { return 1.; }
    let z = textureLoad(DG_KeyZ,vec2i(uv*vec2f(textureDimensions(DG_KeyZ))),0);
    return smoothstep(-1.,.2,(z-.5)*520.+dot(l,d)+.42);
}

// Reflect the key across the portrait axis, then lower and widen the
// return angle. This follows a relit key without sampling its shadow map.
fn dg_fill_dir(key: vec3f) -> vec3f {
    return normalize(key*vec3f(-1.25,.62,1));
}

// A broad neutral card and warm light returned from below the face.
// Share the same irradiance between the strands and the unresolved volume.
fn dg_fill_bounce(n: vec3f, fill: vec3f, c: DG_Cfg) -> vec3f {
    let power = c.key_dir_i.w*dot(c.key_col_sp.rgb,DG_LUMA);
    let card = .36*saturate(.30+.70*dot(n,fill));
    let bounce = c.sky_bounce.w*saturate(.52-.48*n.y)*vec3f(.16,.095,.058);
    return power*(vec3f(card)+bounce);
}

fn dg_tinted_fiber(p: vec3f, n: vec3f, tangent: vec3f, view: vec3f, sigma: vec3f,
                   grey: bool, density: f32, beta: vec2f, variance: f32, c: DG_Cfg,
                   tint: vec3f) -> vec3f {
    let so = clamp(dot(tangent,view),-.99987,.99987);
    let v = dg_tangent(tangent,view);
    let bank = select(0,16,grey);
    // Use the integrated fiber response for broad sources. Only the key
    // and strip need directional lookups in the azimuthal scattering LUT.
    let sky = exp(-1.55*.785*density);
    let fill = dg_fill_bounce(n,dg_fill_dir(c.key_dir_i.xyz),c);
    let ambient = c.sky_bounce.rgb+fill/DG_PI;
    let indirect = mix(c.sky_bounce.w*vec3f(.15,.085,.055),ambient,sky);
    // The pigment return shares the cylinder's key shadow. Otherwise
    // silver tips glow even where a swept lock passes behind the skull.
    let key = c.key_col_sp.rgb*c.key_dir_i.w*dg_key_visibility(p,c.key_dir_i.xyz);
    let wrap = saturate(.5+.5*dot(n,c.key_dir_i.xyz));
    var light = tint*(c.sky_bounce.rgb+fill+wrap*key);
    // Directional albedo depends on the outgoing angle alone. Reuse
    // the three bilinear reads across both sources.
    var album: array<vec2f,3>;
    for (var j=0u; j<3u; j++) {
        let uv = vec2f(abs(so)*31.,f32(bank)+15.*sqrt(saturate(sigma[j]/8.)));
        album[j] = dg_bilinear(DG_HairAlbumLut,uv,vec2i(31,bank+15)).xy;
        light[j]+=album[j].x*indirect[j];
    }
    for (var k=0u; k<2u; k++) {
        let l = select(c.key_dir_i.xyz,c.rim_dir_b.xyz,k==1u);
        let e = select(key,c.rim_col_fl.rgb*c.rim_dir_b.w,k==1u);
        let si = clamp(dot(tangent,l),-.99987,.99987);
        let ci = sqrt(1.-si*si);
        let tau = density*ci/max(.15,dot(n,l));
        let tr = exp(-tau);
        let phi = acos(clamp(dot(v,dg_tangent(tangent,l)),-1.,1.));
        let theta = asin(so)+asin(si);
        let width = beta.x*beta.x+variance+c.key_col_sp.w;
        let m1 = dg_longitudinal(theta,width);
        let m2 = dg_longitudinal(theta,width+(.1+tau)*.14);
        for (var j=0u; j<3u; j++) {
            let alb = album[j];
            let np = dg_np(phi,so,sigma[j],grey);
            let broad = mix(np,vec4f(alb.x/(8.*DG_PI)),saturate(1.6*(beta.y-.26)));
            let scatter = pow(clamp(alb.y,.001,.98),tau);
            light[j]+=e[j]*ci*(tr*dot(m1,broad)+(1.-tr)*scatter*dot(m2,broad));
        }
    }
    return light;
}

fn dg_shade_fiber(p: vec3f, n: vec3f, tangent: vec3f, view: vec3f, sigma: vec3f,
                  grey: bool, density: f32, beta: vec2f, variance: f32, c: DG_Cfg) -> vec3f {
    return dg_tinted_fiber(p,n,tangent,view,sigma,grey,density,beta,variance,c,vec3f(0));
}

// Skin attachment and projection shared by both paths. Correct both the
// triangle plane and the interpolated normal at emergence (not view depth).
fn dg_pose_cp(first: u32, j: u32, root: vec3f, basis: mat3x3f, n: vec3f, lash: bool) -> vec4f {
    let cp = DG_StrandCPs[2u*(first+j)];
    var d = basis*cp.xyz;
    if j<=1u || lash {
        let lift = cp.w+select(.035,.12,lash);
        // Adding along the bisector increases both signed distances equally.
        let m = basis[2];
        let bisector = (m+n)/max(.01,1.+dot(m,n));
        d+=max(0.,lift-min(dot(d,m),dot(d,n)))*bisector;
    }
    return vec4f(root+d,cp.w);
}
fn dg_screen(cam: PLENS_Camera, p: vec4f) -> vec4f {
    let clip = plens_project_clip(cam,p.xyz);
    let inv_z = 1./max(clip.w,1e-4);
    let xy = (.5+clip.xy*inv_z*vec2f(.5,-.5))*vec2f(frame.size.xy);
    return vec4f(xy,clip.z*inv_z,p.w*inv_z/cam.pixel_scale_at_1mm);
}
fn dg_store_segment(slot: u32, a: vec4f, b: vec4f, ca: vec3f, cb: vec3f, id: u32) {
    let addr = slot*3u;
    let pad = max(a.w,b.w)+2.;
    if max(a.z,b.z)<0. || min(a.z,b.z)>1. || any(max(a.xy,b.xy)<vec2f(-pad)) ||
       any(min(a.xy,b.xy)>vec2f(frame.size.xy)+pad) {
        DG_ScreenOut[addr]=vec4f(-1);
        return;
    }
    DG_ScreenOut[addr]=a;
    DG_ScreenOut[addr+1u]=b;
    DG_ScreenOut[addr+2u]=bitcast<vec4f>(vec4u(fiber::pack_half2(ca.rg),
        fiber::pack_half2(vec2f(ca.b,cb.r)),fiber::pack_half2(cb.gb),id));
}
@compute @workgroup_size(64)
fn dg_project_strands(@builtin(global_invocation_id) gid: vec3u) {
    let id = gid.x;
    // A combined schedule resolves coils separately. Keep the tiled
    // stream for live vellus, without drawing the same ribbons twice.
    if DG_GroomCfg[15].y!=0. || id>=arrayLength(&DG_StrandMeta)/2u { return; }
    let h = DG_StrandMeta[2u*id+1u];
    let count = h.y&127u;
    if count==0u { return; }
    let cap = min(DG_VELLUS_SEG_BASE,arrayLength(&DG_ScreenOut)/3u);
    let first_seg = h.x-id;
    let disabled = (h.y&128u)!=0u;
    if count<2u || h.x<id || first_seg+count-1u>cap {
        // Disabled roots are already in the requested-minus-deposited count.
        if !disabled { atomicAdd(&DG_BinMeta[5],1u); }
        return;
    }
    // Publish every complete range, even those about to be invalidated.
    // A truncated final strand must never hide the entire earlier prefix.
    atomicMax(&DG_BinMeta[7],first_seg+count-1u);
    if disabled || count>16u || h.x+count>arrayLength(&DG_StrandCPs)/2u {
        if !disabled { atomicAdd(&DG_BinMeta[5],1u); }
        for (var j=0u; j<count-1u; j++) { DG_ScreenOut[3u*(first_seg+j)]=vec4f(-1); }
        return;
    }
    let c = dg_cfg();
    let cam = dg_camera(c);
    let kind = (h.y>>8u)&255u;
    let cranial = dg_cranial(kind);
    // A fixed survivor in each triplet prevents the entire groom from
    // changing identity on a zoom. Hand off the two other widths in
    // sequence. Their three factors always sum to three, including at
    // the 0.414 mm/px portrait. Scramble rank across plait crossings.
    let pitch = cam.pixel_scale_at_1mm*distance(cam.eye_mm,cam.target_mm);
    var bundle = 1.;
    if cranial && pitch>.24 {
        let rank = (id%3u+3u-dg_hash(id/3u)%3u)%3u;
        let a = smoothstep(.24,.34,pitch);
        let b = smoothstep(.31,.41,pitch);
        bundle = vec3f(1.+a+b,1.-a,1.-b)[rank];
    }
    if bundle<=0. {
        for (var j=0u; j<count-1u; j++) { DG_ScreenOut[3u*(first_seg+j)]=vec4f(-1); }
        return;
    }
    let r = DG_RECIPES[u32(c.cam.w)];
    let bind = DG_StrandMeta[2u*id];
    let weights = dg_bary(bind.w);
    let root = dg_interp(bind.xyz,weights,0);
    let basis = dg_attach(bind.xyz,0);
    let n = fiber::safely(dg_interp(bind.xyz,weights,1),basis[2]);
    let j_area = dg_stretch(bind.xyz);
    let lash = kind==DG_LASH;
    let detail = lash || kind==DG_BROW || kind==DG_BRAID;
    let grey_d = fiber::unpack_half2(h.w);
    let seed = dg_rand(id);
    let fuzz = kind==DG_BABY && DG_StrandCPs[h.x*2u].w<.012;
    let sid = id | select(0u,DG_DETAIL_BIT,detail) | select(0u,DG_TUY_BIT,fuzz);
    let sigma = select(dg_sigma_a(r.pigment.x,r.pigment.y)*mix(1.,.12,grey_d.x),
                       dg_sigma_a(max(.88,r.pigment.x),.08),lash);
    var cp = dg_pose_cp(h.x,0u,root,basis,n,lash);
    var last = cp;
    var prev_px = vec4f(0);
    var prev_color = vec3f(0);
    for (var j=0u; j<count; j++) {
        let next_i = min(j+1u,count-1u);
        var next: vec4f;
        if cranial {
            // The support planes enclose both expressions. Rotating a
            // long lock with a moving brow would undo that clearance.
            let row = 2u*(h.x+next_i);
            next = vec4f(DG_StrandCPs[row+1u].xyz,DG_StrandCPs[row].w);
        } else {
            next = dg_pose_cp(h.x,next_i,root,basis,n,lash);
        }
        let tangent = fiber::safely(next.xyz-last.xyz,n);
        let t = DG_StrandCPs[(h.x+j)*2u+1u].w;
        var px = dg_screen(cam,cp);
        let view = plens_view_dir(cam,cp.xyz);
        let var_angle = fiber::curvature_var(fiber::safely(cp.xyz-last.xyz,tangent),tangent,
            fiber::safely(next.xyz-cp.xyz,tangent),.05*distance(last.xyz,next.xyz),view,c.key_dir_i.xyz,
            .1*cp.w/max(px.w,1e-6),DG_SIGMA_PX);
        px.w *= bundle;
        // A lock sweeping around the crown can end on the far side.
        // Follow the ellipsoid gradient for canopy lighting, keeping the
        // fitted emergence normal on the root and all facial fibers.
        var canopy = n;
        if cranial {
            let radial = fiber::safely(dg_local(cp.xyz,c)*c.ellip_inv_by.xyz,n);
            canopy = fiber::safely(mix(n,radial,smoothstep(0.,.42,t)),radial);
        }
        let bleach = select(mix(1.35,.64,t),1.,lash);
        var tint = select(dg_tint(r,t,grey_d.x),min(r.root,vec3f(.018,.015,.013)),lash);
        var absorption = sigma*bleach;
        if r.has_tusks && kind==DG_BEARD {
            // Darken transmission as well as the surface return. Otherwise
            // low-absorption silver fibres still glow at the follicle.
            let weather = smoothstep(.10+.18*seed,.90,t);
            let tip = mix(vec3f(.11,.115,.098),vec3f(.48,.47,.45),grey_d.x);
            tint=mix(vec3f(.022,.024,.016),tip,weather);
            let tip_sigma = mix(vec3f(.36,.39,.46),vec3f(.045,.048,.056),grey_d.x);
            absorption=mix(vec3f(.98,.92,1.27),tip_sigma,weather);
        }
        let light = dg_tinted_fiber(cp.xyz,canopy,tangent,view,absorption,grey_d.x>.5,
            grey_d.y*(1.-t)/max(j_area,.25),r.beta,var_angle,c,tint*(.32+.41*t));
        var rgb = light*dg_tutam_shade(h.y>>16u,t,seed,c.tutam_a,c.tutam_b,c.tutam_warm_vy.rgb);
        if kind==DG_BRAID {
            rgb*=.84+.16*cos(2.*dg_braid_phase(cp.y,id));
        }
        if kind==DG_TAIL {
            rgb*=.775+.225*cos(4.*DG_PI*2.*t+4.18879*f32(id%3u));
        }
        if j>0u { dg_store_segment(first_seg+j-1u,prev_px,px,prev_color,rgb,sid|((j-1u)<<22u)); }
        last=cp; cp=next; prev_px=px; prev_color=rgb;
    }
}

// ayvaUret. Evenly subsample eligible triangle ranks when the selected tier
// has more than 16k. Never read coarse indices against a refined posed mesh.
@compute @workgroup_size(64)
fn dg_bake_vellus(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if i>=arrayLength(&DG_VellusOut) { return; }
    DG_VellusOut[i]=vec4u(0);
    let total = DG_Mass[9u*DG_FACE_CAP-1u];
    let limit = min(total,DG_VELLUS_MAX_TRIS);
    if i>=limit { return; }
    let c = dg_cfg();
    let r = DG_RECIPES[u32(c.cam.w)];
    let face = dg_face_at(8u,u32((f32(i)+.5)*f32(total)/f32(limit)));
    let corner = dg_patch(c,face);
    if corner==0u { return; }
    let ids = dg_indices(corner);
    let bary = vec3f(1./3.);
    let p = dg_interp(ids,bary,2);
    let z = dg_zones(p,dg_interp(ids,bary,3),c,r);
    let ear = z.ear>.5;
    let q = dg_local(p,c);
    let a = dg_vertex(ids.x,2);
    let u = dg_vertex(ids.y,2)-a;
    let v = dg_vertex(ids.z,2)-a;
    let flow = vec3f(-.32*q.x,-1.,-.08);
    let gram = vec2f(dot(v,v)*dot(u,flow)-dot(u,v)*dot(v,flow),
        dot(u,u)*dot(v,flow)-dot(u,v)*dot(u,flow));
    let h = gram/max(1e-8,max(abs(gram.x),abs(gram.y)));
    let density = select(r.mass.y*(1.-c.tutam_warm_vy.w*z.upper_lip),460.,ear);
    let len = select(mix(.7,2.65,saturate(abs(q.x)))*(1.-.48*z.upper_lip),2.3,ear);
    let packed = (pack4x8snorm(vec4f(h,0,0))&65535u) | pack4x8unorm(vec4f(0,0,density/500.,len/3.));
    DG_VellusOut[i]=vec4u(ids,packed);
}
fn dg_gecis(mm: f32, lo: f32, hi: f32) -> f32 {
    return 1.-smoothstep(log(lo),log(hi),log(max(mm,1e-5)));
}
fn dg_seyrelt(coin: f32, keep: f32) -> f32 {
    let v = saturate((1./keep-1.)/.6);
    return (1.-smoothstep(1.,1.6,coin/keep))/(keep*(1.+.6*(v-v*v*v+.5*v*v*v*v)));
}
struct DG_FuzzPatch { count: u32, pay: f32, keep: f32 }
fn dg_fuzz_patch(i: u32, tri: vec4u, cam: PLENS_Camera, gain: f32) -> DG_FuzzPatch {
    let a = dg_vertex(tri.x,0);
    let b = dg_vertex(tri.y,0);
    let d = dg_vertex(tri.z,0);
    let p = (a+b+d)/3.;
    let n = fiber::safely(dg_interp(tri.xyz,vec3f(1./3.),1),vec3f(0));
    let nv = dot(n,plens_view_dir(cam,p));
    let mm = cam.pixel_scale_at_1mm*dot(p-cam.eye_mm,cam.forward);
    let rim = (1.-smoothstep(.07,.095,nv))*dg_gecis(mm,.12,.20);
    let pay = gain*max(dg_gecis(mm,.05,.11),rim);
    let xy = dg_screen(cam,vec4f(p,0)).xy;
    if nv< -.05 || pay<=0. || any(xy<vec2f(-60)) || any(xy>vec2f(frame.size.xy)+60.) {
        return DG_FuzzPatch(0u,0.,1.);
    }
    let density = unpack4x8unorm(tri.w).z*500.;
    let expected = .005*length(cross(b-a,d-a))*density;
    let keep = max(mix(.16,1.,dg_gecis(mm,.024,.075)),.5*smoothstep(.10,.15,mm));
    return DG_FuzzPatch(min(12u,u32(expected+dg_rand(i*13u+5u))),pay,keep);
}
fn dg_fuzz_bary(seed: u32) -> vec3f {
    let uv = vec2f(dg_rand(seed),dg_rand(seed+1u));
    let b = select(uv,vec2f(1)-uv,uv.x+uv.y>1.);
    return vec3f(1.-b.x-b.y,b);
}
fn dg_fuzz_weight(seed: u32, f: DG_FuzzPatch, ids: vec3u, c: DG_Cfg) -> f32 {
    let w = dg_seyrelt(dg_rand(seed+10u),f.keep);
    if w<=0. { return 0.; }
    let bary = dg_fuzz_bary(seed);
    let z = dg_zones(dg_interp(ids,bary,2),dg_interp(ids,bary,3),c,DG_RECIPES[u32(c.cam.w)]);
    return w*f.pay*z.fuzz;
}
@compute @workgroup_size(64)
fn dg_vellus_count(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if i>=arrayLength(&DG_TileCounts) { return; }
    var alive = 0u;
    if i<arrayLength(&DG_VellusTris) && DG_VellusTris[i].w!=0u {
        let tri = DG_VellusTris[i];
        let c = dg_cfg();
        let f = dg_fuzz_patch(i,tri,dg_camera(c),c.misc.z);
        for (var j=0u; j<f.count; j++) {
            let seed = dg_hash(i*12u+j);
            if dg_fuzz_weight(seed,f,tri.xyz,c)>0. { alive++; }
        }
    }
    atomicStore(&DG_TileCounts[i],alive);
}

// Blelloch exclusive scan shared by tile and facial counts. The barriers are
// unconditional. One lane scans a contiguous chunk, even on the larger grid.
var<workgroup> dg_sums: array<u32,256>;
fn dg_prefix(lane: u32, count: u32) -> u32 {
    let width = (count+255u)/256u;
    let begin = lane*width;
    let end = min(begin+width,count);
    var subtotal = 0u;
    var peak = 0u;
    for (var i=begin; i<end; i++) {
        let v = DG_CountsIn[i];
        subtotal+=v; peak=max(peak,v);
    }
    dg_sums[lane]=subtotal;
    workgroupBarrier();
    for (var d=1u; d<256u; d*=2u) {
        let i = (lane+1u)*2u*d-1u;
        if i<256u { dg_sums[i]+=dg_sums[i-d]; }
        workgroupBarrier();
    }
    if lane==0u { DG_TileOffsets[count]=dg_sums[255]; dg_sums[255]=0u; }
    workgroupBarrier();
    for (var d=128u; d>0u; d/=2u) {
        let i = (lane+1u)*2u*d-1u;
        if i<256u {
            let left = dg_sums[i-d];
            dg_sums[i-d]=dg_sums[i];
            dg_sums[i]+=left;
        }
        workgroupBarrier();
    }
    var sum = dg_sums[lane];
    for (var index=begin; index<end; index++) {
        DG_TileOffsets[index]=sum;
        sum+=DG_CountsIn[index];
    }
    return peak;
}
@compute @workgroup_size(256)
fn dg_vellus_scan(@builtin(local_invocation_index) lane: u32) {
    let n = min(DG_VELLUS_MAX_TRIS,arrayLength(&DG_CountsIn));
    _ = dg_prefix(lane,n);
    if lane==0u {
        let cap = u32(DG_RECIPES[u32(DG_GroomCfg[0].w)].mass.z);
        let requested = DG_TileOffsets[n];
        let kept = min(requested,min(cap,DG_VELLUS_MAX_STRANDS));
        atomicStore(&DG_BinMeta[6],kept);
        atomicAdd(&DG_BinMeta[5],requested-kept);
    }
}
fn dg_vellus_strand(tri: vec4u, seed: u32, w: f32, index: u32, base: u32, cam: PLENS_Camera, c: DG_Cfg) {
    let bary = dg_fuzz_bary(seed);
    let basis = dg_attach(tri.xyz,0);
    let n = fiber::safely(dg_interp(tri.xyz,bary,1),basis[2]);
    let p0 = dg_interp(tri.xyz,bary,0);
    let a = dg_vertex(tri.x,0);
    let dir = unpack4x8snorm(tri.w).xy;
    let info = unpack4x8unorm(tri.w);
    let ear = info.z>.9;
    let h0 = dg_tangent(n,dir.x*(dg_vertex(tri.y,0)-a)+dir.y*(dg_vertex(tri.z,0)-a));
    let az = (dg_rand(seed+2u)+dg_rand(seed+3u)-1.)*select(.8,1.5,ear);
    let h = cos(az)*h0+sin(az)*cross(n,h0);
    let phase = dg_rand(seed+5u);
    let growth = select(select(1.,.35,phase<.45),1.8,phase>.94);
    let len = info.w*3.*(.55+.9*dg_rand(seed+4u))*growth*select(1.,.78,ear);
    let radius = .0005*(12.+11.*dg_rand(seed+7u))*select(1.,.66,ear);
    let te = mix(select(.35,.18,ear),select(.7,.8,ear),dg_rand(seed+6u));
    let t0 = cos(te)*h+sin(te)*n;
    let curve = -(.06+.24*dg_rand(seed+9u))*normalize(-sin(te)*h+cos(te)*n+(dg_rand(seed+8u)-.5)*cross(n,h));
    var prev = vec4f(0);
    var color = vec3f(0);
    for (var k=0u; k<3u; k++) {
        let s = len*.5*f32(k);
        let offset = s*t0+.5*s*s*curve;
        let m = basis[2];
        let p = p0+offset+m*max(0.,radius+.025-dot(m,offset));
        let px = dg_screen(cam,vec4f(p,radius*(1.-.45*f32(k))*w));
        let l = dg_shade_fiber(p,n,normalize(t0+s*curve),plens_view_dir(cam,p),vec3f(.01,.015,.025),
            false,.08,vec2f(.22,.32),.01,c);
        let rgb = l*DG_RECIPES[u32(c.cam.w)].fuzz*select(1.,.42,ear);
        if k>0u {
            let id = DG_TUY_BIT | ((k-1u)<<22u) | (0x300000u+index);
            dg_store_segment(base+2u*index+k-1u,prev,px,color,rgb,id);
        }
        prev=px; color=rgb;
    }
}
@compute @workgroup_size(64)
fn dg_vellus_emit(@builtin(global_invocation_id) gid: vec3u) {
    let i = gid.x;
    if i>=arrayLength(&DG_VellusTris) || i+1u>=arrayLength(&DG_OffsetsIn) { return; }
    var dst = DG_OffsetsIn[i];
    let end = min(DG_OffsetsIn[i+1u],DG_MetaIn[6]);
    if dst>=end { return; }
    let tri = DG_VellusTris[i];
    let c = dg_cfg();
    let cam = dg_camera(c);
    let f = dg_fuzz_patch(i,tri,cam,c.misc.z);
    let base = select(0u,DG_VELLUS_SEG_BASE,arrayLength(&DG_ScreenOut)/3u>DG_VELLUS_SEG_BASE);
    for (var j=0u; j<f.count && dst<end; j++) {
        let seed = dg_hash(i*12u+j);
        let w = dg_fuzz_weight(seed,f,tri.xyz,c);
        if w>0. {
            dg_vellus_strand(tri,seed,w,dst,base,cam,c);
            dst++;
        }
    }
}

// Tiled path. Solid slots are dense from zero, live vellus starts at 424k.
// Translate the logical stream in both binning and the overflow slow path.
const DG_TILE_SIZE = 8u;
const DG_CACHE_SIZE = 64u;
const DG_REPLAY_CACHE_SIZE = 32u;
const DG_PAD_EXTRA = 1.456;
const DG_TAU_Q_SCALE = 32768.;
const DG_RAD_Q_SCALE = 4096.;
const DG_TZ_REL_SCALE = 65536.;
const DG_TLZ_REL_SCALE = 32768.;
fn dg_grid_size() -> vec2u { return (frame.size.xy+7u)/DG_TILE_SIZE; }
fn dg_segment(i: u32, solid: u32) -> u32 {
    return select(i,DG_VELLUS_SEG_BASE+i-solid,i>=solid);
}
fn dg_bounds(a: vec4f, b: vec4f) -> vec4f {
    let pad = max(a.w,b.w)+DG_PAD_EXTRA;
    return vec4f(min(a.xy,b.xy)-pad,max(a.xy,b.xy)+pad);
}
@compute @workgroup_size(64)
fn dg_clear_bins(@builtin(local_invocation_index) lane: u32) {
    if lane>=16u { return; }
    var value = 0u;
    if DG_GroomCfg[15].y>=0. {
        if lane==5u {
            // Count all missing slots, including recipes larger than the
            // metadata dispatch, failed binds and incompatible coil ranges.
            let start = 8u*u32(DG_GroomCfg[0].w);
            var requested = 0u;
            for (var k=0u; k<8u; k++) { requested+=DG_FAMILIES[start+k].count; }
            value=requested-min(requested,DG_Density[DG_ROOT_COUNT]);
        }
        if lane==8u { value=DG_Density[DG_ROOT_COUNT]; }
        if lane==9u { value=DG_Density[DG_VOLUME_ROOT_COUNT]; }
    }
    atomicStore(&DG_BinMeta[lane],value);
}
@compute @workgroup_size(64)
fn dg_clear_tile_bins(@builtin(global_invocation_id) gid: vec3u) {
    if gid.x<arrayLength(&DG_TileCounts) {
        atomicStore(&DG_TileCounts[gid.x],0u);
        // Keep the bound independent of raster's replay flag. A flag
        // reinterpreted as depth would cull every strand in the tile.
        let grid = dg_grid_size();
        if gid.x<grid.x*grid.y {
            let origin = vec2u(gid.x%grid.x,gid.x/grid.x)*DG_TILE_SIZE;
            var far_z = 0.;
            for (var i=0u; i<64u && far_z<1.; i++) {
                let q = min(origin+vec2u(i%8u,i/8u),frame.size.xy-1u);
                far_z = max(far_z,textureLoad(DG_Z,vec2i(q),0));
            }
            atomicStore(&DG_BinMeta[16u+arrayLength(&DG_TileCounts)+gid.x],bitcast<u32>(far_z));
        }
    }
    if gid.x==0u {
        let grid = dg_grid_size();
        let tiles = grid.x*grid.y;
        atomicStore(&DG_BinMeta[10],tiles-min(tiles,arrayLength(&DG_TileCounts)));
        atomicStore(&DG_BinMeta[0],atomicLoad(&DG_BinMeta[7])+2u*atomicLoad(&DG_BinMeta[6]));
    }
}
struct DG_Box {
    tiles: vec4u, normal: vec2f, origin: vec2f, span: f32, near_z: f32,
}
fn dg_bin_box(i: u32, grid: vec2u) -> DG_Box {
    let a = DG_ScreenSegs[3u*i];
    let b = DG_ScreenSegs[3u*i+1u];
    if a.w<0. { return DG_Box(vec4u(1,1,0,0),vec2f(0),vec2f(0),0,1); }
    // Only pixel centres are sampled. The filter support is already in
    // dg_bounds, so the 8x8 tile spans +/-3.5 px on each axis.
    let extent = dg_bounds(a,b)+vec4f(.499,.499,-.499,-.499);
    let box = vec4u(clamp(floor(extent/8.),vec4f(0),vec4f(grid.xyxy-1u)));
    let d = b.xy-a.xy;
    let n = vec2f(-d.y,d.x)*inverseSqrt(max(dot(d,d),1e-8));
    return DG_Box(box,n,a.xy,3.501*(abs(n.x)+abs(n.y))+max(a.w,b.w)+DG_PAD_EXTRA,min(a.z,b.z));
}
fn dg_touches(b: DG_Box, x: u32, y: u32, tile: u32) -> bool {
    let depths = 16u+(arrayLength(&DG_MetaIn)-16u)/2u;
    let far_z = bitcast<f32>(DG_MetaIn[depths+tile]);
    // An empty bound cannot prove occlusion. Raster still tests pixel Z.
    if far_z>0. && b.near_z>=far_z+.00012 { return false; }
    return abs(dot(vec2f(f32(x),f32(y))*8.+4.-b.origin,b.normal))<=b.span;
}
@compute @workgroup_size(64)
fn dg_bin_count(@builtin(global_invocation_id) gid: vec3u) {
    if gid.x>=DG_MetaIn[0] { return; }
    let grid = dg_grid_size();
    let b = dg_bin_box(dg_segment(gid.x,DG_MetaIn[7]),grid);
    for (var y=b.tiles.y; y<=b.tiles.w; y++) {
        for (var x=b.tiles.x; x<=b.tiles.z; x++) {
            let tile = y*grid.x+x;
            if tile<arrayLength(&DG_TileCounts) && dg_touches(b,x,y,tile) { atomicAdd(&DG_TileCounts[tile],1u); }
        }
    }
}
@compute @workgroup_size(256)
fn dg_tile_scan(@builtin(local_invocation_index) lane: u32) {
    let count = arrayLength(&DG_CountsIn);
    let peak = dg_prefix(lane,count);
    atomicMax(&DG_BinMeta[2],peak);
    if lane==0u { atomicStore(&DG_BinMeta[1],DG_TileOffsets[count]); }
    let width = (count+255u)/256u;
    for (var i=lane*width; i<min((lane+1u)*width,count); i++) {
        atomicStore(&DG_TileCursors[i],DG_TileOffsets[i]);
    }
}
@compute @workgroup_size(64)
fn dg_bin_scatter(@builtin(global_invocation_id) gid: vec3u) {
    if gid.x>=DG_MetaIn[0] { return; }
    let grid = dg_grid_size();
    let s = dg_segment(gid.x,DG_MetaIn[7]);
    let b = dg_bin_box(s,grid);
    for (var y=b.tiles.y; y<=b.tiles.w; y++) {
        for (var x=b.tiles.x; x<=b.tiles.z; x++) {
            let tile = y*grid.x+x;
            // Publish only complete tiles. Overflow traverses the source.
            if tile<arrayLength(&DG_TileCursors) && DG_OffsetsIn[tile+1u]<=arrayLength(&DG_TileSegIds) &&
                dg_touches(b,x,y,tile) {
                let pos = atomicAdd(&DG_TileCursors[tile],1u);
                DG_TileSegIds[pos]=s;
            }
        }
    }
}

// CDF of a unit square projected onto the strand normal. Its density is
// trapezoidal, with the axis-aligned case given by the continuous box limit.
fn dg_kf(d: f32, c: f32, s: f32) -> f32 {
    if s<1e-5 { return saturate(.5+d/c); }
    let x = abs(d);
    let t = max(.5*(c+s)-x,0.);
    let area = select(.5-x/c,.5*t*t/(c*s),x>.5*(c-s));
    return select(area,1.-area,d>=0.);
}
fn dg_kapsama(d: f32, radius: f32, dir: vec2f) -> f32 {
    let c = max(abs(dir.x),abs(dir.y));
    let s = min(abs(dir.x),abs(dir.y));
    return saturate(dg_kf(d+radius,c,s)-dg_kf(d-radius,c,s));
}

// Front-eight insertion and linear-gradient closure adapted from tile.wgsl.
// Compact 5.0 KiB SoA workgroup cache for dg_tile_raster (no redundant w1.xy storage!).
var<workgroup> dg_seg_box: array<vec4f, 64>;   // (lo.x, lo.y, hi.x, hi.y)
var<workgroup> dg_seg_line: array<vec4f, 64>;  // (a.x, a.y, dir.x, dir.y)
var<workgroup> dg_seg_dat: array<vec4f, 64>;   // (len_px, inv_len, max_d, min_z)
var<workgroup> dg_seg_zw: array<vec4f, 64>;    // (a.z, b.z - a.z, a.w, b.w - a.w)
var<workgroup> dg_seg_col: array<vec4f, 64>;   // packed w2
var<workgroup> dg_tile_needs_replay: atomic<u32>;
var<workgroup> dg_tile_z_max_u: atomic<u32>;
var<workgroup> dg_tile_batch_n: atomic<u32>;

// Compact 2.5 KiB SoA workgroup cache for dg_tile_replay (faster empty-tile launch/retire).
var<workgroup> dg_r_box: array<vec4f, 32>;
var<workgroup> dg_r_line: array<vec4f, 32>;
var<workgroup> dg_r_dat: array<vec4f, 32>;
var<workgroup> dg_r_zw: array<vec4f, 32>;
var<workgroup> dg_r_col: array<vec4f, 32>;
var<workgroup> dg_r_z_max_u: atomic<u32>;
var<workgroup> dg_r_batch_n: atomic<u32>;

struct DG_Hit {
    z: f32,
    id: u32,
    rg: u32,
    ba: u32,
}

fn dg_closer(a: DG_Hit, b: DG_Hit) -> bool {
    return a.z < b.z || (a.z == b.z && a.id < b.id);
}

fn dg_closer_zi(za: f32, ida: u32, zb: f32, idb: u32) -> bool {
    return za < zb || (za == zb && ida < idb);
}

fn dg_fast_tau(alpha: f32) -> f32 {
    if alpha < 0.35 {
        return alpha * (1.0 + alpha * (0.5 + alpha * (0.33333334 + 0.25 * alpha)));
    }
    return min(10.0, -log(max(1.0 - alpha, 0.00004539993)));
}

// Quantizes (col, alpha) to portable f16 on entry so K=8 evictions and direct tail hits
// agree bit-for-bit regardless of bin_scatter atomic arrival order!
fn dg_sample_soa(line: vec4f, sm: vec4f, zw: vec4f, w2: vec4f, center: vec2f, face_z: f32) -> DG_Hit {
    let miss = DG_Hit(2.0, 0xffffffffu, 0u, 0u);
    if sm.x <= 1e-4 || sm.w >= face_z + 0.00012 { return miss; }
    let delta = center - line.xy;
    let d_line = abs(delta.x * line.w - delta.y * line.z);
    if d_line >= sm.z { return miss; }
    let s_px = dot(delta, line.zw);
    if s_px < -DG_PAD_EXTRA || s_px > sm.x + DG_PAD_EXTRA { return miss; }

    let t = clamp(s_px * sm.y, 0.0, 1.0);
    let z = zw.x + zw.y * t;
    if z >= face_z + 0.00012 { return miss; }

    let d_end = max(max(-s_px, s_px - sm.x), 0.0);
    let d_perp2 = d_line * d_line + d_end * d_end;
    let radius = zw.z + zw.w * t;
    let max_d = radius + DG_PAD_EXTRA;
    if d_perp2 >= max_d * max_d { return miss; }

    // Longitudinal CDF already accounts for endpoint distance. Including
    // d_end again in the transverse Gaussian would darken every joint.
    let variance = .3136 + radius * radius / 3.;
    var cov = min(1., .79788456 * radius * inverseSqrt(variance)) * exp(-.5*d_line*d_line/variance);
    if radius>.45 {
        cov=mix(cov,dg_kapsama(d_line,radius,line.zw),smoothstep(.45,.72,radius));
    }
    let alpha = cov * fiber::longitudinal_gauss(s_px,sm.x,DG_SIGMA_PX);
    if alpha < 0.002 { return miss; }

    let packed = bitcast<vec4u>(w2);
    let br = fiber::unpack_half2(packed.y);
    let c0 = vec3f(fiber::unpack_half2(packed.x), br.x);
    let c1 = vec3f(br.y, fiber::unpack_half2(packed.z));
    let col = max(mix(c0, c1, t), vec3f(0.0));
    return DG_Hit(z, packed.w, fiber::pack_half2(col.rg), fiber::pack_half2(vec2f(col.b, alpha)));
}

fn dg_rgba(hit: DG_Hit) -> vec4f {
    return vec4f(fiber::unpack_half2(hit.rg), fiber::unpack_half2(hit.ba));
}

fn dg_moments(col: vec3f, alpha: f32) -> vec4u {
    let tau = dg_fast_tau(alpha);
    return vec4u(round(vec4f(min(tau * col, vec3f(40.0)) * DG_RAD_Q_SCALE, tau * DG_TAU_Q_SCALE)));
}

fn dg_resolve_moments(q: vec4u) -> vec4f {
    let m0 = f32(q.w) / DG_TAU_Q_SCALE;
    let tr = exp(-m0);
    return vec4f((1.0 - tr) * (vec3f(q.xyz) / DG_RAD_Q_SCALE / max(m0, 1e-6)), tr);
}

fn dg_store_main_soa(pos: u32, a: vec4f, b: vec4f, w2: vec4f, box: vec4f) {
    dg_seg_box[pos] = box;
    let ab = b.xy - a.xy;
    let len2 = dot(ab, ab);
    let inv_len = inverseSqrt(max(len2, 1e-8));
    let len_px = len2 * inv_len;
    dg_seg_line[pos] = vec4f(a.xy, ab * inv_len);
    dg_seg_dat[pos] = vec4f(len_px, inv_len, max(a.w, b.w) + DG_PAD_EXTRA, min(a.z, b.z));
    dg_seg_zw[pos] = vec4f(a.z, b.z - a.z, a.w, b.w - a.w);
    dg_seg_col[pos] = w2;
}

fn dg_load_batch_main(base: u32, count: u32, start: u32, lane: u32, overflow: bool, z_limit: f32, origin: vec2f, solid: u32) -> u32 {
    let batch = min(DG_CACHE_SIZE, count - base);
    if overflow {
        if lane == 0u { atomicStore(&dg_tile_batch_n, 0u); }
        workgroupBarrier();
    }
    if lane < batch {
        var s = base + lane;
        if overflow { s = dg_segment(s,solid); } else { s = DG_IdsIn[start + s]; }
        let a = DG_ScreenSegs[3u * s];
        let b = DG_ScreenSegs[3u * s + 1u];
        if overflow {
            if a.w >= 0.0 && min(a.z, b.z) < z_limit {
                let box = dg_bounds(a, b);
                if all(box.zw >= origin) && all(box.xy <= origin + f32(DG_TILE_SIZE)) {
                    let pos = atomicAdd(&dg_tile_batch_n, 1u);
                    dg_store_main_soa(pos, a, b, DG_ScreenSegs[3u * s + 2u], box);
                }
            }
        } else if a.w < 0.0 || min(a.z, b.z) >= z_limit {
            dg_seg_box[lane] = vec4f(1e9, 1e9, -1e9, -1e9);
        } else {
            dg_store_main_soa(lane, a, b, DG_ScreenSegs[3u * s + 2u], dg_bounds(a, b));
        }
    }
    workgroupBarrier();
    if overflow { return atomicLoad(&dg_tile_batch_n); }
    return batch;
}

fn dg_store_replay_soa(pos: u32, a: vec4f, b: vec4f, w2: vec4f, box: vec4f) {
    dg_r_box[pos] = box;
    let ab = b.xy - a.xy;
    let len2 = dot(ab, ab);
    let inv_len = inverseSqrt(max(len2, 1e-8));
    let len_px = len2 * inv_len;
    dg_r_line[pos] = vec4f(a.xy, ab * inv_len);
    dg_r_dat[pos] = vec4f(len_px, inv_len, max(a.w, b.w) + DG_PAD_EXTRA, min(a.z, b.z));
    dg_r_zw[pos] = vec4f(a.z, b.z - a.z, a.w, b.w - a.w);
    dg_r_col[pos] = w2;
}

fn dg_load_batch_replay(base: u32, count: u32, start: u32, lane: u32, overflow: bool, z_limit: f32, origin: vec2f, solid: u32) -> u32 {
    let batch = min(DG_REPLAY_CACHE_SIZE, count - base);
    if overflow {
        if lane == 0u { atomicStore(&dg_r_batch_n, 0u); }
        workgroupBarrier();
    }
    if lane < batch {
        var s = base + lane;
        if overflow { s = dg_segment(s,solid); } else { s = DG_IdsIn[start + s]; }
        let a = DG_ScreenSegs[3u * s];
        let b = DG_ScreenSegs[3u * s + 1u];
        if overflow {
            if a.w >= 0.0 && min(a.z, b.z) < z_limit {
                let box = dg_bounds(a, b);
                if all(box.zw >= origin) && all(box.xy <= origin + f32(DG_TILE_SIZE)) {
                    let pos = atomicAdd(&dg_r_batch_n, 1u);
                    dg_store_replay_soa(pos, a, b, DG_ScreenSegs[3u * s + 2u], box);
                }
            }
        } else if a.w < 0.0 || min(a.z, b.z) >= z_limit {
            dg_r_box[lane] = vec4f(1e9, 1e9, -1e9, -1e9);
        } else {
            dg_store_replay_soa(lane, a, b, DG_ScreenSegs[3u * s + 2u], dg_bounds(a, b));
        }
    }
    workgroupBarrier();
    if overflow { return atomicLoad(&dg_r_batch_n); }
    return batch;
}

// Pass A: Front K=8 + associative u32 1-pass linear-gradient tail closure.
// Empty tiles exit BEFORE DG_Z texture load and BEFORE any workgroupBarrier!
@compute @workgroup_size(8, 8, 1)
fn dg_tile_raster(@builtin(workgroup_id) wg: vec3u, @builtin(local_invocation_index) lane: u32,
               @builtin(global_invocation_id) gid: vec3u) {
    let grid = dg_grid_size();
    if any(wg.xy >= grid) { return; }
    let tile = wg.y * grid.x + wg.x;
    if tile+1u>=arrayLength(&DG_OffsetsIn) {
        if all(gid.xy<frame.size.xy) { textureStore(DG_HairResolved,vec2i(gid.xy),vec4f(0)); }
        return;
    }
    let start = DG_OffsetsIn[tile];
    let end = DG_OffsetsIn[tile + 1u];
    let valid = all(gid.xy < frame.size.xy);
    if end == start {
        if lane == 0u { atomicStore(&DG_BinMeta[16u+tile], 0u); }
        if valid { textureStore(DG_HairResolved, vec2i(gid.xy), vec4f(0.0)); }
        return;
    }

    let center = vec2f(gid.xy) + 0.5;
    let origin = vec2f(wg.xy * DG_TILE_SIZE);
    var face_z = 1.0;
    if valid { face_z = textureLoad(DG_Z, vec2i(gid.xy), 0); }
    if lane == 0u {
        atomicStore(&dg_tile_z_max_u,0u);
        atomicStore(&dg_tile_needs_replay,0u);
        atomicStore(&dg_tile_batch_n,0u);
    }
    workgroupBarrier();
    atomicMax(&dg_tile_z_max_u, bitcast<u32>(face_z));
    workgroupBarrier();
    if lane == 0u {
        var n = end - start;
        let overflow = end > arrayLength(&DG_IdsIn);
        if overflow {
            atomicAdd(&DG_BinMeta[3], 1u);
            n = atomicLoad(&DG_BinMeta[0]);
        }
        let far_z = bitcast<f32>(atomicLoad(&dg_tile_z_max_u));
        dg_seg_box[0] = vec4f(f32(n), select(0.0, 1.0, overflow), far_z, f32(atomicLoad(&DG_BinMeta[7])));
    }
    let stream = workgroupUniformLoad(&dg_seg_box[0]);
    let count = u32(stream.x);
    let overflow = stream.y > 0.0;
    let z_limit = stream.z + 0.00012;

    let empty = DG_Hit(2.0, 0xffffffffu, 0u, 0u);
    var f0 = empty; var f1 = empty; var f2 = empty; var f3 = empty;
    var f4 = empty; var f5 = empty; var f6 = empty; var f7 = empty;
    var v0 = empty; var v1 = empty;
    var v_tail = vec4u(0u);
    var tail = vec4u(0u);
    var tz_q = 0u;
    var tlz_q = 0u;
    var lum_min = 65504.0;
    var lum_max = 0.0;
    var z_min = 2.0;
    var z_max = 0.0;

    for (var base = 0u; base < count; base += DG_CACHE_SIZE) {
        let cached = dg_load_batch_main(base, count, start, lane, overflow, z_limit, origin, u32(stream.w));
        if valid {
            for (var j = 0u; j < cached; j++) {
                let box = dg_seg_box[j];
                if any(center < box.xy) || any(center > box.zw) { continue; }
                var hit = dg_sample_soa(dg_seg_line[j], dg_seg_dat[j], dg_seg_zw[j], dg_seg_col[j], center, face_z);
                if hit.z >= 1.5 { continue; }
                if (hit.id & DG_TUY_BIT)!=0u {
                    if dg_closer(hit,v1) {
                        let ev = v1;
                        if dg_closer(hit,v0) { v1=v0; v0=hit; } else { v1=hit; }
                        hit=ev;
                    }
                    if hit.z<1.5 {
                        let c = dg_rgba(hit);
                        v_tail+=dg_moments(c.rgb,c.a);
                    }
                    continue;
                }
                if dg_closer(hit, f7) {
                    let ev = f7;
                    if dg_closer(hit, f3) {
                        f7 = f6; f6 = f5; f5 = f4; f4 = f3;
                        if dg_closer(hit, f1) {
                            f3 = f2; f2 = f1;
                            if dg_closer(hit, f0) { f1 = f0; f0 = hit; } else { f1 = hit; }
                        } else {
                            if dg_closer(hit, f2) { f3 = f2; f2 = hit; } else { f3 = hit; }
                        }
                    } else {
                        if dg_closer(hit, f5) {
                            f7 = f6; f6 = f5;
                            if dg_closer(hit, f4) { f5 = f4; f4 = hit; } else { f5 = hit; }
                        } else {
                            if dg_closer(hit, f6) { f7 = f6; f6 = hit; } else { f7 = hit; }
                        }
                    }
                    hit = ev;
                    if hit.z >= 1.5 { continue; }
                }
                let ce = dg_rgba(hit);
                let tau = dg_fast_tau(ce.a);
                let tc = min(tau * ce.rgb, vec3f(40.0));
                let d_rel = saturate((z_limit - hit.z) * 2.0);
                let lum = dot(ce.rgb, vec3f(0.2126, 0.7152, 0.0722));
                let tl = min(tau * lum, 40.0);
                tail += vec4u(round(vec4f(tc * DG_RAD_Q_SCALE, tau * DG_TAU_Q_SCALE)));
                tz_q += u32(round(tau * d_rel * DG_TZ_REL_SCALE));
                tlz_q += u32(round(tl * d_rel * DG_TLZ_REL_SCALE));
                lum_min = min(lum_min, lum);
                lum_max = max(lum_max, lum);
                z_min = min(z_min, hit.z);
                z_max = max(z_max, hit.z);
            }
        }
        workgroupBarrier();
    }

    var c_front = vec3f(0.0);
    var t_k = 1.0;
    if valid {
        var skin = vec3f(0);
        if v0.z<1.5 {
            skin=.85*textureLoad(DG_Plate,vec2i(gid.xy),0).rgb*textureLoad(DG_AlbedoPlate,vec2i(gid.xy),0).rgb;
        }
        var fi=0u; var vi=0u;
        var prev_strand=0xffffffffu;
        var prev_seg=0u;
        var prev_alpha=0.;
        var before_joint=1.;
        for (var step_i=0u; step_i<10u; step_i++) {
            var fh=empty; var vh=empty;
            switch fi {
                case 0u: { fh=f0; }
                case 1u: { fh=f1; }
                case 2u: { fh=f2; }
                case 3u: { fh=f3; }
                case 4u: { fh=f4; }
                case 5u: { fh=f5; }
                case 6u: { fh=f6; }
                case 7u: { fh=f7; }
                default: {}
            }
            if vi==0u { vh=v0; } else if vi==1u { vh=v1; }
            if min(fh.z,vh.z)>=1.5 { break; }
            let tuy=dg_closer(vh,fh);
            var h=fh;
            if tuy { h=vh; vi++; } else { fi++; }
            let c=dg_rgba(h);
            let col=select(c.rgb,max(c.rgb,skin),tuy);
            let sid=h.id & DG_STRAND_MASK;
            let seg=(h.id>>22u)&255u;
            // Only neighbouring windows partition the same cross-section.
            // Separate turns of a plait can genuinely occlude one another.
            if sid!=prev_strand || max(seg,prev_seg)-min(seg,prev_seg)!=1u {
                before_joint=t_k;
                prev_alpha=0.;
            }
            let alpha=min(1.,prev_alpha+c.a);
            c_front+=before_joint*(alpha-prev_alpha)*col;
            t_k=before_joint*(1.-alpha);
            prev_alpha=alpha; prev_strand=sid; prev_seg=seg;
        }
        if v_tail.w>0u {
            let vr=dg_resolve_moments(v_tail);
            c_front+=t_k*max(vr.rgb,(1.-vr.w)*skin);
            t_k*=vr.w;
        }
    }

    // Associative u32 relative-depth 1-pass linear-gradient tail closure + perceptual HDR Pass-B trigger.
    let m0 = f32(tail.w) / DG_TAU_Q_SCALE;
    let tr = exp(-m0);
    let inv_m0 = 1.0 / max(m0, 1e-6);
    let c_bar = (vec3f(tail.xyz) / DG_RAD_Q_SCALE) * inv_m0;
    let luma_w = vec3f(0.2126, 0.7152, 0.0722);
    let lum_bar = dot(c_bar, luma_w);
    let dz = z_max - z_min;
    let d_hi = saturate((z_limit - z_min) * 2.0);
    let d_lo = saturate((z_limit - z_max) * 2.0);
    let dd = d_hi - d_lo;
    var delta_l = 0.0;
    var c_eff = c_bar;
    if m0 > 1e-4 && dd > 1e-5 && (lum_max - lum_min) > 1e-4 {
        let d_bar = (f32(tz_q) / DG_TZ_REL_SCALE) * inv_m0;
        let raw_cov = (f32(tlz_q) / DG_TLZ_REL_SCALE) * inv_m0 - lum_bar * d_bar;
        let cov_lim = 0.5 * dd * (lum_max - lum_min);
        let cov_ld = clamp(raw_cov, -cov_lim, cov_lim);
        let slope_d = cov_ld / max(dd * dd * (1.0 / 12.0), 1e-10);
        let mean_u_bl = (1.0 - (1.0 + m0) * tr) / max(m0 * (1.0 - tr), 1e-6);
        let d_eff = d_hi - dd * mean_u_bl;
        delta_l = slope_d * (d_eff - d_bar);
        let lb = max(lum_bar, 1e-5);
        let scale = clamp(1.0 + delta_l / lb, lum_min / lb, lum_max / lb);
        c_eff = c_bar * scale;
    }
    let lum_eff = dot(c_eff, luma_w);
    let lum_front = dot(c_front, luma_w);
    let w_tail = t_k * (1.0 - tr);
    let denom = max(lum_front + w_tail * lum_eff, 0.22);
    // Smooth both thresholds and optical-depth onset. The replay decision
    // is per pixel, even when a neighbouring pixel wakes the entire tile.
    let backlit = smoothstep(.12,.18,-delta_l*w_tail/denom);
    let spike = smoothstep(.18,.26,(min(lum_max,1.4)-max(lum_eff,lum_bar))*w_tail/denom);
    let blend = max(backlit,spike)*smoothstep(.06,.10,m0)*smoothstep(1e-7,1e-6,dz);
    let replay = valid && blend>0.;
    if replay { atomicStore(&dg_tile_needs_replay, 1u); }
    workgroupBarrier();
    if lane == 0u {
        let flag = atomicLoad(&dg_tile_needs_replay);
        atomicStore(&DG_BinMeta[16u+tile], flag);
        if flag != 0u { atomicAdd(&DG_BinMeta[4], 1u); }
        dg_seg_box[0] = vec4f(f32(flag));
    }
    let any_replay = workgroupUniformLoad(&dg_seg_box[0]).x > 0.0;

    if valid {
        let back_rgb = (1.0 - tr) * c_eff;
        let result = vec4f(c_front + t_k * back_rgb, clamp(1.0 - t_k * tr, 0.0, 1.0));
        textureStore(DG_HairResolved, vec2i(gid.xy), select(vec4f(0.0), result, abs(result) <= vec4f(65504.0)));
        if any_replay {
            let px_idx = gid.y * frame.size.x + gid.x;
            if px_idx < arrayLength(&DG_ReplayStateOut)/2u {
                if replay {
                    DG_ReplayStateOut[2u * px_idx] = vec4f(f7.z, bitcast<f32>(f7.id), z_min, z_max);
                    DG_ReplayStateOut[2u * px_idx + 1u] = vec4f(
                        c_front+t_k*(1.-blend)*back_rgb,bitcast<f32>(fiber::pack_half2(vec2f(t_k,blend))));
                } else {
                    DG_ReplayStateOut[2u * px_idx] = vec4f(2.0, 0.0, 2.0, 0.0);
                }
            }
        }
    }
}

// Pass B: Selective local-metric-depth 8-bin ordered tail histogram ONLY (2.5 KiB shmem, zero f0..f7).
@compute @workgroup_size(8, 8, 1)
fn dg_tile_replay(@builtin(workgroup_id) wg: vec3u, @builtin(local_invocation_index) lane: u32,
               @builtin(global_invocation_id) gid: vec3u) {
    let grid = dg_grid_size();
    if any(wg.xy >= grid) { return; }
    let tile = wg.y * grid.x + wg.x;
    if tile+1u>=arrayLength(&DG_OffsetsIn) { return; }
    if DG_MetaIn[16u+tile] == 0u { return; }

    let start = DG_OffsetsIn[tile];
    let end = DG_OffsetsIn[tile + 1u];
    let valid = all(gid.xy < frame.size.xy);
    let center = vec2f(gid.xy) + 0.5;
    let origin = vec2f(wg.xy * DG_TILE_SIZE);
    var face_z = 1.0;
    if valid { face_z = textureLoad(DG_Z, vec2i(gid.xy), 0); }
    if lane==0u { atomicStore(&dg_r_z_max_u,0u); atomicStore(&dg_r_batch_n,0u); }
    workgroupBarrier();
    atomicMax(&dg_r_z_max_u, bitcast<u32>(face_z));
    workgroupBarrier();
    if lane == 0u {
        var n = end - start;
        let overflow = end > arrayLength(&DG_IdsIn);
        if overflow && n != 0u { n = DG_MetaIn[0]; }
        let far_z = bitcast<f32>(atomicLoad(&dg_r_z_max_u));
        dg_r_box[0] = vec4f(f32(n), select(0.0, 1.0, overflow), far_z, f32(DG_MetaIn[7]));
    }
    let stream = workgroupUniformLoad(&dg_r_box[0]);
    let count = u32(stream.x);
    let overflow = stream.y > 0.0;
    let z_limit = stream.z + 0.00012;
    if count == 0u { return; }

    let px_idx = gid.y * frame.size.x + gid.x;
    var st0 = vec4f(2.0, 0.0, 2.0, 0.0);
    var st1 = vec4f(0.0);
    if valid && px_idx < arrayLength(&DG_ReplayStateIn)/2u {
        st0 = DG_ReplayStateIn[2u * px_idx];
        st1 = DG_ReplayStateIn[2u * px_idx + 1u];
    }
    let replay = valid && st0.x < 1.5 && (st0.w - st0.z) > 1e-7;
    let cut_z = st0.x;
    let cut_id = bitcast<u32>(st0.y);
    let z_min = st0.z;
    let inv_span = 8.0 / max(st0.w - st0.z, 1e-7);

    var b0 = vec4u(0u); var b1 = vec4u(0u); var b2 = vec4u(0u); var b3 = vec4u(0u);
    var b4 = vec4u(0u); var b5 = vec4u(0u); var b6 = vec4u(0u); var b7 = vec4u(0u);
    for (var base = 0u; base < count; base += DG_REPLAY_CACHE_SIZE) {
        let cached = dg_load_batch_replay(base, count, start, lane, overflow, z_limit, origin, u32(stream.w));
        if replay {
            for (var j = 0u; j < cached; j++) {
                let box = dg_r_box[j];
                if any(center < box.xy) || any(center > box.zw) { continue; }
                let hit = dg_sample_soa(dg_r_line[j], dg_r_dat[j], dg_r_zw[j], dg_r_col[j], center, face_z);
                if (hit.id&DG_TUY_BIT)!=0u || hit.z >= 1.5 || !dg_closer_zi(cut_z, cut_id, hit.z, hit.id) { continue; }
                let bi = min(7u, u32(clamp((hit.z - z_min) * inv_span, 0.0, 7.9999)));
                let ce = dg_rgba(hit);
                let m = dg_moments(ce.rgb, ce.a);
                switch bi {
                    case 0u: { b0 += m; }
                    case 1u: { b1 += m; }
                    case 2u: { b2 += m; }
                    case 3u: { b3 += m; }
                    case 4u: { b4 += m; }
                    case 5u: { b5 += m; }
                    case 6u: { b6 += m; }
                    default: { b7 += m; }
                }
            }
        }
        workgroupBarrier();
    }

    if replay {
        var back = vec4f(0.0, 0.0, 0.0, 1.0);
        var lr = dg_resolve_moments(b0); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        lr = dg_resolve_moments(b1); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        lr = dg_resolve_moments(b2); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        lr = dg_resolve_moments(b3); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        lr = dg_resolve_moments(b4); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        lr = dg_resolve_moments(b5); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        lr = dg_resolve_moments(b6); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        lr = dg_resolve_moments(b7); back = vec4f(back.rgb + back.w * lr.rgb, back.w * lr.w);
        let tw=fiber::unpack_half2(bitcast<u32>(st1.w));
        let result = vec4f(st1.rgb + (tw.x*tw.y)*back.rgb, saturate(1.0 - tw.x*back.w));
        textureStore(DG_HairResolved, vec2i(gid.xy), select(vec4f(0.0), result, abs(result) <= vec4f(65504.0)));
    }
}


// Path B. Decode before filtering. Weight tint by density so a half-empty
// voxel attenuates a curl once, without also turning its pigment black.
fn dg_vol_vox_rgba(q: vec3i) -> vec4f {
    if !dg_inside(q) { return vec4f(0); }
    let i = dg_voxel(vec3u(q));
    if i>=arrayLength(&DG_HairVol) { return vec4f(0); }
    let encoded = unpack4x8unorm(DG_HairVol[i]);
    let cell = encoded*encoded;
    return vec4f(cell.rgb*cell.w,cell.w);
}
fn dg_vol_slice(q: vec3i, f: vec2f) -> vec4f {
    let a = mix(dg_vol_vox_rgba(q),dg_vol_vox_rgba(q+vec3i(1,0,0)),f.x);
    let b = mix(dg_vol_vox_rgba(q+vec3i(0,1,0)),dg_vol_vox_rgba(q+vec3i(1,1,0)),f.x);
    return mix(a,b,f.y);
}
fn dg_sample_vol_rgba(p: vec3f, c: DG_Cfg) -> vec4f {
    let voxel = (p-c.vol_min_sig.xyz)*c.vol_scale_ao.xyz-.5;
    let q = vec3i(floor(voxel));
    let f = fract(voxel);
    let cell = mix(dg_vol_slice(q,f.xy),dg_vol_slice(q+vec3i(0,0,1),f.xy),f.z);
    return vec4f(cell.rgb/max(cell.w,1e-8),cell.w);
}
fn dg_hair_vol_visibility(p: vec3f, l: vec3f, c: DG_Cfg) -> f32 {
    let d0 = dg_sample_vol_rgba(p+l*1.5,c).w;
    let d1 = dg_sample_vol_rgba(p+l*4.5,c).w;
    let d2 = dg_sample_vol_rgba(p+l*8.,c).w;
    let d3 = dg_sample_vol_rgba(p+l*12.,c).w;
    return exp(-(3.*(d0+d1)+4.*(d2+d3))*c.vol_min_sig.w);
}
struct DG_ScatterCurlOut {
    skin_shadow: f32, skin_bounce: vec3f, vol_rgb: vec3f, vol_trans: f32,
}
const DG_SCATTER_STEPS = 10u;
const DG_SCATTER_DS_MM = 1.65;
fn dg_scatter_curl_skin(p_rest_mm: vec3f, n_geo: vec3f, v_dir: vec3f, undercoat_mask: f32,
                        c: DG_Cfg) -> DG_ScatterCurlOut {
    let clear = DG_ScatterCurlOut(1.,vec3f(0),vec3f(0),1.);
    if undercoat_mask<=.01 || c.misc.y!=1. { return clear; }
    let q = (p_rest_mm-c.vol_min_sig.xyz)*c.vol_scale_ao.xyz;
    if any(q<vec3f(0)) || any(q>=vec3f(DG_VOL_SIZE)) { return clear; }
    let key = c.key_dir_i.xyz;
    let near_vis = dg_hair_vol_visibility(p_rest_mm+4.125*v_dir,key,c);
    let far_vis = dg_hair_vol_visibility(p_rest_mm+12.375*v_dir,key,c);
    let ambient = c.sky_bounce.rgb+dg_fill_bounce(n_geo,dg_fill_dir(key),c);
    let fwd = pow(saturate(.5-.5*dot(v_dir,key)),3.);
    let rim = pow(saturate(.5-.5*dot(v_dir,c.rim_dir_b.xyz)),3.);
    var scatter = vec3f(0);
    var tr = 1.;
    for (var k=0u; k<DG_SCATTER_STEPS; k++) {
        let path = (f32(k)+.5)*DG_SCATTER_DS_MM;
        let cell = dg_sample_vol_rgba(p_rest_mm+path*v_dir,c);
        if cell.w<.0015 { continue; }
        let vis = mix(near_vis,far_vis,saturate((f32(k)-2.)*.2));
        let radiance = (cell.rgb*(.56+.54*vis)+vec3f(.032,.024,.018)*fwd*vis)*c.key_col_sp.rgb
            +c.rim_glow_tier.rgb*(.14*rim*vis)+cell.rgb*ambient*(.35+.65*vis);
        let transmit = exp(-DG_SCATTER_DS_MM*c.vol_min_sig.w*cell.w);
        scatter=mix(radiance,scatter,transmit);
        tr*=transmit;
    }
    // Share the near visibility anchor with the receptor under the canopy.
    let shadow = mix(1.,near_vis,undercoat_mask*(.65+.21*saturate(dot(n_geo,key))));
    let bounce = (1.-shadow)*c.sky_bounce.w*vec3f(.075,.048,.032)*c.key_col_sp.rgb;
    return DG_ScatterCurlOut(shadow,bounce,scatter*undercoat_mask,mix(1.,tr,undercoat_mask));
}
fn dg_coils_skin_undercoat(skin: vec3f, p: vec3f, n: vec3f, v: vec3f, mask: f32, c: DG_Cfg) -> vec3f {
    if c.misc.y!=1. { return skin; }
    let r = DG_RECIPES[u32(c.cam.w)];
    let feather = smoothstep(.05,.95,mask);
    if feather<=.01 { return skin; }
    let sc = dg_scatter_curl_skin(p,n,v,feather,c);
    // The filtered chart can cover an empty gap between tufts. Tint only
    // where the ray also found fibers. vol_trans already carries feather.
    let subdued = mix(skin,r.coat+skin*c.vol_scale_ao.w,1.-sc.vol_trans);
    return (subdued*sc.skin_shadow+sc.skin_bounce)*sc.vol_trans+sc.vol_rgb;
}

// Thirteen posed CPs with half2(radius, key visibility), then the root
// normal and (kind, tutamKod), then root translation and silver fraction.
// Sample the rest volume at the original controls, even on a moving jaw.
@compute @workgroup_size(64)
fn dg_pose_coils(@builtin(global_invocation_id) gid: vec3u) {
    let id = gid.x;
    let base = DG_COIL_STRIDE*id;
    if base+DG_COIL_SEGS+2u>=arrayLength(&DG_CoilsOut) { return; }
    DG_CoilsOut[base]=vec4f(-1);
    if DG_GroomCfg[15].y != 1.0 { return; }
    if id>=arrayLength(&DG_StrandMeta)/2u { return; }
    let info = DG_StrandMeta[2u*id+1u];
    if (info.y&255u)!=DG_COIL_SEGS+1u { return; }
    let c = dg_cfg();
    let binding = DG_StrandMeta[2u*id];
    let b = dg_bary(binding.w);
    let root = dg_interp(binding.xyz,b,0);
    let displacement = root-dg_interp(binding.xyz,b,2);
    let basis = dg_attach(binding.xyz,0);
    let n = fiber::safely(dg_interp(binding.xyz,b,1),basis[2]);
    let k = (info.y>>8u)&255u;
    let detail = k==DG_BROW || k==DG_LASH;
    let spring = vec3f(c.ellip_ctr_bx.w,c.ellip_inv_by.w,c.misc.x);
    let bend = (spring-n*min(0.,dot(n,spring)))*select(.64+.55*dg_rand(id),0.,detail);
    for (var j=0u; j<=DG_COIL_SEGS; j++) {
        let cp = dg_pose_cp(info.x,j,root,basis,n,k==DG_LASH);
        let rest = DG_StrandCPs[2u*(info.x+j)+1u];
        let offset = rest.w*rest.w*bend;
        var vis = 1.;
        if !detail { vis=dg_hair_vol_visibility(rest.xyz+offset,c.key_dir_i.xyz,c); }
        // Positive halves keep the sign bit clear for the inactive sentinel.
        let packed = fiber::pack_half2(vec2f(cp.w,vis));
        DG_CoilsOut[base+j]=vec4f(cp.xyz+offset,bitcast<f32>(packed));
    }
    let grey = fiber::unpack_half2(info.w).x;
    let tag = (info.y & 0xffff0000u) | (k<<8u);
    DG_CoilsOut[base+DG_COIL_SEGS+1u]=vec4f(n,bitcast<f32>(tag));
    DG_CoilsOut[base+DG_COIL_SEGS+2u]=vec4f(displacement,grey);
}
struct DG_Ribbon {
    @builtin(position) clip: vec4f,
    @location(0) light: vec4f,     // rgb, conserved coverage
    @location(1) @interpolate(linear) edge_dz: vec3f, // signed edge, depth in mm, flat core
}
struct DG_Layers {
    @location(0) accum: vec4f,
    @location(1) tau: vec4f,
}
fn dg_hidden() -> DG_Ribbon { return DG_Ribbon(vec4f(2,2,1,1),vec4f(0),vec3f(0)); }
fn dg_corner(corner: u32) -> u32 { return select(0u,1u,corner==2u || corner>=4u); }
fn dg_axis(dir: vec2f) -> vec2f {
    return vec2f(-dir.y,dir.x)*inverseSqrt(max(1e-10,dot(dir,dir)));
}
fn dg_ribbon(px: vec4f, axis: vec2f, corner: u32, light: vec3f, gain: f32, dz_mm: f32) -> DG_Ribbon {
    let w = max(0.,2.*px.w);
    // Each smooth edge integrates to half its support. At unit gain
    // cov * (span - feather) = w for both thin tips and resolved cores.
    let feather = .5*DG_MIN_SPAN_PX;
    let span = max(DG_MIN_SPAN_PX,w+feather);
    let core = 1.-DG_MIN_SPAN_PX/span;
    let cov = min(1.,w/feather);
    // Two triangles: a-, a+, b-, a+, b+, b-. Shared endpoints use the
    // same normal and span on both segments, including tight coil bends.
    let sign_edge = select(-1.,1.,corner==1u || corner==3u || corner==4u);
    let q = px.xy+axis*(.5*span*sign_edge);
    let clip = vec4f((q/vec2f(frame.size.xy)-.5)*vec2f(2,-2),px.z,1);
    return DG_Ribbon(clip,vec4f(min(light,vec3f(8)),min(1.,gain*cov)),vec3f(sign_edge,dz_mm,core));
}
fn dg_lobe(t: vec3f, half_dir: vec3f, exponent: f32, variance: f32) -> f32 {
    let d = dot(t,half_dir);
    let eff = exponent/(1.+.5*exponent*variance);
    return pow(saturate(1.-d*d),eff)*(eff+2.)/(exponent+2.);
}
@vertex
fn dg_coil_vs(@builtin(vertex_index) index: u32) -> DG_Ribbon {
    // Reject an inactive layer uniformly before fetching any per-coil data.
    if DG_GroomCfg[15].y!=1. { return dg_hidden(); }
    let id = index/(6u*DG_COIL_SEGS);
    let base = id*DG_COIL_STRIDE;
    if base+DG_COIL_SEGS+2u>=arrayLength(&DG_CoilsBuf) || DG_CoilsBuf[base].w<0. { return dg_hidden(); }
    let c = dg_cfg();
    let cam = dg_camera(c);
    let m = DG_CoilsBuf[base+DG_COIL_SEGS+1u];
    let motion = DG_CoilsBuf[base+DG_COIL_SEGS+2u];
    let tag = bitcast<u32>(m.w);
    let kind = (tag>>8u)&255u;
    let baby = kind==DG_BABY;
    let detail = kind==DG_BROW || kind==DG_LASH;
    let grey = motion.w;
    let corner = index%6u;
    let j = (index/6u)%DG_COIL_SEGS+dg_corner(corner);
    let t = f32(j)/f32(DG_COIL_SEGS);
    let a = DG_CoilsBuf[base+max(1u,j)-1u];
    let cp = DG_CoilsBuf[base+j];
    let d = DG_CoilsBuf[base+min(j+1u,DG_COIL_SEGS)];
    let radius_vis = fiber::unpack_half2(bitcast<u32>(cp.w));
    let b = vec4f(cp.xyz,radius_vis.x);
    let vis = radius_vis.y;
    let px = dg_screen(cam,b);
    let axis = dg_axis(dg_screen(cam,d).xy-dg_screen(cam,a).xy);
    let tangent = fiber::safely(d.xyz-a.xyz,m.xyz);
    let prev = fiber::safely(b.xyz-a.xyz,tangent);
    let next = fiber::safely(d.xyz-b.xyz,tangent);
    let v = plens_view_dir(cam,b.xyz);
    let l = c.key_dir_i.xyz;
    let rim = c.rim_dir_b.xyz;
    let mm = b.w/max(px.w,1e-6);
    let seg_cm = .05*(distance(b.xyz,a.xyz)+distance(b.xyz,d.xyz));
    let variance = fiber::curvature_var(prev,tangent,next,seg_cm,v,l,.1*mm,DG_SIGMA_PX);
    let rest = b.xyz-motion.xyz;
    let radial = fiber::safely(dg_local(rest,c),m.xyz);
    let facing = abs(dot(radial,v));
    let rim_lit = smoothstep(.05,.72,dot(m.xyz,rim));
    let silhouette = mix(.72,1.,smoothstep(.08,.45,facing));
    // Preserve the previous integrated orbital coverage (1.11 * .565).
    // Only the canopy and jaw should gain the missing ribbon opacity.
    var gain = select(max(silhouette,c.rim_col_fl.w*rim_lit),.62715,detail);
    let key_h = fiber::safely(l+v,l);
    let rim_h = fiber::safely(rim+v,rim);
    let fill = dg_fill_dir(l);
    let fill_h = fiber::safely(fill+v,fill);
    let key_spec = dg_lobe(tangent,key_h,68.,variance);
    let rim_spec = dg_lobe(tangent,rim_h,34.,variance);
    let sheen = dg_lobe(tangent,fill_h,18.,variance);
    let sparkle = grey*dg_lobe(tangent,key_h,143.,variance);
    let grazing = 1.-smoothstep(.10,.56,facing);
    let tuft = dg_tutam_shade(tag>>16u,t,dg_rand(id),c.tutam_a,c.tutam_b,c.tutam_warm_vy.rgb);
    // Keep some return in the key shadow. The broader card lobe shares
    // the curvature filter with both direct highlights, even on fine tips.
    let reflected = dg_fill_bounce(m.xyz,fill,c)*(.35+.65*sqrt(vis));
    let r = DG_RECIPES[u32(c.cam.w)];
    let tint = select(dg_tint(r,t,grey),min(r.root,vec3f(.018,.015,.013)),kind==DG_LASH);
    let diffuse = tint*(c.sky_bounce.rgb+reflected+(.28+.72*vis)*c.key_col_sp.rgb*c.key_dir_i.w);
    let spec = c.key_col_sp.rgb*vec3f(1,.93,.85)*vis*(.078*key_spec+.08*sparkle)+
        c.rim_col_fl.rgb*c.rim_dir_b.w*(.18*rim_spec+.10*grazing*rim_lit)+.065*reflected*sheen;
    var rgb = diffuse*mix(vec3f(1),tuft,.48)+spec*select(1.,.38,baby || detail);
    if baby {
        gain*=smoothstep(0.,.14,t)*(1.-smoothstep(.55,1.,t));
        rgb+=.12*c.sky_bounce.w*vec3f(.065,.042,.028);
    }
    let dz_mm = dot(b.xyz-cam.target_mm,cam.forward);
    return dg_ribbon(px,axis,corner,rgb,gain*(1.+.06*grey),dz_mm);
}
fn dg_layers(v: DG_Ribbon, rgb: vec3f) -> DG_Layers {
    let z_skin = textureLoad(DG_Z,vec2i(v.clip.xy),0);
    let edge = 1.-smoothstep(v.edge_dz.z,1.,abs(v.edge_dz.x));
    let coverage = v.light.w*edge*smoothstep(-.00012,.00004,z_skin-v.clip.z);
    let tau = -log(max(.02,1.-coverage));
    // Target-relative mm preserve depth separation at portrait distance.
    // Bound the FP16 colour weight while leaving optical depth additive.
    let weight = tau*exp(-clamp(v.edge_dz.y*.032,-4.,4.));
    return DG_Layers(vec4f(rgb,1)*weight,vec4f(tau,0,0,0));
}
@fragment
fn dg_coil_fs(v: DG_Ribbon) -> DG_Layers { return dg_layers(v,v.light.rgb); }

@vertex
fn dg_vellus_quad_vs(@builtin(vertex_index) index: u32) -> DG_Ribbon {
    let seg = index/6u;
    if seg>=2u*DG_MetaIn[6] { return dg_hidden(); }
    let a = DG_ScreenSegs[3u*seg];
    if a.w<0. { return dg_hidden(); }
    let b = DG_ScreenSegs[3u*seg+1u];
    let w = bitcast<vec4u>(DG_ScreenSegs[3u*seg+2u]);
    let br = fiber::unpack_half2(w.y);
    let c0 = vec3f(fiber::unpack_half2(w.x),br.x);
    let c1 = vec3f(br.y,fiber::unpack_half2(w.z));
    let corner = index%6u;
    let end = dg_corner(corner)!=0u;
    let cam = dg_camera(dg_cfg());
    let px = select(a,b,end);
    let dz_mm = plens_linear_depth_mm(cam,px.z)-distance(cam.eye_mm,cam.target_mm);
    return dg_ribbon(px,dg_axis(b.xy-a.xy),corner,select(c0,c1,end),1.,dz_mm);
}
@fragment
fn dg_vellus_quad_fs(v: DG_Ribbon) -> DG_Layers {
    let q = vec2i(v.clip.xy);
    let skin = textureLoad(DG_Plate,q,0).rgb*textureLoad(DG_AlbedoPlate,q,0).rgb;
    return dg_layers(v,max(.85*skin,v.light.rgb));
}
@vertex
fn dg_screen_vs(@builtin(vertex_index) index: u32) -> @builtin(position) vec4f {
    let xy = vec2u((index<<1u)&2u,index&2u);
    return vec4f(vec2f(xy)*2.-1.,0,1);
}
@fragment
fn dg_clear_layers() -> DG_Layers { return DG_Layers(); }

@compute @workgroup_size(8,8)
fn dg_resolve_layers(@builtin(global_invocation_id) gid: vec3u) {
    if any(gid.xy>=frame.size.xy) { return; }
    let q = vec2i(gid.xy);
    let sum = textureLoad(DG_HairAccum,q,0);
    let alpha = 1.-exp(-textureLoad(DG_HairTau,q,0).x);
    textureStore(DG_HairResolved,q,vec4f(sum.rgb*(alpha/max(1e-6,sum.w)),alpha));
}
