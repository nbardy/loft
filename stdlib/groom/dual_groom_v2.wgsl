// SPDX-License-Identifier: Apache-2.0
//@import "../core/frame_uniform.wgsl"
//@import "curve.wgsl" as fiber
//@import "hair_mass_cheat.wgsl"
//@import "../character/portrait_lens.wgsl"

// Millimetres in the portrait frame (+Y up, +Z anterior). Recipe order is
// subject ABI v2. No groom data needs to be shipped per mesh. The scene writes
// the 16 config rows followed by seven live controls per fitted lash.
const DG_PI = 3.14159265359;
const DG_POSED_STRIDE = 4u;
const DG_TUY_BIT = 0x80000000u;
const DG_DETAIL_BIT = 0x40000000u;
const DG_STRAND_MASK = 0x003fffffu;
const DG_VELLUS_MAX_TRIS = 16384u;
const DG_VELLUS_MAX_STRANDS = 24000u;
const DG_VELLUS_SEG_BASE = 65536u;
const DG_COIL_SEGS = 12u;
const DG_COIL_STRIDE = DG_COIL_SEGS+3u;
const DG_COIL_CAP = 9000u;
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

@group(1) @binding(20) var<storage,read> DG_Locks: array<vec4f>;
@group(1) @binding(21) var<storage,read> DG_LockBinds: array<vec4u>;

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
// vellus count, solid segment extent. [8..10] deposited roots, swept
// deposition lanes, uncovered tiles. [11..14] jaw binds, failed binds,
// failed family mask, max jaw error in microns. [16..47] four words per
// kind (CDF mass, requested, rejected, deposited). Then flags and depths.
@group(2) @binding(15) var<storage,read_write> DG_BinMeta: array<atomic<u32>>;
@group(2) @binding(16) var<storage,read_write> DG_ReplayStateOut: array<vec4f>;
@group(2) @binding(17) var<storage,read_write> DG_BakeJobs: array<vec4u>;

@group(2) @binding(18) var<storage,read_write> DG_LocksOut: array<vec4f>;
@group(2) @binding(19) var<storage,read_write> DG_BindsOut: array<vec4u>;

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

// Slot 21 belongs to the portrait's wet mesh.
@group(3) @binding(22) var DG_MediumOut: texture_storage_2d<rgba16float,write>;
@group(3) @binding(23) var DG_Medium: texture_2d<f32>;
@group(3) @binding(24) var DG_ShadowOut: texture_storage_2d<rgba16float,write>;
@group(3) @binding(25) var DG_HairShadow: texture_2d<f32>;
@group(3) @binding(26) var DG_RimZ: texture_depth_2d;
@group(3) @binding(27) var DG_Filter: sampler;
@group(3) @binding(28) var DG_LockZ: texture_depth_2d;
@group(3) @binding(29) var DG_LockColor: texture_2d<f32>;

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
    // Dark Male, plush matte-satin 4C Afro crown, tapered fade and tight coils
    DG_Recipe(vec3f(.017,.014,.012),vec3f(.034,.028,.023),vec3f(.015,.012,.010),vec3f(.72,.64,.58),
        vec3f(.94,.08,.06),vec2f(.50,.58),vec3f(1.75,.38,.32),vec4f(7.5,2.1,1,.5),vec4f(1.25,280,24000,.25),0,false,true),
    // Silvan Elf, chestnut drape with warm auburn glint and fuller brows
    DG_Recipe(vec3f(.074,.024,.012),vec3f(.124,.042,.019),vec3f(.044,.017,.010),vec3f(1.38,1.20,.93),
        vec3f(.18,.82,0),vec2f(.24,.28),vec3f(2.35,.68,.78),vec4f(11.5,3.6,1.9,.85),vec4f(1.05,380,24000,.85),-6,false,false),
    // Scarred Orc, low swept tie, plait and weathered multi-strand beard
    DG_Recipe(vec3f(.044,.038,.029),vec3f(.105,.092,.068),vec3f(.036,.035,.025),vec3f(.68,.65,.48),
        vec3f(.72,.24,.18),vec2f(.42,.46),vec3f(3,.50,.72),vec4f(13,4.8,2.4,1.1),vec4f(.85,220,24000,.10),0,true,false),
    // Elder-74F, luminous fine pearl-silver nape chignon and airy translucent wisps
    DG_Recipe(vec3f(.34,.33,.315),vec3f(.58,.565,.545),vec3f(.148,.142,.136),vec3f(1.36,1.32,1.24),
        vec3f(.08,.06,.88),vec2f(.33,.38),vec3f(2.4,.72,.68),vec4f(13.5,3.2,1.6,.8),vec4f(.50,420,24000,.40),-12,false,false)
);

fn dg_recipe(s: u32) -> DG_Recipe {
    switch min(s, 4u) {
        case 0u: { return DG_RECIPES[0u]; }
        case 1u: { return DG_RECIPES[1u]; }
        case 2u: { return DG_RECIPES[2u]; }
        case 3u: { return DG_RECIPES[3u]; }
        default: { return DG_RECIPES[4u]; }
    }
}

fn dg_config(subject: u32, shot: vec3f, tier: u32, key: vec3f, rim: vec3f,
             key_rgb: vec3f, rim_rgb: vec3f, scar_xy: vec4f) -> DG_Cfg {
    let r = dg_recipe(subject);
    let a = array<vec4f,5>(vec4f(2.4,.65,.18,.58),vec4f(2,.38,.24,.43),
        vec4f(2.15,.44,.72,.30),vec4f(2.2,.72,.35,.68),vec4f(1.95,.38,.65,.22))[subject];
    let b = array<vec2f,5>(vec2f(.08,.72),vec2f(.24,.83),vec2f(.30,1.05),vec2f(.18,.78),vec2f(.45,.95))[subject];
    // Include the chignon, both shoulders and the end of the warrior tail.
    let lo = vec3f(-104,144,-96);
    var hi = vec3f(104,448,168);
    var origin = lo;
    switch subject {
        case 2u: { origin=vec3f(-136,60,-152); hi=vec3f(136,440,144); }
        case 3u: { origin=vec3f(-120,96,-184); hi=vec3f(120,448,168); }
        case 4u: { origin=vec3f(-104,224,-128); hi=vec3f(104,440,144); }
        default: {}
    }
    return DG_Cfg(vec4f(shot,f32(subject)),vec4f(normalize(key),1),vec4f(key_rgb,.042),
        vec4f(normalize(rim),1.2),vec4f(rim_rgb,.38),vec4f(.085,.092,.108,.72),
        vec4f(rim_rgb,f32(tier)),scar_xy,a,vec4f(b,.10,r.clump.z),vec4f(1.1,.93,.78,r.mass.w),
        vec4f(origin,.31),vec4f(vec3f(DG_VOL_SIZE)/(hi-origin),.05),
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
// Only surface details use individual curves. Silhouette escapes follow
// the swept sections directly, including in the portrait LOD.
const DG_BABY = 1u;
const DG_BEARD = 2u;
const DG_MOUSTACHE = 3u;
const DG_STUBBLE = 4u;
const DG_BROW = 5u;
const DG_SCALP = 6u;
const DG_FADE = 7u;

struct DG_Family {
    kind: u32, count: u32, segs: u32, radius: vec2f, len: vec2f, turns: f32,
}
const DG_FAMILIES = array<DG_Family,40>(
    DG_Family(DG_BABY,1300,4,vec2f(16,30),vec2f(5,14),0),
    DG_Family(DG_BEARD,2000,4,vec2f(38,60),vec2f(2.2,6.2),0),
    DG_Family(DG_MOUSTACHE,900,4,vec2f(32,46),vec2f(3.0,7.2),0),
    DG_Family(DG_STUBBLE,4700,2,vec2f(34,54),vec2f(.45,1.85),0),
    DG_Family(DG_BROW,1500,5,vec2f(24,38),vec2f(4.2,11.5),0),
    DG_Family(DG_SCALP,1800,10,vec2f(22,38),vec2f(16,38),.75),
    DG_Family(),DG_Family(),

    DG_Family(DG_FADE,1800,12,vec2f(40,72),vec2f(1.4,8.5),1.18),
    DG_Family(DG_SCALP,2000,12,vec2f(48,82),vec2f(6.0,14.5),1.48),
    DG_Family(DG_BABY,600,12,vec2f(26,46),vec2f(2.0,6.2),.85),
    DG_Family(DG_BEARD,1450,12,vec2f(38,66),vec2f(1.8,6.2),.85),
    DG_Family(DG_MOUSTACHE,650,12,vec2f(40,66),vec2f(2.2,5.2),.72),
    DG_Family(DG_STUBBLE,1150,12,vec2f(26,44),vec2f(.55,2.2),.28),
    DG_Family(DG_BROW,1350,12,vec2f(28,46),vec2f(3.8,10.5),.22),
    DG_Family(),

    DG_Family(DG_BABY,1400,5,vec2f(14,26),vec2f(6,22),0),
    DG_Family(DG_BROW,1700,5,vec2f(20,33),vec2f(4.0,9.8),0),
    DG_Family(DG_SCALP,3600,10,vec2f(18,34),vec2f(42,145),0),
    DG_Family(),DG_Family(),DG_Family(),DG_Family(),DG_Family(),

    DG_Family(DG_FADE,600,3,vec2f(30,48),vec2f(1.6,7.5),0),
    DG_Family(DG_BROW,1300,5,vec2f(36,58),vec2f(5.5,15.5),0),
    DG_Family(DG_BEARD,4100,6,vec2f(38,60),vec2f(4.5,24.0),0),
    DG_Family(DG_MOUSTACHE,700,4,vec2f(34,52),vec2f(3.5,11.5),0),
    DG_Family(DG_STUBBLE,2200,2,vec2f(34,56),vec2f(.7,2.6),0),
    DG_Family(DG_BABY,480,4,vec2f(19,34),vec2f(4,14),0),
    DG_Family(DG_SCALP,1700,8,vec2f(30,50),vec2f(28,76),0),
    DG_Family(),

    DG_Family(DG_BABY,1600,5,vec2f(13,24),vec2f(8,28),0),
    DG_Family(DG_BROW,1350,5,vec2f(18,30),vec2f(4.0,10.2),0),
    DG_Family(DG_SCALP,4400,9,vec2f(13,26),vec2f(32,92),0),
    DG_Family(),DG_Family(),DG_Family(),DG_Family(),DG_Family()
);

// Direct switch accessor avoids materializing DG_FAMILIES (40 structs) on the
// function stack inside loops with dynamic indexing (NVIDIA Blackwell SPIR-V hazard).
fn dg_family(s: u32, slot: u32) -> DG_Family {
    switch (min(s, 4u) << 3u) | min(slot, 7u) {
        case 0u: { return DG_FAMILIES[0u]; }
        case 1u: { return DG_FAMILIES[1u]; }
        case 2u: { return DG_FAMILIES[2u]; }
        case 3u: { return DG_FAMILIES[3u]; }
        case 4u: { return DG_FAMILIES[4u]; }
        case 5u: { return DG_FAMILIES[5u]; }
        case 8u: { return DG_FAMILIES[8u]; }
        case 9u: { return DG_FAMILIES[9u]; }
        case 10u: { return DG_FAMILIES[10u]; }
        case 11u: { return DG_FAMILIES[11u]; }
        case 12u: { return DG_FAMILIES[12u]; }
        case 13u: { return DG_FAMILIES[13u]; }
        case 14u: { return DG_FAMILIES[14u]; }
        case 16u: { return DG_FAMILIES[16u]; }
        case 17u: { return DG_FAMILIES[17u]; }
        case 18u: { return DG_FAMILIES[18u]; }
        case 24u: { return DG_FAMILIES[24u]; }
        case 25u: { return DG_FAMILIES[25u]; }
        case 26u: { return DG_FAMILIES[26u]; }
        case 27u: { return DG_FAMILIES[27u]; }
        case 28u: { return DG_FAMILIES[28u]; }
        case 29u: { return DG_FAMILIES[29u]; }
        case 30u: { return DG_FAMILIES[30u]; }
        case 32u: { return DG_FAMILIES[32u]; }
        case 33u: { return DG_FAMILIES[33u]; }
        case 34u: { return DG_FAMILIES[34u]; }
        default: { return DG_Family(); }
    }
}

struct DG_StrandSlot {
    found: bool,
    slot: u32,
    ordinal: u32,
    first: u32,
    family: DG_Family,
}
fn dg_locate_strand(s: u32, id: u32) -> DG_StrandSlot {
    var res = DG_StrandSlot(false, 8u, id, 0u, DG_Family());
    for (var slot = 0u; slot < 8u; slot++) {
        let f = dg_family(s, slot);
        if !res.found {
            if res.ordinal < f.count {
                res.found = true;
                res.slot = slot;
                res.family = f;
            } else {
                res.ordinal -= f.count;
                res.first += f.count * (f.segs + 1u);
            }
        }
    }
    return res;
}
fn dg_atan2_safe(y: f32, x: f32) -> f32 {
    return select(0., atan2(y, x), y * y + x * x > 1e-12);
}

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

// One arch for density and for the opposing combs above and below it.
fn dg_brow_height(x: f32) -> f32 {
    let u = (abs(x)-.38)/.25;
    return .211-.024*u-.040*u*u+.006*sin(33.*x+.5);
}

// Anatomical fields in the caller's skull frame. Shared by both surface tiers.
// The face chart masks are upper lip, lower lip, ear. The tissue ID excludes
// intraoral surfaces, tooth rows (including tusks), globes and socket lining.
struct DG_Zones {
    hair: f32, jaw: f32, brow: f32, moustache: f32, ear: f32,
    fuzz: f32, can_grow: bool, cheek_edge: f32,
}
fn dg_zones(p: vec3f, mask: vec3f, c: DG_Cfg, r: DG_Recipe) -> DG_Zones {
    let q = dg_local(p,c);
    let x = abs(q.x);
    let scalp = hm_unit((p-c.ellip_ctr_bx.xyz-DG_SKULL_OFFSET)/DG_SKULL_AXES,vec3f(0,1,0));
    let az = dg_atan2_safe(scalp.x,scalp.z);
    let border = hm_hairline(az,u32(c.cam.w));
    let scar = dg_scar_weight(p,c);
    let hair = DG_SKULL_AXES.y*(scalp.y-border)+dg_scallop(80.*az,r.border.yzw)-18.*scar;
    let face = smoothstep(.28,.61,q.z);
    let brow_u = (x-.38)/.25;
    let brow_y = dg_brow_height(q.x);
    let brow_width = mix(.043,.018,smoothstep(.18,1.,brow_u));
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
    let rise = smoothstep(.24,.97,x);
    let cheek = -.56+.41*rise-select(0.,.055*sin(DG_PI*rise),r.coils)
              + select(0.,.105*smoothstep(.10,.85,x)+.045*(1.-smoothstep(.05,.35,x)),r.has_tusks);
    let rear_z = mix(-.18,.14,smoothstep(-.92,-.18,q.y));
    var scallop = dg_scallop(80.*q.x+55.*q.y,vec3f(4.2,2.1,1.1));
    var cheek_edge = 0.;
    if c.cam.w==0. || r.coils || r.has_tusks {
        // Skull azimuth keeps the scallops moving along both cheeks. Also
        // gives the Orc an irregular 8-14 mm guard-hair transition band.
        let depth = 110.*(cheek-q.y);
        let cheek_band = smoothstep(.24,.46,x)*smoothstep(.02,.28,q.z)*
            (1.-smoothstep(12.,27.,abs(depth)));
        if cheek_band>0. {
            let u = dg_atan2_safe(q.x,q.z)*80.;
            scallop=mix(scallop,dg_scallop(u+.12*depth,vec3f(6.8,3.3,1.55)),cheek_band);
            let gaps = .58*sin(.29*u+.22*depth)+.42*cos(.47*u-.35*depth);
            cheek_edge=cheek_band*(.35+.65*smoothstep(-.65,.68,gaps));
        }
    }
    var jaw = min(min(cheek-q.y,q.y+.992),.72*(q.z-rear_z))*110.+scallop;
    let margin = select(lip-1.12,min(lip-1.12,tusk_d-1.),r.has_tusks);
    let lip_scale = select(14.,32.,r.has_tusks);
    jaw = mix(jaw,min(jaw,lip_scale*margin),face)-18.*(lip_mask+scar);
    let ear = smoothstep(.25,.75,mask.z);
    let can_grow = !nose && scar<=.35 && tusk_mask<.5 && max(mask.x,mask.y)<=.035 &&
        (face<=.5 || lip>=1.12);
    // Vellus clears the whole socket, independent of the lash row width.
    let socket = (x-.39)/.19;
    let bare = (abs(socket)>1.2 || abs(q.y-.03-.009*socket)>.105) && hair<0. && q.y> -1.12;
    return DG_Zones(hair,jaw,brow*(1.-scar),upper,ear,
        select(0.,1.,can_grow && (bare || ear>.5)),can_grow,cheek_edge);
}
fn dg_beard_tufts(q: vec3f, r: DG_Recipe) -> f32 {
    if !r.has_tusks { return 1.; }
    let face = smoothstep(.28,.61,q.z);
    let chin_core = (1.-smoothstep(.16,.48,abs(q.x)))*smoothstep(-.92,-.62,q.y)*face;
    let tufts = .35+.65*smoothstep(-.3,.4,sin(q.x*21.+q.y*8.)+cos(q.y*17.));
    // Preserve continuous upper-chin beard density while keeping rugged lateral
    // cheek tufts so the Orc beard bridges cleanly from skin into the six forks.
    return max(tufts*(.34+.66*(1.-smoothstep(-.86,-.28,q.y))),.85*chin_core);
}
fn dg_weight(k: u32, z: DG_Zones, q: vec3f, r: DG_Recipe) -> f32 {
    if !z.can_grow || z.ear>=.5 { return 0.; }
    let w = r.border.x;
    let beard_width = select(14.,18.,r.coils || r.has_tusks)+6.*z.cheek_edge;
    let onset = select(0.,3.5*z.cheek_edge,r.coils);
    let fade = smoothstep(onset,beard_width,z.jaw);
    let x = abs(q.x);
    let face = smoothstep(.28,.61,q.z);
    let temple = smoothstep(.44,.89,x)*smoothstep(.06,.34,q.z);

    switch k {
        case DG_BABY: {
            let elder_temple = select(w,1.75*w,r.pigment.z>.8 && temple>.25);
            let border = smoothstep(-w,1.,z.hair)*(1.-smoothstep(0.,elder_temple,z.hair));
            let fringe = select(1.15,1.85,r.pigment.z>.8);
            return border*(.32+.68*smoothstep(-.5,.25,q.z)+fringe*temple);
        }
        case DG_BEARD: {
            var chin_acc = 1.;
            if !r.has_tusks && !r.coils {
                chin_acc = 1.+1.05*(1.-smoothstep(.16,.58,x))*(1.-smoothstep(-.82,-.54,q.y));
            } else if r.has_tusks {
                let upper_chin = (1.-smoothstep(.18,.48,x))*smoothstep(-.90,-.76,q.y)*(1.-smoothstep(-.68,-.56,q.y))*face;
                let cheek_bridge = smoothstep(.18,.55,x)*smoothstep(-.75,-.42,q.y)*(1.-smoothstep(-.40,-.25,q.y))*face;
                chin_acc = 1.+2.2*upper_chin+.85*cheek_bridge;
            }
            let edge_cut = select(.56,.36,r.has_tusks);
            return fade*dg_beard_tufts(q,r)*chin_acc*(1.-edge_cut*z.cheek_edge);
        }
        case DG_STUBBLE: {
            let outer = -.28*beard_width-4.*z.cheek_edge;
            let env = smoothstep(outer,2.,z.jaw);
            if !r.has_tusks && !r.coils {
                let interior = .72+.28*fade+(1.-fade)*(.28*(1.-.65*z.cheek_edge));
                let chin = 1.+.65*(1.-smoothstep(.18,.55,x))*(1.-smoothstep(-.82,-.58,q.y));
                return env*interior*chin*(1.-.42*z.cheek_edge*(1.-fade));
            }
            if r.has_tusks {
                let upper_chin_s = (1.-smoothstep(.18,.48,x))*smoothstep(-.88,-.74,q.y)*(1.-smoothstep(-.67,-.56,q.y))*face;
                return env*(.55+.45*fade+2.0*upper_chin_s)*(1.-.45*z.cheek_edge*(1.-fade));
            }
            return env*(.60+.40*fade)*(1.-.50*z.cheek_edge*(1.-fade));
        }
        case DG_MOUSTACHE: { return z.moustache*mix(.55,1.,smoothstep(0.,.08,x)); }
        case DG_BROW: {
            let pattern = sin(63.*q.x+14.*q.y)+.51*cos(114.*q.x-32.*q.y);
            return z.brow*(.72+.27*pattern);
        }
        case DG_SCALP: {
            if r.coils {
                return smoothstep(10.,28.,z.hair)*(.55+.45*smoothstep(-.45,.35,q.z));
            }
            if r.pigment.z>.8 {
                let px = 80.*q.x;
                let dz = 96.*q.z;
                let sweep = smoothstep(-66.,-9.,-dz);
                let part_c = -12.*(1.-.62*sweep)+1.35*sin(.11*dz)+.62*cos(.31*dz);
                let part_break = .52+.48*sin(.37*dz+1.1);
                let part_gap = (1.-smoothstep(.6,4.2,abs(px-part_c)))*smoothstep(-35.,25.,dz)*part_break;
                let thin = .52+.48*smoothstep(-.6,.5,sin(.14*px+.09*dz)+.55*cos(.21*px-.17*dz));
                return smoothstep(-2.,12.,z.hair)*(.50+.50*smoothstep(-.35,.45,q.z))*(1.-.55*part_gap)*thin*(1.-.30*temple);
            }
            if r.pigment.z==0. {
                return smoothstep(-2.,12.,z.hair)*(.42+.58*smoothstep(-.35,.45,q.z)+.45*temple);
            }
            return smoothstep(-2.,14.,z.hair)*(.45+.55*smoothstep(-.35,.45,q.z)+.35*temple);
        }
        case DG_FADE: {
            let f_lo = select(-.5*w,-.8*w,r.coils);
            let f_hi = select(vec2f(8.,24.),vec2f(32.,52.),r.coils);
            let boost = select(1.,1.+.85*temple,r.coils);
            return smoothstep(f_lo,.5*w,z.hair)*(1.-smoothstep(f_hi.x,f_hi.y,z.hair))*boost;
        }
        default: { return 0.; }
    }
}

// The fourth word of each UV bin is spare. The first two track successful
// deposits across the entire bake, independent of the view and of clay mode.
const DG_ROOT_COUNT = 3u;
const DG_DEPOSIT_LANES = 7u;
const DG_BLOCK = 128u;
const DG_FACE_CAP = 147456u;
const DG_BIN_HEADER = 48u;
const DG_FAMILY_BASE = 16u;
const DG_JAW_OK = 11u;
const DG_JAW_BAD = 12u;
const DG_JAW_ERROR = 14u;

// Spare UV words persist with the bake. Copy them to the live bin header
// only after deposition. A missing dispatch cannot masquerade as zero errors.
fn dg_counter(i: u32) -> u32 { return 4u*i+3u; }
fn dg_expected_jaw(s: u32) -> u32 {
    switch min(s, 4u) {
        case 0u: { return 24u; }
        case 3u: { return 36u; }
        default: { return 0u; }
    }
}
fn dg_failures(s: u32) -> u32 {
    var failures = 0u;
    for (var slot=0u; slot<8u; slot++) {
        let f = dg_family(s,slot);
        if f.count==0u { continue; }
        let base = dg_counter(DG_FAMILY_BASE+4u*f.kind);
        if DG_Density[base]==0u || DG_Density[base+4u]!=f.count ||
           DG_Density[base+8u]!=0u || DG_Density[base+12u]!=f.count {
            failures|=1u<<f.kind;
        }
    }
    return failures;
}

@compute @workgroup_size(1)
fn dg_invalidate_bake() {
    DG_BakeJobs[0]=vec4u(0);
}

// Indirect dispatch reads xyz only. Validate the cache against the actual
// configured subject and tier after the rig and config producers have run.
// A consumed dirty flag alone cannot certify a populated strand buffer.
@compute @workgroup_size(1)
fn dg_prepare_bake() {
    let subject = min(u32(max(DG_GroomCfg[0].w, 0.)), 4u);
    let subject_key = 1u+subject;
    let tier = u32(DG_GroomCfg[6].w);
    let cached = DG_BakeJobs[0].w==subject_key && DG_BakeJobs[1].w==tier &&
        DG_Density[DG_ROOT_COUNT]!=0u && dg_failures(subject)==0u &&
        DG_Density[dg_counter(DG_JAW_OK)]==dg_expected_jaw(subject) &&
        DG_Density[dg_counter(DG_JAW_BAD)]==0u && DG_Density[DG_DEPOSIT_LANES]!=0u;
    let run = select(1u,0u,cached);
    let strands = ((arrayLength(&DG_StrandMeta)>>1u)+63u)>>6u;
    DG_BakeJobs[0]=vec4u(run*(DG_FACE_CAP/64u),1,1,subject_key);
    DG_BakeJobs[1]=vec4u(run*(9u*DG_FACE_CAP/DG_BLOCK/64u),1,1,tier);
    DG_BakeJobs[2]=vec4u(run,1,1,0);
    DG_BakeJobs[3]=vec4u(run*strands,1,1,0);
    DG_BakeJobs[4]=vec4u(run*(DG_VELLUS_MAX_TRIS/64u),1,1,0);
    DG_BakeJobs[5]=vec4u(run*((arrayLength(&DG_Density)+127u)/128u),1,1,0);
    DG_BakeJobs[6]=vec4u(run*128u,128,1,0);
    DG_BakeJobs[7]=vec4u(run*(DG_VOL_SIZE.x/4u),DG_VOL_SIZE.yz/4u,0);
    DG_BakeJobs[8]=vec4u(run*(HM_COUNT/16u),1,1,0);
    DG_BakeJobs[9]=vec4u(run*HM_COUNT*2u*HM_STEPS,1,1,0);
}

// Nine inclusive integer CDFs over rest area. Write every face once, even
// the zero tail after the last corner of the active tier. Scan that tail too
// so each distribution ends in its total on both the small and large cage.
@compute @workgroup_size(64)
fn dg_patch_mass(@builtin(global_invocation_id) gid: vec3u) {
    let face = gid.x;
    if face>=DG_FACE_CAP { return; }
    let c = dg_cfg();
    let s = min(u32(max(c.cam.w, 0.)), 4u);
    let r = dg_recipe(s);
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
    let z = dg_zones(p,dg_interp(ids,vec3f(1./3.),3),c,r);
    let normal = cross(b-a,d-a);
    let area = length(normal);
    for (var k=0u; k<8u; k++) {
        let f = dg_family(s,k);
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

// An editable rest mesh supplies nine full CDFs. A fitted cage instead
// supplies DGR1 directories and stratified picks, one word per root.
// Reject malformed directories before dereferencing a triangle or UV.
fn dg_distribution(c: DG_Cfg, slot: u32, kind: u32, count: u32) -> vec3u {
    let size = arrayLength(&DG_Mass);
    if size==9u*DG_FACE_CAP {
        let total = DG_Mass[(slot+1u)*DG_FACE_CAP-1u];
        return vec3u(0,select(count,min(total,count),slot==8u),total);
    }
    let tier = 2u*u32(c.cam.w)+u32(c.rim_glow_tier.w);
    let i = 4u+4u*(tier*9u+slot);
    if size<=i+3u || DG_Mass[0]!=0x44475231u || DG_Mass[1]!=1u { return vec3u(0); }
    // A host may round the storage allocation up to an alignment boundary.
    let used = DG_Mass[2];
    if used>size || used<364u { return vec3u(0); }
    let start = DG_Mass[i];
    let n = DG_Mass[i+1u];
    let total = DG_Mass[i+2u];
    if start<364u || start>=used || n>used-start || DG_Mass[i+3u]!=kind ||
       n!=select(count,min(total,count),slot==8u) { return vec3u(0); }
    return vec3u(start,n,total);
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
        case DG_BROW: {
            // Three intersecting brow populations: upright medial hairs,
            // laterally sweeping body hairs, and downward-crossing upper/tail hairs.
            let dy = q.y-dg_brow_height(q.x);
            let upper_row = smoothstep(-.022,.024,dy);
            let medial = 1.-smoothstep(.08,.34,lateral);
            let tail = smoothstep(.62,.96,lateral);
            let asym = .12*sin(19.*q.x+.7*side);
            let body_lift = mix(.72,-.32,lateral)-upper_row*(.58+.22*lateral);
            var lift = mix(body_lift,1.38+.35*(coin-.5),medial)-.28*tail+.38*(coin-.5)+asym;
            if r.has_tusks && coin<.18 { lift+=.78; }
            let lat_x = side*mix(.38,1.08,smoothstep(.05,.38,lateral));
            return vec3f(lat_x,lift,.22);
        }
        case DG_MOUSTACHE: {
            let wing = smoothstep(.05,.39,abs(q.x));
            return vec3f(side*(.32+1.12*wing),-.98+.27*wing,.21);
        }
        case DG_BEARD, DG_STUBBLE: {
            let yaw = atan2(q.x,q.z);
            let cheek = vec3f(cos(yaw),0,-sin(yaw));
            let turn = -side*hm_beard_flow(yaw,300.+110.*q.y);
            let chin = 1.-smoothstep(.12,.41,abs(yaw));
            let whorl = .22*sin(15.*yaw+7.*q.y)+.16*sin(26.*yaw);
            return vec3f(0,-1,.11)+cheek*(turn+chin*whorl+.28*(coin-.5));
        }
        case DG_BABY: {
            let temple = smoothstep(.51,.89,abs(q.x));
            let wave = .34*sin(18.*q.x+6.*q.y);
            let male_line = !r.coils && r.pigment.z<.8 && r.mass.w<.5;
            let jitter = select(0.,.55*(coin-.5),male_line);
            let back = vec3f(side*(.26+.46*temple)+wave+jitter,.78-.54*temple,-.76);
            let loose = vec3f(side*.44+wave+jitter,select(-.54-.31*temple,.12-.28*temple,male_line),.29);
            let loose_p = select(.16+.23*temple,.10+.14*temple,male_line);
            return select(back,loose,coin<loose_p);
        }
        case DG_SCALP: {
            let part_x = r.part/80.;
            let p_side = select(-1.,1.,q.x>=part_x);
            let temple = smoothstep(.42,.88,abs(q.x));
            let jitter = .28*(coin-.5);
            if r.pigment.z>.8 {
                // Elder-74F: broken silver part with ~18% gentle crossing strands
                // sweeping back cleanly toward the nape chignon.
                let cross_p = select(p_side,-p_side,coin<.18 && abs(q.x-part_x)<.16);
                let out_w = .48*(1.-smoothstep(.04,.38,abs(q.x-part_x)))*(1.-temple);
                return vec3f(cross_p*(.22+out_w)+jitter,.20-.45*temple,-1.);
            }
            if r.pigment.z==0. {
                // Silvan-28F: part sweeps outward over the temples and drapes downward.
                let drape_y = -.35-.72*temple-.42*(1.-smoothstep(-.15,.45,q.y));
                return vec3f(p_side*(.56+.22*(1.-temple))+jitter,drape_y,-.58-.28*smoothstep(-.4,.3,q.z));
            }
            if r.has_tusks {
                // Scarred Orc: swept back toward the rear warrior tie.
                return vec3f(.18*side+jitter,.16-.32*temple,-1.);
            }
            if !r.coils {
                // Fair-58M: side-parted forelock sweeps right-and-back over the left part.
                let fore = 1.-smoothstep(.05,.65,abs(q.x+.18));
                return vec3f(mix(p_side*.32,.68,fore)+jitter,.38-.42*temple,-.82);
            }
            return vec3f(.16*side+jitter,.28,-.92);
        }
        default: { return vec3f(.19*side,.24,-1); }
    }
}
struct DG_Guide {
    p: vec3f, n: vec3f, h: vec3f, b: vec3f,
    len: f32, lat: f32, phase: f32, seed: f32, line: f32,
}
fn dg_curve(g: DG_Guide, f: DG_Family, t: f32, c: DG_Cfg) -> vec3f {
    let k = f.kind;
    let s = g.len*t;
    let wiggle = sin(g.phase+6.28*t)-sin(g.phase);
    let bend = g.b*(g.lat*t*t+.016*g.len*wiggle);
    let q = dg_local(g.p,c);
    switch k {
        case DG_SCALP: {
            // March interior scalp strands along the fitted skull surface so
            // long curves wrap organically over the crown canopy without spiking
            // or clipping, releasing into gravity waves on Silvan drape.
            let sc = c.ellip_ctr_bx.xyz+DG_SKULL_OFFSET;
            let d0 = hm_unit((g.p-sc)/DG_SKULL_AXES,vec3f(0,1,0));
            let t_axis = dg_tangent(d0,g.h/DG_SKULL_AXES);
            let b_axis = hm_unit(cross(d0,t_axis),vec3f(1,0,0));
            let root_err = g.p-dg_on_skull(d0,0.,c)[0];
            let style = u32(c.cam.w);
            // On Silvan drape, wrap along the skull dome up to ~68 mm before
            // transferring remaining arc length into gravity-driven waves so
            // physical strand length is conserved without under-neck wraparound.
            let ang = select(s,min(s,68.),style==2u)/92.;
            let turn_n = select(1.,f.turns,f.turns>0.);
            let wave_amp = select(.014,.024,style==0u || style==3u);
            let wobble = wave_amp*(sin(2.*DG_PI*turn_n*t+g.phase)-sin(g.phase))*smoothstep(0.,.30,t)
                       + (g.lat/92.)*t*smoothstep(0.,.25,t);
            let d_geo = normalize(d0*cos(ang)+t_axis*sin(ang)+b_axis*wobble);
            let temple = smoothstep(.46,.92,abs(d_geo.x));
            var peak = mix(11.6,4.6,temple)+2.2*g.seed;
            if style==0u {
                let fore = (1.-smoothstep(.04,.75,abs(q.x+.20)))*smoothstep(-.15,.65,d0.z);
                peak = mix(11.2,4.4,temple)+5.0*fore+2.4*g.seed;
            } else if style==2u {
                peak = mix(12.2,5.0,temple)+2.8*g.seed;
            } else if style==4u {
                let part_open = dg_part(g.p,c,DG_RECIPES[4]);
                peak = mix(6.8,3.2,temple)*(1.-.38*part_open)+2.0*g.seed;
            }
            let lift = peak*smoothstep(0.,.22,t)*(1.-.34*smoothstep(.72,1.,t));
            let hit = dg_on_skull(d_geo,lift,c);
            var p = hit[0]+root_err*(1.-smoothstep(0.,.22,t));
            if style==0u {
                p += hit[1]*(1.15*sin(2.*DG_PI*turn_n*t+g.phase)*smoothstep(.10,.82,t));
            } else if style==2u {
                // Release long chestnut strands past the temporal ridge into broad
                // 35-60 mm waves crossing over the drape and framing the silhouette.
                let hang = smoothstep(.24,.64,t)*max(0.,s-32.);
                if hang>0. {
                    let w_len = 36.+24.*g.seed;
                    let w_ang = 2.*DG_PI*s/w_len+g.phase;
                    let side_x = select(-1.,1.,d0.x>=0.);
                    let drift = vec3f(side_x*(.18+.16*sin(w_ang)),-.92,-.18+.14*cos(w_ang));
                    p += drift*hang;
                    // Keep descending strands clear of the cheek and skull hull.
                    if p.y>210. {
                        let hd = hm_unit((p-sc)/DG_SKULL_AXES,d_geo);
                        let hull = dg_on_skull(hd,2.8,c);
                        let depth_in = dot(p-hull[0],hull[1]);
                        if depth_in<0. { p -= hull[1]*depth_in; }
                    }
                }
            }
            return p;
        }
        case DG_BEARD: {
            let gravity = .65*smoothstep(7.,25.,s);
            let root = .88*g.h+(.26+.13*g.seed)*g.n;
            let axis = g.p+s*mix(root,vec3f(0,-1,.07),gravity);
            if c.cam.w==3. {
                // Five segments resolve at most 1.4 turns on the longest
                // guards. Keep the curl off the skin as gravity takes over.
                let theta = g.phase+.17*s+.9*t;
                let curl = g.b*sin(theta)+g.n*(.62+.55*cos(theta));
                return axis+smoothstep(0.,.4,t)*(g.b*g.lat+min(.14*g.len,3.8)*curl);
            }
            return axis+.78*bend+g.b*(.046*s*sin(g.phase+3.6*t));
        }
        case DG_MOUSTACHE: {
            let wing = smoothstep(.11,.40,abs(q.x));
            let sweep = g.h*(.86-.10*t)+g.n*(.39-.19*t);
            return g.p+s*sweep+.72*bend-vec3f(0,.21*wing*t*s,0);
        }
        case DG_BROW: {
            // The lateral tail lies flatter. Scale its fall by strand
            // length so a new, short hair cannot turn back into the brow.
            let tail = smoothstep(.39,.63,abs(q.x));
            let comb = g.h+mix(.21,.12,tail)*g.n;
            return g.p+s*comb+bend-vec3f(0,s*t*(.11+.09*tail),0);
        }
        case DG_BABY: {
            // Vary handedness and length together. The shortest hairs
            // sit almost flat, with only occasional tight temple hooks.
            let curl = f.turns>0.;
            let angle = select(.28+1.03*g.seed,2.*DG_PI*f.turns*(.39+.87*g.seed),curl);
            let turn = select(-1.,1.,sin(g.phase)>0.);
            let sweep = g.h*sin(angle*t)+g.b*turn*(1.-cos(angle*t));
            let height = min(.28*s,1.05+.065*s)*(.61+.39*sin(DG_PI*t));
            return g.p+g.len/angle*sweep+g.n*height+.37*bend;
        }
        default: { return g.p+s*(g.h*(.81-.17*t)+g.n*(.59-.22*t))+bend; }
    }
}
fn dg_coil_curve(g: DG_Guide, f: DG_Family, t: f32, c: DG_Cfg) -> vec3f {
    if f.kind==DG_BABY { return dg_curve(g,f,t,c); }
    if f.kind==DG_BROW {
        let curl = sin(2.*DG_PI*t*f.turns+g.phase)-sin(g.phase);
        return dg_curve(g,f,t,c)+.48*curl*g.b;
    }
    let crown = f.kind==DG_SCALP;
    let high = f.kind==DG_FADE;
    let jaw = f.kind==DG_BEARD || f.kind==DG_STUBBLE;
    // Density comes from the follicle CDF. Growth begins before curl,
    // transitioning continuously from short temple stubble into >= 1.0-turn
    // helical fade and interior 4C crown coils.
    let fade = select(1.,smoothstep(-4.,26.,g.line),high);
    let twist = select(select(1.,smoothstep(2.,16.,g.line),jaw),smoothstep(0.,16.,g.line),high);
    let height = select(mix(.85,g.len,fade),g.len,crown);
    let axis = normalize(mix(g.h,g.n,select(select(.30+.20*twist,.74,high),.86,crown)));
    let a = dg_tangent(axis,g.b);
    let b = cross(axis,a);
    let handed = select(-1.,1.,sin(g.phase*3.17)>0.);
    let base_turns = max(select(0.,1.12,crown),f.turns+.30*(g.seed-.5));
    let turns = select(base_turns*(.24+.76*twist),base_turns,crown);
    let theta = 2.*DG_PI*t*turns*handed+g.phase;
    let curl = a*(cos(theta)-cos(g.phase))+b*(sin(theta)-sin(g.phase));
    let gather = select(.46,.14,g.seed<.22);
    let radius = select(min(1.05,.18*height)*(.08+.92*twist),clamp(.48+.54*g.seed,.45,1.05),crown);
    return g.p+axis*height*t+g.b*g.lat*t*gather+curl*radius*smoothstep(0.,.24,t);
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
    if (r.coils && k==DG_BROW) || r.pigment.z==0. { return 0.; }
    let x = .55*(f32(code&15u)+.5)/16.+.45*dg_rand(seed);
    let d = max(vec2f(x)-vec2f(.55,.45),vec2f(0));
    let percentile = saturate((x*x-dot(d,d))/(2.*.55*.45));
    let chin = (1.-smoothstep(-.84,-.61,q.y))*(1.-smoothstep(.15,.58,abs(q.x)));
    var fraction = r.pigment.z;
    if beard {
        fraction*=select(.61,.24,r.coils || r.has_tusks);
        fraction+=select(select(.17,.075,r.has_tusks),.048,r.coils)*chin;
    }
    if k==DG_BROW { fraction*=select(.58,.42,r.pigment.z>.8); }
    return smoothstep(.97,1.03,percentile+min(1.,fraction));
}
fn dg_emit_strand_cps(first: u32, guide: DG_Guide, f: DG_Family, frame0: mat3x3f,
                      c: DG_Cfg, coils: bool, r0: f32, feather: f32, taper: f32) {
    let k = f.kind;
    let inv_segs = 1. / f32(f.segs);
    for (var j=0u; j<=f.segs; j++) {
        let t = f32(j)*inv_segs;
        var p = vec3f(0);
        if coils { p=dg_coil_curve(guide,f,t,c); } else { p=dg_curve(guide,f,t,c); }
        // Conserve subpixel coverage through the radius, including the
        // fine tip. A separate alpha taper would attenuate it twice.
        let t_pow = select(0., pow(t, 1.48), t > 0.);
        let radius = r0*feather*(.72+.28*smoothstep(0.,.14,t))*(1.-taper*t_pow);
        let delta = p-guide.p;
        var offset = vec3f(dot(frame0[0],delta),dot(frame0[1],delta),dot(frame0[2],delta));
        // Keep emergence on the exterior side of the supporting plane; allow
        // long skull-hugging DG_SCALP curves to wrap freely past j==1.
        if j==0u {
            offset=vec3f(0);
        } else if j==1u || k!=DG_SCALP {
            offset.z=max(offset.z,radius+.035);
        }
        let posed = guide.p+frame0[0]*offset.x+frame0[1]*offset.y+frame0[2]*offset.z;
        DG_CPsOut[2u*(first+j)]=vec4f(offset,radius);
        DG_CPsOut[2u*(first+j)+1u]=vec4f(posed,t);
    }
}
@compute @workgroup_size(64)
fn dg_bake_strands(@builtin(global_invocation_id) gid: vec3u) {
    let id = gid.x;
    if id>=(arrayLength(&DG_MetaOut)>>1u) { return; }
    DG_MetaOut[2u*id+1u]=vec4u(0);
    let c = dg_cfg();
    let s = min(u32(max(c.cam.w, 0.)), 4u);
    let r = dg_recipe(s);
    let loc = dg_locate_strand(s,id);
    if !loc.found { return; }
    let slot = loc.slot;
    let ordinal = loc.ordinal;
    let first = loc.first+ordinal*(loc.family.segs+1u);
    let f = loc.family;
    // Even a disabled strand retains its CP extent. Its slots are invalidated
    // during projection so a recipe switch cannot expose stale segments.
    let k = f.kind;
    let tag = (k<<8u)|(f.segs+1u);
    DG_MetaOut[2u*id+1u]=vec4u(first,tag|0x80u,0,0);
    if f.segs==0u || f.segs>15u || first+f.segs>=(arrayLength(&DG_CPsOut)>>1u) { return; }
    if r.coils && (id>=DG_COIL_CAP || f.segs!=DG_COIL_SEGS) { return; }
    let seed = dg_hash(id+3541u);
    let dist = dg_distribution(c,slot,k,f.count);
    if dist.z==0u { return; }
    var face = 0u;
    var ab = vec2f(0);
    if dist.x!=0u {
        let word = DG_Mass[dist.x+ordinal];
        face=word&0x3ffffu;
        ab=vec2f(f32((word>>18u)&127u),f32(word>>25u))/126.;
        if ab.x+ab.y>1.00001 { return; }
    } else {
        let u = (f32(ordinal)+dg_rand(seed))/f32(f.count);
        face=dg_face_at(slot,min(dist.z-1u,u32(u*f32(dist.z))));
        ab=fract(vec2f(.75487767,.56984029)*f32(id)+.09*vec2f(dg_rand(seed+1u),dg_rand(seed+2u)));
        if ab.x+ab.y>1. { ab=vec2f(1)-ab; }
    }
    let i = dg_patch(c,face);
    if i==0u || DG_HeadTopo[i].w!=0u { return; }
    let ids = dg_indices(i);
    if any(ids>=vec3u(arrayLength(&DG_HeadPosed)>>2u)) ||
       ids.x==ids.y || ids.y==ids.z || ids.z==ids.x { return; }
    // A positive triangle weight certifies its centroid only. Contract the
    // jitter toward it and retest the *quantized* bind, including scar cuts.
    var bary = vec3f(0);
    var root = vec3f(0);
    var q = vec3f(0);
    var z = DG_Zones(0.,0.,0.,0.,0.,0.,false,0.);
    var accepted = false;
    for (var attempt=0u; attempt<5u; attempt++) {
        if !accepted {
            bary=dg_bary(dg_pair(ab));
            root=dg_interp(ids,bary,2);
            q=dg_local(root,c);
            z=dg_zones(root,dg_interp(ids,bary,3),c,r);
            if dg_weight(k,z,q,r)>0. {
                accepted=true;
            } else if attempt<4u {
                ab=mix(ab,vec2f(1./3.),select(.58,1.,attempt==3u));
            }
        }
    }
    if !accepted { return; }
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
    let code = dg_tutam_encode(root,h,n,min(.5*(f.len.x+f.len.y),28.),cell,.64);
    let pull = select(c.tutam_b.w,cell.z,face_hair || k==DG_BROW);
    var lat = (f32((code>>4u)&15u)/7.5-1.)*1.6*pull;
    // The clump that shades together also turns together. Let boundary
    // hairs escape the guide. Keep individual phases on fine orbital
    // hairs and wisps.
    let tuft = code&15u;
    let edge = f32((code>>8u)&15u)/15.;
    let gather = select(select(pull*(1.-smoothstep(.52,1.,edge)),.25*pull,k==DG_BROW),0.,k==DG_BABY);
    let wave = dg_rand(seed+4u);
    // Take the shortest arc on the phase circle across the 0/1 seam.
    let turn = fract(dg_rand(tuft+173u)-wave+.5)-.5;
    var phase = (wave+gather*turn)*2.*DG_PI;
    let lift = mix(coin,(f32(tuft)+.5)/16.,gather);
    var growth = select(select(1.,.46,coin<.24),1.48,coin>.92);
    if k==DG_STUBBLE {
        // Keep short stubble shafts strictly < 2 mm across the beard interior.
        growth = mix(.62,1.08,coin);
    } else if s==0u && k==DG_BEARD {
        growth = select(select(.92,.52,coin<.24),1.22,coin>.90);
    } else if s==4u && k==DG_BROW && coin>.88 {
        growth = 1.32;
    }
    if s==3u && k==DG_BEARD {
        // Align Orc cheek guard hairs with the same six fork axes used by
        // hm_jaw while preserving a continuous upper-chin beard bridge.
        let yaw = dg_atan2_safe(q.x,q.z);
        let fork_u = clamp((yaw/1.23+1.)*3.,0.,5.999);
        let fork_center = (floor(fork_u)+.5)/3.-1.;
        let fork_delta = yaw-1.23*fork_center;
        let arc = 80.*yaw;
        let lock_angle = .34*arc+.86*sin(.16*arc+.065*root.y);
        let fork_core = 1.-smoothstep(.06,.24,abs(fork_delta));
        let length_bias = .42*coin+.38*fork_core+.20*(.5+.5*cos(lock_angle));
        growth=mix(.58,1.34,smoothstep(.10,.90,length_bias));
        lat-=clamp(fork_delta*7.5,-2.4,2.4)+1.15*sin(lock_angle);
        phase=.13*arc+.65*sin(.21*arc)+.52*sin(phase);
    }
    var len = mix(f.len.x,f.len.y,dg_rand(seed+5u))*select(1.,growth,short);
    var feather = 1.;
    let jaw = k==DG_BEARD || k==DG_STUBBLE;
    if jaw && !r.has_tusks {
        let inside = smoothstep(-3.,select(14.,18.,r.coils),z.jaw);
        let whisker = smoothstep(.0,.60,z.cheek_edge)*(1.-inside);
        let chin = 1.-smoothstep(.15,.64,abs(q.x));
        if k==DG_STUBBLE {
            len*=mix(.58,1.,inside)*(1.-.22*whisker);
            feather=mix(.55,1.,inside)*(1.-.25*whisker);
        } else {
            len*=mix(select(.42,.28,r.coils),1.,inside)*(1.-.28*whisker);
            len*=.92+select(.16,.28,!r.coils)*chin;
            feather=mix(.48,1.,inside)*(1.-.28*whisker);
        }
        // A short bristle must not travel farther sideways than it grows.
        lat*=min(inside,.23*len);
    } else if s==3u && k==DG_BEARD {
        // Continuous upper-chin and cheek bridge transitioning into the six heavy forks.
        let inside = smoothstep(-2.,18.,z.jaw);
        let upper_chin = (1.-smoothstep(.18,.48,abs(q.x)))*smoothstep(-.90,-.76,q.y)*(1.-smoothstep(-.68,-.54,q.y));
        let upper_cheek = smoothstep(-.62,-.32,q.y)*(1.-upper_chin);
        let whisker = smoothstep(.0,.62,z.cheek_edge)*(1.-inside);
        len*=mix(mix(.36,.62,upper_chin),1.,inside*(1.-.42*upper_cheek))*(1.-.24*whisker);
        feather=mix(mix(.58,.85,upper_chin),1.,inside)*(1.-.20*whisker);
        lat*=min(inside,.28*len);
    } else if s==3u && k==DG_STUBBLE {
        feather=mix(.62,1.,smoothstep(-8.,4.,z.jaw));
    }
    if s==4u && k==DG_BABY {
        let temple = smoothstep(.44,.89,abs(q.x))*smoothstep(.06,.34,q.z);
        len*=1.+.34*temple;
    }
    let guide = DG_Guide(root,n,h,b,len,lat,phase,lift,select(z.hair,z.jaw,jaw));
    let grey = dg_silver(code,seed+6u,r,k,q,face_hair);
    let r0 = mix(f.radius.x,f.radius.y,dg_rand(seed+7u))*.001;
    if k==DG_BABY {
        let temple = smoothstep(.44,.89,abs(q.x))*smoothstep(.06,.34,q.z);
        let elder_soft = select(1.,.74+.26*temple,s==4u);
        feather=mix(.50,1.,smoothstep(-r.border.x,r.border.x,z.hair))*elder_soft;
    }
    if k==DG_BROW { feather=1.-.26*smoothstep(.46,.65,abs(q.x)); }
    let taper = select(select(.76,.84,k==DG_SCALP && (s==2u || s==4u)),.88,k==DG_BROW || k==DG_BABY);
    let density = select(select(1.8,.75,face_hair),.28,short && !face_hair)*feather;
    DG_MetaOut[2u*id]=vec4u(ids,dg_pair(ab));
    DG_MetaOut[2u*id+1u]=vec4u(first,tag|(code<<16u),dg_pair(uv),fiber::pack_half2(vec2f(grey,density)));
    dg_emit_strand_cps(first,guide,f,frame0,c,r.coils,r0,feather,taper);
}

// Intersect a scaled ray with the fitted convex skull. The library
// topology also accepts the older ellipsoid-only directory.
const DG_SKULL_AXES = vec3f(78,99,96);
const DG_SKULL_OFFSET = vec3f(0,10,-8);
fn dg_on_skull(d: vec3f, lift: f32, c: DG_Cfg) -> mat2x3f {
    let center = c.ellip_ctr_bx.xyz+DG_SKULL_OFFSET;
    let ray = d*DG_SKULL_AXES;
    let n = normalize(d/DG_SKULL_AXES);
    let info = DG_HeadTopo[3];
    let first = info.x+u32(c.cam.w)*info.w;
    var r = 1.;
    if info.w==544u && first+544u<=arrayLength(&DG_HeadTopo) {
        let az = i32(round(dg_atan2_safe(n.x,n.z)*(16./DG_PI)));
        let el = i32(round(asin(clamp(n.y,-1.,1.))*(16./DG_PI)))+8;
        r=2.;
        for (var y=max(0,el-3); y<=min(16,el+3); y++) {
            for (var x=az-3; x<=az+3; x++) {
                let plane = bitcast<vec4f>(DG_HeadTopo[first+u32(y*32)+(u32(x+32)&31u)]);
                r=min(r,(plane.w-dot(plane.xyz,center))/max(.001,dot(plane.xyz,ray)));
            }
        }
    }
    return mat2x3f(center+r*ray+lift*n,n);
}
fn dg_guide(style: u32, id: u32) -> HM_Lock {
    let seed = dg_hash(id+725u);
    return hm_lock(style,id,vec3f(dg_rand(seed),dg_rand(seed+1u),dg_rand(seed+2u)));
}
fn dg_lock_point(g: HM_Lock, t: f32, c: DG_Cfg) -> HM_Point {
    var m = hm_path(g,t);
    switch g.kind {
        case HM_CROWN, HM_COIL, HM_NAPE, HM_TEMPLE: {
            let hit = dg_on_skull(m.outward,m.center.x,c);
            m.center=hit[0];
            m.outward=hit[1];
        }
        case HM_TENDRIL: {
            // Re-evaluate the actual parent. Reading its output here
            // would race another invocation of this same dispatch.
            // The two temples climb at different rates. These sample
            // pairs separate the fitted releases by 13–19 mm vertically.
            let release = f32(3u+g.index%g.lanes+select(0u,5u,g.index>=g.lanes))/f32(HM_STEPS);
            if t<release+.49 {
                let from_edge = 2u+g.index%g.lanes;
                let parent = select(from_edge,23u-from_edge,g.index>=g.lanes);
                let guide = dg_guide(g.style,parent);
                let crown = hm_crown(guide,min(t,release));
                let hit = dg_on_skull(crown.outward,crown.center.x,c);
                // A direct blend from the ascending parent to the falling
                // tendril turns through >90 degrees in one interval. Turn
                // on a 7–9 mm arc over eight intervals, then run tangent.
                var p = hit[0];
                if t>release {
                    let prev = hm_crown(guide,release-1./f32(HM_STEPS));
                    let axis = normalize(p-dg_on_skull(prev.outward,prev.center.x,c)[0]);
                    let n = dg_tangent(axis,vec3f((.34+.18*g.noise.y)*sign(p.x),.14*(g.noise.z-.5),1));
                    let u = 4.5*(t-release);
                    let a = (2.78+.32*g.noise.y)*min(1.,u);
                    let exit = axis*cos(a)+n*sin(a);
                    p+=(6.8+2.8*g.noise.x)*(axis*sin(a)+n*(1.-cos(a))+exit*((2.78+.32*g.noise.y)*max(0.,u-1.)));
                }
                let free = smoothstep(release+2./9.,release+.49,t);
                m.center=mix(p,m.center,free);
                m.outward=normalize(mix(hit[1],m.outward,free));
            }
        }
        case HM_JAW: {}
        default: {
            // Preserve the free curve's tangent at both ends of the
            // attachment. The correction is zero below the occiput.
            m.center+=g.root*(1.-smoothstep(0.,.27,t));
        }
    }
    return m;
}

// Select from the CDF-bound beard follicles, never a projected point on
// a plane. The same triangle follows the mouth in both geometry tiers.
struct DG_JawBind { triangle: vec4u, error_mm: f32, valid: bool }
fn dg_bind_jaw(g: HM_Lock) -> DG_JawBind {
    let target_yaw = hm_jaw_target(g);
    var first = 0u;
    var count = 0u;
    var found_beard = false;
    for (var k=0u; k<8u; k++) {
        let f = dg_family(g.style,k);
        if !found_beard {
            if f.kind==DG_BEARD {
                count=f.count;
                found_beard=true;
            } else {
                first+=f.count;
            }
        }
    }
    var best = 1e9;
    var result = DG_JawBind(vec4u(0),0.,false);
    // Adjacent locks must see the same candidates. A different sparse
    // subset per lock left 10 mm gaps between 6 mm chin tufts. This
    // search runs only during the subject/tier bake.
    for (var i=first; i<first+count; i++) {
        let tag = DG_StrandMeta[2u*i+1u].y;
        let n = tag&255u;
        if n<2u || n>16u || ((tag>>8u)&255u)!=DG_BEARD { continue; }
        let b = DG_StrandMeta[2u*i];
        if b.x==b.y || b.y==b.z || b.x==b.z { continue; }
        let p = dg_interp(b.xyz,dg_bary(b.w),2);
        let d = (vec2f(atan2(p.x,p.z-34.),p.y)-target_yaw)*vec2f(128,1);
        let d2 = dot(d,d);
        let score = d2+.4*max(0.,78.-length(p.xz-vec2f(0,34)));
        if score<best {
            result=DG_JawBind(b,sqrt(d2),d2<=144.);
            best=score;
        }
    }
    return result;
}

fn dg_child_end(id: u32, kind: u32) -> f32 {
    // The staggered lower course has to reach the next row of curls.
    return mix(select(.72,.86,kind==HM_COIL),.99,dg_rand(id+8173u));
}
fn dg_store_section(index: u32, m: HM_Section, kind: u32) {
    DG_LocksOut[index]=vec4f(m.p,f32(kind));
    DG_LocksOut[index+1u]=vec4f(m.u,m.ab.x);
    DG_LocksOut[index+2u]=vec4f(m.v,m.ab.y);
}
fn dg_section(index: u32) -> HM_Section {
    let a = DG_Locks[index+1u];
    let b = DG_Locks[index+2u];
    return HM_Section(DG_Locks[index].xyz,a.xyz,b.xyz,vec2f(a.w,b.w));
}

@compute @workgroup_size(16)
fn dg_bake_locks(@builtin(global_invocation_id) gid: vec3u) {
    let id = gid.x;
    let c = dg_cfg();
    var g = dg_guide(u32(c.cam.w),id);
    var bind = vec4u(0);
    DG_BindsOut[HM_COUNT+id]=vec4u(0);
    switch g.kind {
        case HM_JAW: {
            let jaw = dg_bind_jaw(g);
            DG_BindsOut[HM_COUNT+id]=vec4u(select(DG_JAW_BAD,DG_JAW_OK,jaw.valid),
                                            u32(round(1000.*jaw.error_mm)),0,0);
            if !jaw.valid {
                // Zero is a real neck vertex. Invalidate both complete
                // sweeps, including the child and all escape origins.
                DG_BindsOut[id]=vec4u(0);
                for (var i=0u; i<2u*HM_ROWS; i+=3u) {
                    dg_store_section(id*2u*HM_ROWS+i,HM_Section(),HM_DISABLED);
                }
                return;
            }
            bind=jaw.triangle;
            g.root=dg_interp(bind.xyz,dg_bary(bind.w),2);
        }
        case HM_DRAPE, HM_TAIL, HM_BUN: {
            // Authored free roots can float up to 19 mm behind the
            // fitted skull. Bury the origin before transporting frames.
            let p = hm_path(g,0.).center;
            let d = normalize((p-c.ellip_ctr_bx.xyz-DG_SKULL_OFFSET)/DG_SKULL_AXES);
            g.root=dg_on_skull(d,-1.6,c)[0]-p;
        }
        default: {}
    }
    DG_BindsOut[id]=bind;
    var point = dg_lock_point(g,0.,c);
    var last = point.center;
    var axis = vec3f(0,1,0);
    var width = vec3f(1,0,0);
    for (var j=0u; j<=HM_STEPS; j++) {
        let t = f32(j)/f32(HM_STEPS);
        let next = dg_lock_point(g,f32(min(j+1u,HM_STEPS))/f32(HM_STEPS),c);
        let tangent = fiber::safely(next.center-last,axis);
        let across = cross(point.outward,tangent);
        if j==0u {
            width=dg_tangent(tangent,across);
        } else {
            width=hm_transport(width,axis,tangent);
            // A pinned section relaxes toward the skull without resetting
            // the frame or flipping sign near a stationary tangent.
            if g.kind==HM_CROWN || g.kind==HM_NAPE || g.kind==HM_TEMPLE {
                width=normalize(width+.16*sign(dot(width,across))*across);
            }
        }
        let thick = cross(tangent,width);
        let u = width*cos(point.twist)+thick*sin(point.twist);
        let m = HM_Section(point.center,u,cross(tangent,u),point.radii);
        let offset = id*2u*HM_ROWS+3u*j;
        dg_store_section(offset,m,g.kind);
        dg_store_section(offset+HM_ROWS,hm_child(g,m,point.outward,t,dg_child_end(id,g.kind)),g.kind);
        last=point.center;
        point=next;
        axis=tangent;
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
    let d = p-c.ellip_ctr_bx.xyz;
    let sweep = smoothstep(-66.,-9.,-d.z);
    let quiff = select(0.,16.*sweep,c.cam.w==0.);
    let center = r.part*(1.-.62*sweep)+quiff+1.35*sin(.11*d.z)+.62*cos(.31*d.z);
    return (1.-smoothstep(.48,3.45,abs(d.x-center)))*smoothstep(-35.,25.,d.z)*c.misc.w;
}
@compute @workgroup_size(128)
fn dg_clear_density(@builtin(global_invocation_id) gid: vec3u) {
    if gid.x<arrayLength(&DG_DensityOut) { atomicStore(&DG_DensityOut[gid.x],0u); }
}
@compute @workgroup_size(64)
fn dg_deposit(@builtin(global_invocation_id) gid: vec3u) {
    if gid.x>=(arrayLength(&DG_StrandMeta)>>1u) { return; }
    let c = dg_cfg();
    let s = min(u32(max(c.cam.w, 0.)), 4u);
    if gid.x<HM_COUNT {
        let status = DG_LockBinds[HM_COUNT+gid.x];
        if status.x==DG_JAW_OK || status.x==DG_JAW_BAD {
            atomicAdd(&DG_DensityOut[dg_counter(status.x)],1u);
            atomicMax(&DG_DensityOut[dg_counter(DG_JAW_ERROR)],status.y);
        }
    }
    if gid.x<8u {
        let f = dg_family(s,gid.x);
        if f.count!=0u {
            let stats = dg_counter(DG_FAMILY_BASE+4u*f.kind);
            let dist = dg_distribution(c,gid.x,f.kind,f.count);
            atomicStore(&DG_DensityOut[stats],dist.z);
            atomicStore(&DG_DensityOut[stats+4u],f.count);
        }
    }
    let h = DG_StrandMeta[gid.x*2u+1u];
    let count = h.y&255u;
    if count==0u { return; }
    let k = (h.y>>8u)&255u;
    let stats = dg_counter(DG_FAMILY_BASE+4u*k);
    if count<2u || count>16u {
        atomicAdd(&DG_DensityOut[stats+8u],1u);
        return;
    }
    let r = dg_recipe(s);
    let chart = vec2u(dg_uv(h.z)*1023.99);
    let detail = k==DG_BROW;
    let beard = k==DG_BEARD || k==DG_STUBBLE || k==DG_MOUSTACHE;
    let p0 = DG_StrandCPs[2u*h.x+1u].xyz;
    let part = dg_part(p0,c,r);
    let ch = select(select(0u,1u,beard),2u,detail);
    // Sparse stubble contributes pits without the optical mass of a curl.
    let emergence = saturate(fiber::unpack_half2(h.w).y/.75);
    let weight = select(1.,.30,k==DG_BABY || k==DG_STUBBLE)*select(1.-part,emergence,beard);
    atomicAdd(&DG_DensityOut[4u*(chart.y*1024u+chart.x)+ch],u32(round(256.*weight)));
    atomicAdd(&DG_DensityOut[DG_ROOT_COUNT],1u);
    atomicAdd(&DG_DensityOut[stats+12u],1u);
    // Deposit directional shaft density for EVERY active family including
    // eyebrows, stubble, beard, fade, and complementary scalp fibers so
    // directional shadows and self-occlusion conserve tau_total = tau_bulk + tau_fiber.
    let grid = c.vol_scale_ao.xyz;
    var vol_w = 1.;
    if k==DG_SCALP {
        vol_w = select(select(.45,.75,r.pigment.z>.8),.65,r.coils);
    }
    let scale = 4096.*vol_w*grid.x*grid.y*grid.z/c.vol_min_sig.w;
    var a = p0;
    var radius = DG_StrandCPs[2u*h.x].w;
    for (var j=1u; j<count; j++) {
        let cp = 2u*(h.x+j);
        let b = DG_StrandCPs[cp+1u].xyz;
        let next = DG_StrandCPs[cp].w;
        let area = (radius+next)*distance(a,b);
        let sub = clamp(u32(ceil(length((b-a)*grid))),1u,6u);
        let sub_area = area/f32(sub);
        for (var m=0u; m<sub; m++) {
            let mid = mix(a,b,(f32(m)+.5)/f32(sub));
            let q = (mid-c.vol_min_sig.xyz)*grid-.5;
            let f = fract(q);
            let base = vec3i(floor(q));
            for (var k0=0u; k0<8u; k0++) {
                let corner = vec3u(k0,k0>>1u,k0>>2u)&vec3u(1);
                let cell = base+vec3i(corner);
                let w = select(1.-f,f,corner!=vec3u(0));
                let mass = u32(round(sub_area*scale*w.x*w.y*w.z));
                if mass>0u && dg_inside(cell) {
                    atomicAdd(&DG_DensityOut[DG_ROOT_WORDS+dg_voxel(vec3u(cell))],mass);
                }
            }
        }
        a=b;
        radius=next;
    }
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
    let r = dg_recipe(min(u32(max(DG_GroomCfg[0].w, 0.)), 4u));
    let masks = vec3f(1)-exp(-sum*vec3f(.34,.22,.33));
    let tau = .90*r.mass.x*masks.x+.30*masks.y+.12*masks.z;
    textureStore(DG_RootOut,p,vec4f(tau,masks.x,masks.y+.4*masks.z,pit));
}
// One group per swept interval. Clip a voxel's longitudinal footprint
// against the interval, so even a long fall crosses every intervening
// cell. The two fractional end slabs sum to one along a straight guide.
@compute @workgroup_size(64)
fn dg_deposit_locks(@builtin(workgroup_id) group: vec3u, @builtin(local_invocation_index) lane: u32) {
    let index = group.x/HM_STEPS*HM_ROWS+3u*(group.x%HM_STEPS);
    let kind = u32(DG_Locks[index].w);
    // Suppress Fair chin shell deposition: s0 chin extinction comes solely
    // from dense gradual individual beard and stubble fibers in dg_deposit.
    if kind==HM_DISABLED || (kind==HM_JAW && DG_GroomCfg[0].w==0.) { return; }
    let a = dg_section(index);
    let b = dg_section(index+3u);
    if a.ab.x+b.ab.x<=0. { return; }
    let axis = b.p-a.p;
    let len = length(axis);
    if len<.001 { return; }
    let tangent = axis/len;
    let origin = DG_GroomCfg[11].xyz;
    let grid = DG_GroomCfg[12].xyz;
    let cell = 1./grid;
    let half_step = .5*length(tangent*cell);
    let r = max(max(a.ab.x,b.ab.x),max(a.ab.y,b.ab.y));
    let pad = vec3f(r+half_step)+cell;
    let lo = max(vec3i(0),vec3i(floor((min(a.p,b.p)-pad-origin)*grid)));
    let hi = min(vec3i(DG_VOL_SIZE),vec3i(ceil((max(a.p,b.p)+pad-origin)*grid)));
    if any(hi<=lo) { return; }
    let size = vec3u(hi-lo);
    var active_mass = false;
    for (var i=lane; i<size.x*size.y*size.z; i+=64u) {
        let q = vec3u(lo)+vec3u(i%size.x,(i/size.x)%size.y,i/(size.x*size.y));
        let delta = origin+(vec3f(q)+.5)*cell-a.p;
        let s = dot(delta,tangent);
        let slab = min(len,s+half_step)-max(0.,s-half_step);
        if slab<=0. { continue; }
        let f = saturate(s/len);
        let ab = mix(a.ab,b.ab,f);
        let u = dg_tangent(tangent,mix(a.u,b.u,f));
        let v = cross(tangent,u);
        // Widen sub-voxel sections but conserve their integrated mass.
        let radii = sqrt(ab*ab+.18*vec2f(dot(u*cell,u*cell),dot(v*cell,v*cell)));
        let uv = vec2f(dot(delta,u),dot(delta,v))/radii;
        let profile = max(0.,1.-dot(uv,uv));
        let area = ab.x*ab.y/(radii.x*radii.y);
        let rho = area*profile*profile*slab/(2.*half_step);
        let mass = u32(round(4096.*rho));
        if mass!=0u {
            atomicAdd(&DG_DensityOut[DG_ROOT_WORDS+dg_voxel(q)],mass);
            active_mass=true;
        }
    }
    // One reserved counter per successful section would need a group
    // reduction. Count contributing lanes instead, independent of order.
    if active_mass { atomicAdd(&DG_DensityOut[DG_DEPOSIT_LANES],1u); }
}

// Eight by eight atlas of Z slices. Clamp within a slice before hardware
// filtering, especially at the boundaries of the shoulder volume.
fn dg_atlas(z: u32) -> vec2u { return vec2u(z%8u,z/8u)*DG_VOL_SIZE.xy; }
@compute @workgroup_size(4,4,4)
fn dg_bake_volume(@builtin(global_invocation_id) gid: vec3u) {
    let p = vec2i(dg_atlas(gid.z)+gid.xy);
    let rho = f32(DG_Density[DG_ROOT_WORDS+dg_voxel(gid)])/4096.;
    textureStore(DG_MediumOut,p,vec4f(min(rho,3.),0,0,0));
}
fn dg_sample_atlas(tex: texture_2d<f32>, voxel: vec3f) -> vec4f {
    let p = clamp(voxel,vec3f(.5),vec3f(DG_VOL_SIZE)-.5);
    let z = u32(p.z-.5);
    let inv = 1./vec2f(textureDimensions(tex));
    let a = vec2f(dg_atlas(z))+p.xy;
    let b = vec2f(dg_atlas(min(z+1u,DG_VOL_SIZE.z-1u)))+p.xy;
    return mix(textureSampleLevel(tex,DG_Filter,a*inv,0.),
               textureSampleLevel(tex,DG_Filter,b*inv,0.),fract(p.z-.5));
}
fn dg_medium(voxel: vec3f) -> f32 {
    if any(voxel<vec3f(0)) || any(voxel>=vec3f(DG_VOL_SIZE)) { return 0.; }
    return dg_sample_atlas(DG_Medium,voxel).x;
}
fn dg_transmit(q: vec3f, step_mm: vec3f, sigma: f32) -> f32 {
    // Inés quadrature over the first 14 mm, then the larger gaps between
    // overlapping locks. Integration is along LIGHT rays, never camera Z.
    var tau = 3.*(dg_medium(q+1.5*step_mm)+dg_medium(q+4.5*step_mm))
             +4.*(dg_medium(q+8.*step_mm)+dg_medium(q+12.*step_mm));
    for (var i=0u; i<6u; i++) {
        tau+=6.*dg_medium(q+(17.+6.*f32(i))*step_mm);
    }
    return exp(-sigma*tau);
}
// Integrate a broad key or narrow strip at bake time. The centre ray
// resolves contact. Four off-axis rays widen the penumbra with distance.
// Average transmission, since a clear part of the emitter still lights
// the skin even if another sample sees a completely opaque lock.
fn dg_penumbra(q: vec3f, l: vec3f, spread: vec2f, tr: f32, c: DG_Cfg) -> f32 {
    let u = dg_tangent(l,cross(vec3f(0,1,0),l));
    let v = cross(l,u);
    var sum = 0.;
    for (var i=0u; i<4u; i++) {
        let d = l+select(-spread.x,spread.x,(i&1u)!=0u)*u+select(-spread.y,spread.y,i>=2u)*v;
        let step_mm = normalize(d)*c.vol_scale_ao.xyz;
        let tau = 4.*dg_medium(q+2.*step_mm)+5.*dg_medium(q+6.5*step_mm)
                 +7.*dg_medium(q+12.5*step_mm)+9.*dg_medium(q+20.5*step_mm)
                 +11.*dg_medium(q+30.5*step_mm)+14.*dg_medium(q+43.*step_mm);
        sum+=exp(-c.vol_min_sig.w*tau);
    }
    return .32*tr+.17*sum;
}
@compute @workgroup_size(4,4,4)
fn dg_light_volume(@builtin(global_invocation_id) gid: vec3u) {
    let c = dg_cfg();
    let q = vec3f(gid)+.5;
    let p = c.vol_min_sig.xyz+q/c.vol_scale_ao.xyz;
    let key = c.key_dir_i.xyz;
    let rim = c.rim_dir_b.xyz;
    let tr = vec2f(dg_transmit(q,key*c.vol_scale_ao.xyz,c.vol_min_sig.w),
                   dg_transmit(q,rim*c.vol_scale_ao.xyz,c.vol_min_sig.w));
    let penumbra = vec2f(dg_penumbra(q,key,vec2f(.32,.48),tr.x,c),
                         dg_penumbra(q,rim,vec2f(.075,.31),tr.y,c));
    let rho = dg_medium(q);
    var ao = exp(-1.45*rho)*(.26+.74*sqrt(max(penumbra.x,penumbra.y)));
    if c.cam.w==2. && p.y<345. && p.z<35. {
        // A valley in the chestnut fall can be empty at its centre
        // but closed on two sides. Test opposing walls in the XZ plane,
        // so rotating the portrait cannot turn the valley into a bright rim.
        let x = vec3f(6.*c.vol_scale_ao.x,0,0);
        let z = vec3f(0,0,6.*c.vol_scale_ao.z);
        let walls = max(min(dg_medium(q-x),dg_medium(q+x)),min(dg_medium(q-z),dg_medium(q+z)));
        ao*=1.-.64*smoothstep(.018,.36,walls)*(1.-smoothstep(306.,345.,p.y))*(1.-smoothstep(0.,35.,p.z));
    }
    let local = vec2f(ao,1.-exp(-rho));
    // Skin already evaluates both head shadow maps. The hair atlas folds
    // them in here to avoid a seventh buffer in projection or extra PCF.
    DG_VolOut[dg_voxel(gid)]=pack4x8unorm(vec4f(penumbra,local));
    let head = vec2f(dg_head_visibility(DG_KeyZ,p,key),dg_head_visibility(DG_RimZ,p,rim));
    let direct = mix(tr,penumbra,select(.24,.58,c.cam.w==1.));
    textureStore(DG_ShadowOut,vec2i(dg_atlas(gid.z)+gid.xy),vec4f(direct*head,local));
}

const DG_CLEAR_LIGHT = vec4f(1,1,1,0);
fn dg_shadow_slice(q: vec3f, z: u32) -> vec4f {
    let base = vec2i(dg_atlas(z));
    return dg_bilinear(DG_HairShadow,vec2f(base)+q.xy,base+vec2i(DG_VOL_SIZE.xy)-1);
}
fn dg_lock_light(p: vec3f, c: DG_Cfg) -> vec4f {
    let voxel = (p-c.vol_min_sig.xyz)*c.vol_scale_ao.xyz;
    if any(voxel<vec3f(0)) || any(voxel>=vec3f(DG_VOL_SIZE)) { return DG_CLEAR_LIGHT; }
    let q = clamp(voxel-.5,vec3f(0),vec3f(DG_VOL_SIZE)-1.);
    return mix(dg_shadow_slice(q,u32(q.z)),dg_shadow_slice(q,min(u32(q.z)+1u,DG_VOL_SIZE.z-1u)),fract(q.z));
}

struct DG_RootSkinMod {
    direct_vis: f32, ambient_vis: f32, albedo_mul: vec3f, scalp_desat: f32, undercoat_mask: f32, light: vec2f,
}
fn dg_skin_root_couple_packed(root: vec4f, nl: f32, jacobian_j: f32, forward: f32) -> DG_RootSkinMod {
    let inv_j = 1./max(.25,jacobian_j);
    let tau = root.x*inv_j;
    let sd = smoothstep(.08,.92,root.y);
    let kok = (vec3f(1)-vec3f(.11,.10,.12)*sd)*(vec3f(1)-vec3f(.09,.075,.065)*root.z)*
        (1.-.22*root.w);
    let vis = exp(-tau*vec2f(1./max(.15,nl),1.55*.785));
    return DG_RootSkinMod(mix(forward,1.,vis.x),mix(forward,1.,vis.y),
        pow(max(kok,vec3f(.01)),vec3f(inv_j)),sd,saturate(sd+root.z),vec2f(1));
}
fn dg_root_map(uv: vec2f) -> vec4f {
    let size = vec2i(textureDimensions(DG_HairRootMap));
    let p = clamp(uv*vec2f(size)-.5,vec2f(0),vec2f(size-1));
    return dg_bilinear(DG_HairRootMap,p,size-1);
}
fn dg_skin_root_couple(uv: vec2f, nl: f32, jacobian_j: f32, forward: f32) -> DG_RootSkinMod {
    return dg_skin_root_couple_packed(dg_root_map(uv),nl,jacobian_j,forward);
}

// Eligibility is only for choosing follicles. An empty temple or part
// gets no pigment, yet still receives shadows from neighbouring locks.
fn dg_anatomical_roots(uv: vec2f, p: vec3f, mask: vec3f, nl: f32, c: DG_Cfg) -> DG_RootSkinMod {
    let eligible = 1.-smoothstep(.025,.52,max(mask.z,max(mask.x,mask.y)));
    let deposited = dg_root_map(uv)*eligible;
    let light = dg_scatter_curl_skin(p,c);
    // The volume owns directional extinction, so the UV map supplies
    // only short-range follicle occlusion, with a bounded grazing path.
    var roots = dg_skin_root_couple_packed(deposited*vec4f(.38,1,1,1),max(.42,nl),1.,.30);
    roots.light=mix(vec2f(1),light.xy,.92);
    roots.ambient_vis*=.58+.42*light.z;
    let contact = smoothstep(.018,.35,light.w);
    // Sparse fade roots sit between the coil shoulders. Keep their
    // contact even at the lower densities there. Bare skin stays clear.
    let fade = select(contact,smoothstep(.002,.11,light.w),c.cam.w==1.);
    roots.undercoat_mask=saturate(1.36*fade*deposited.y+.53*contact*deposited.z);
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
        let total = dot(np,vec4f(1));
        // Integrate the forward-scattering hemisphere (phi >= pi/2) for
        // backlit multi-scatter directional albedo instead of an ad-hoc mix.
        let wf = select(0.,select(1.,.5,j==32u || j==63u),j>=32u);
        sum+=vec2f(w*total,wf*total);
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
    // Interpolate smoothly across adjacent absorption slices to avoid banding.
    let slice = 15.*sqrt(saturate(sigma/8.));
    let s0 = i32(floor(slice));
    let s1 = min(15,s0+1);
    let row = select(0,32,grey);
    let local = saturate(vec2f(phi/DG_PI,abs(so)))*vec2f(63,31);
    let o0 = vec2i(s0*64,row);
    let o1 = vec2i(s1*64,row);
    return mix(dg_bilinear(DG_HairNpLut,vec2f(o0)+local,o0+vec2i(63,31)),
               dg_bilinear(DG_HairNpLut,vec2f(o1)+local,o1+vec2i(63,31)),fract(slice));
}
fn dg_longitudinal(theta: f32, beta_m: f32, extra_var: f32) -> vec4f {
    let bm = saturate(beta_m);
    let bm2 = bm*bm;
    let bm4 = bm2*bm2;
    let bm20 = bm4*bm4*bm4*bm4*bm4;
    let v_base = max(pow(.726*bm+.812*bm2+3.7*bm20,2.),1e-4);
    let v = v_base*vec4f(1.,.25,4.,4.)+vec4f(extra_var);
    let d = theta+DG_ALPHA_CUTICLE*vec4f(2,-1,-4,0);
    return exp(-.5*d*d/v)*inverseSqrt(2.*DG_PI*v);
}
fn dg_head_visibility(map_z: texture_depth_2d, p: vec3f, l: vec3f) -> f32 {
    let right = dg_tangent(l,cross(vec3f(0,1,0),l));
    let d = p-vec3f(0,268,66);
    let uv = .5+vec2f(dot(d,right),-dot(d,cross(l,right)))/480.;
    if any(uv<vec2f(0)) || any(uv>=vec2f(1)) { return 1.; }
    let z = textureLoad(map_z,vec2i(uv*vec2f(textureDimensions(map_z))),0);
    return smoothstep(-2.8,.8,(z-.5)*520.+dot(l,d)+.75);
}

// Restrained lateral studio side-bounce matching portrait contrast (~0.13)
// rather than an unshadowed frontal fill card that flattens hair shadows.
fn dg_fill_dir(key: vec3f) -> vec3f {
    let side = select(1.,-1.,key.x>0.);
    return normalize(vec3f(side*.96,.22,.16));
}

// Restrained side-fill and warm shoulder bounce attenuated by real volume AO.
fn dg_fill_bounce(n: vec3f, fill: vec3f, c: DG_Cfg) -> vec3f {
    let power = c.key_dir_i.w*dot(c.key_col_sp.rgb,DG_LUMA);
    let card = .13*saturate(.20+.80*dot(n,fill));
    let bounce = c.sky_bounce.w*saturate(.50-.50*n.y)*vec3f(.085,.052,.032);
    return power*(vec3f(card)+bounce);
}

// Shared economical R + TRT + backlit TT hair lobe (Humanoit / Chiang consistent)
// for wisps, coils, and lashes so every hair layer responds coherently to rim light.
fn dg_dual_lobe(tangent: vec3f, n: vec3f, v: vec3f, l: vec3f,
                tint: vec3f, rough: f32, variance: f32, grey: f32) -> vec3f {
    let sv = clamp(dot(tangent,v),-.999,.999);
    let sl = clamp(dot(tangent,l),-.999,.999);
    let cv = sqrt(max(1e-4,1.-sv*sv));
    let cl = sqrt(max(1e-4,1.-sl*sl));
    let h = .5*(sv+sl);
    let w = .084+.248*rough+sqrt(max(0.,variance));
    let q = saturate(.5+.5*(dot(v,l)-sv*sl)/max(.08,cv*cl));
    let hr = (h-.053)/w;
    let r_lobe = (.009/w)*exp2(-hr*hr)*mix(1.,.65,grey);
    let ht = (h+.114)/(w+.088);
    let trt_lobe = (.059/(w+.17))*exp2(-ht*ht);
    let htt = h/(w+.12);
    let tt_lobe = (.083+.42*exp2(-htt*htt))*(1.-q)*(1.-q);
    let c_pig = max(tint,vec3f(1e-4));
    let tt_col = pow(c_pig,vec3f(.45+.39*(1.-cl)));
    let grazing = .18+.82*(1.-abs(dot(n,v)));
    let reach = saturate(.5+.5*dot(n,l));
    let front = (vec3f(1.,.96,.90)*r_lobe+sqrt(c_pig)*trt_lobe)*(.21+.79*q)*(.19+.81*reach);
    let back = tt_col*tt_lobe*grazing;
    return cl*(front+back);
}

fn dg_tinted_fiber(p: vec3f, n: vec3f, tangent: vec3f, view: vec3f, sigma: vec3f,
                   grey: bool, density: f32, beta: vec2f, variance: f32, c: DG_Cfg,
                   tint: vec3f) -> vec3f {
    let so = clamp(dot(tangent,view),-.99987,.99987);
    let v = dg_tangent(tangent,view);
    let bank = select(0,16,grey);
    let tr_light = dg_lock_light(p,c);
    let sky = tr_light.z*exp(-1.55*.785*density);
    let fill = dg_fill_bounce(n,dg_fill_dir(c.key_dir_i.xyz),c);
    let ambient = c.sky_bounce.rgb+fill;
    let indirect = ambient*(.12+.88*sky);
    let head_key = dg_head_visibility(DG_KeyZ,p,c.key_dir_i.xyz);
    let key_base = c.key_col_sp.rgb*c.key_dir_i.w;
    let rim_base = c.rim_col_fl.rgb*c.rim_dir_b.w;
    let wrap = saturate(.5+.5*dot(n,c.key_dir_i.xyz));
    var light = tint*(indirect+.22*wrap*key_base*min(tr_light.x,head_key));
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
        let e = select(key_base,rim_base,k==1u);
        let t_bulk = clamp(select(tr_light.x,tr_light.y,k==1u),0.,1.);
        // Apply head visibility once and gate bulk multi-scatter when skull
        // occlusion drives transmission to zero.
        let bulk_gate = select(head_key*smoothstep(.002,.05,t_bulk),smoothstep(.002,.05,t_bulk),k==1u);
        let tau_bulk = select(0.,min(6.,-log(max(t_bulk,1e-4))),bulk_gate>0.);
        let si = clamp(dot(tangent,l),-.99987,.99987);
        let ci = sqrt(1.-si*si);
        // Symmetric denominator preserves backlit TT transmission when dot(n,l)<0.
        let tau_fiber = density*ci/max(.35,abs(dot(n,l))+.20);
        let tau_total = tau_bulk+tau_fiber;
        let tr_total = bulk_gate*exp(-tau_total);
        let phi = acos(clamp(dot(v,dg_tangent(tangent,l)),-1.,1.));
        let theta = asin(so)+asin(si);
        let extra = variance+c.key_col_sp.w;
        let m1 = dg_longitudinal(theta,beta.x,extra);
        let m2 = dg_longitudinal(theta,beta.x,extra+(.1+tau_total)*.14);
        for (var j=0u; j<3u; j++) {
            let alb = album[j];
            let np = dg_np(phi,so,sigma[j],grey);
            let broad = mix(np,vec4f(alb.x/(8.*DG_PI)),saturate(1.6*(beta.y-.26)));
            let scatter = pow(clamp(alb.y,.001,.98),tau_total);
            light[j]+=e[j]*ci*(tr_total*dot(m1,broad)+bulk_gate*(1.-exp(-tau_total))*scatter*dot(m2,broad));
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
fn dg_pose_cp(first: u32, j: u32, root: vec3f, basis: mat3x3f, n: vec3f) -> vec4f {
    let cp = DG_StrandCPs[2u*(first+j)];
    var d = basis*cp.xyz;
    if j<=1u {
        let lift = cp.w+.035;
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
    if DG_GroomCfg[15].y!=0. || id>=(arrayLength(&DG_StrandMeta)>>1u) { return; }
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
    let r = dg_recipe(u32(max(c.cam.w, 0.)));
    let bind = DG_StrandMeta[2u*id];
    let weights = dg_bary(bind.w);
    let root = dg_interp(bind.xyz,weights,0);
    let basis = dg_attach(bind.xyz,0);
    let n = fiber::safely(dg_interp(bind.xyz,weights,1),basis[2]);
    let j_area = dg_stretch(bind.xyz);
    let detail = kind==DG_BROW;
    let grey_d = fiber::unpack_half2(h.w);
    let seed = dg_rand(id);
    let fuzz = kind==DG_BABY && DG_StrandCPs[h.x*2u].w<.012;
    let sid = id | select(0u,DG_DETAIL_BIT,detail) | select(0u,DG_TUY_BIT,fuzz);
    let sigma = dg_sigma_a(r.pigment.x,r.pigment.y)*mix(1.,.12,grey_d.x);
    var cp = dg_pose_cp(h.x,0u,root,basis,n);
    var last = cp;
    var prev_px = vec4f(0);
    var prev_color = vec3f(0);
    for (var j=0u; j<count; j++) {
        let next_i = min(j+1u,count-1u);
        let next = dg_pose_cp(h.x,next_i,root,basis,n);
        let tangent = fiber::safely(next.xyz-last.xyz,n);
        let t = DG_StrandCPs[(h.x+j)*2u+1u].w;
        let px = dg_screen(cam,cp);
        let view = plens_view_dir(cam,cp.xyz);
        let var_angle = fiber::curvature_var(fiber::safely(cp.xyz-last.xyz,tangent),tangent,
            fiber::safely(next.xyz-cp.xyz,tangent),.05*distance(last.xyz,next.xyz),view,c.key_dir_i.xyz,
            .1*cp.w/max(px.w,1e-6),DG_SIGMA_PX);
        let tint = dg_tint(r,.35,grey_d.x);
        let root_light = dg_tinted_fiber(cp.xyz,n,tangent,view,sigma,grey_d.x>.5,
            .21*grey_d.y/max(j_area,.25),r.beta,var_angle,c,tint*.55);
        let guard = select(.68,.54,r.has_tusks);
        let lift = select(mix(.78,1.,smoothstep(0.,.30,t)),mix(guard,1.,smoothstep(.05,.87,t)),kind==DG_BEARD);
        let light = root_light*select(select(1.,lift,kind==DG_BEARD || kind==DG_SCALP),.88,detail);
        let rgb = light*mix(vec3f(1),dg_tutam_shade(h.y>>16u,t,seed,c.tutam_a,c.tutam_b,c.tutam_warm_vy.rgb),.45);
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
    let c = dg_cfg();
    let r = dg_recipe(u32(max(c.cam.w, 0.)));
    let dist = dg_distribution(c,8u,8u,DG_VELLUS_MAX_TRIS);
    if i>=dist.y { return; }
    var face: u32;
    if dist.x!=0u { face=DG_Mass[dist.x+i]; }
    else { face=dg_face_at(8u,u32((f32(i)+.5)*f32(dist.z)/f32(dist.y))); }
    let corner = dg_patch(c,face);
    if corner==0u || DG_HeadTopo[corner].w!=0u { return; }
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
    let density = select(r.mass.y*(1.-c.tutam_warm_vy.w*z.moustache),460.,ear);
    let len = select(mix(.7,2.65,saturate(abs(q.x)))*(1.-.48*z.moustache),2.3,ear);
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
fn dg_fuzz_patch(i: u32, tri: vec4u, cam: PLENS_Camera, c: DG_Cfg) -> DG_FuzzPatch {
    let a = dg_vertex(tri.x,0);
    let b = dg_vertex(tri.y,0);
    let d = dg_vertex(tri.z,0);
    let p = (a+b+d)/3.;
    let n = fiber::safely(dg_interp(tri.xyz,vec3f(1./3.),1),vec3f(0));
    let nv = dot(n,plens_view_dir(cam,p));
    let mm = cam.pixel_scale_at_1mm*dot(p-cam.eye_mm,cam.forward);
    // Keep backlit grazing cheek/jaw/ear peach-fuzz alive at portrait scale.
    let rim = (1.-smoothstep(.07,.16,nv))*dg_gecis(mm,.20,.54);
    let pay = c.misc.z*max(dg_gecis(mm,.05,.12),rim);
    let xy = dg_screen(cam,vec4f(p,0)).xy;
    if nv< -.05 || pay<=0. || any(xy<vec2f(-60)) || any(xy>vec2f(frame.size.xy)+60.) {
        return DG_FuzzPatch(0u,0.,1.);
    }
    let density = unpack4x8unorm(tri.w).z*500.;
    // Compensate tier-1 triangle subsampling (16k of ~45k triangles).
    let tier_comp = select(1.,1.85,c.rim_glow_tier.w>.5);
    let expected = .005*length(cross(b-a,d-a))*density*tier_comp;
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
    let z = dg_zones(dg_interp(ids,bary,2),dg_interp(ids,bary,3),c,dg_recipe(u32(max(c.cam.w, 0.))));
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
        let f = dg_fuzz_patch(i,tri,dg_camera(c),c);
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
        let cap = u32(dg_recipe(u32(max(DG_GroomCfg[0].w, 0.))).mass.z);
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
        let rgb = l*dg_recipe(u32(max(c.cam.w, 0.))).fuzz*select(1.,.42,ear);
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
    let f = dg_fuzz_patch(i,tri,cam,c);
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

// Tiled path. Solid slots are dense from zero, live vellus starts at 65536.
// Translate the logical stream in both binning and the overflow slow path.
const DG_TILE_SIZE = 8u;
const DG_CACHE_SIZE = 64u;
const DG_REPLAY_CACHE_SIZE = 32u;
const DG_PAD_EXTRA = 1.456;
const DG_TAU_Q_SCALE = 32768.;
const DG_RAD_Q_SCALE = 4096.;
const DG_TZ_REL_SCALE = 65536.;
const DG_TLZ_REL_SCALE = 32768.;
fn dg_visible_depth(q: vec2i) -> f32 {
    return min(textureLoad(DG_Z,q,0),textureLoad(DG_LockZ,q,0));
}
// z = A - B/d. Convert a 0.16 mm contact allowance to NDC before
// comparing either surface. A fixed epsilon leaks through distant locks.
fn dg_depth_bias(z: f32) -> f32 {
    let a = PLENS_FAR_MM/(PLENS_FAR_MM-PLENS_NEAR_MM);
    let x = a-z;
    return .16*x*x/(a*PLENS_NEAR_MM+.16*x);
}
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
    if lane>=DG_BIN_HEADER { return; }
    var value = 0u;
    if DG_GroomCfg[15].y>=0. {
        if lane==5u {
            // Count all missing slots, including recipes larger than the
            // metadata dispatch, failed binds and incompatible coil ranges.
            let s_cfg = min(u32(max(DG_GroomCfg[0].w, 0.)), 4u);
            var requested = 0u;
            for (var k=0u; k<8u; k++) { requested+=dg_family(s_cfg,k).count; }
            value=requested-min(requested,DG_Density[DG_ROOT_COUNT]);
        }
        if lane==8u { value=DG_Density[DG_ROOT_COUNT]; }
        if lane==9u { value=DG_Density[DG_DEPOSIT_LANES]; }
        if lane>=DG_JAW_OK { value=DG_Density[dg_counter(lane)]; }
        if lane==13u { value=dg_failures(min(u32(max(DG_GroomCfg[0].w, 0.)), 4u)); }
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
                far_z = max(far_z,dg_visible_depth(vec2i(q)));
            }
            atomicStore(&DG_BinMeta[DG_BIN_HEADER+arrayLength(&DG_TileCounts)+gid.x],bitcast<u32>(far_z));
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
    let depths = DG_BIN_HEADER+(arrayLength(&DG_MetaIn)-DG_BIN_HEADER)/2u;
    let far_z = bitcast<f32>(DG_MetaIn[depths+tile]);
    // An empty bound cannot prove occlusion. Raster still tests pixel Z.
    if far_z>0. && b.near_z>=far_z+dg_depth_bias(far_z) { return false; }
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
    if sm.x <= 1e-4 || sm.w >= face_z + dg_depth_bias(face_z) { return miss; }
    let delta = center - line.xy;
    let d_line = abs(delta.x * line.w - delta.y * line.z);
    if d_line >= sm.z { return miss; }
    let s_px = dot(delta, line.zw);
    if s_px < -DG_PAD_EXTRA || s_px > sm.x + DG_PAD_EXTRA { return miss; }

    let t = clamp(s_px * sm.y, 0.0, 1.0);
    let z = zw.x + zw.y * t;
    if z >= face_z + dg_depth_bias(face_z) { return miss; }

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
        if lane == 0u { atomicStore(&DG_BinMeta[DG_BIN_HEADER+tile], 0u); }
        if valid { textureStore(DG_HairResolved, vec2i(gid.xy), vec4f(0.0)); }
        return;
    }

    let center = vec2f(gid.xy) + 0.5;
    let origin = vec2f(wg.xy * DG_TILE_SIZE);
    var face_z = 1.0;
    if valid { face_z = dg_visible_depth(vec2i(gid.xy)); }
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
    let z_limit = stream.z + dg_depth_bias(stream.z);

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
        atomicStore(&DG_BinMeta[DG_BIN_HEADER+tile], flag);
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
    if DG_MetaIn[DG_BIN_HEADER+tile] == 0u { return; }

    let start = DG_OffsetsIn[tile];
    let end = DG_OffsetsIn[tile + 1u];
    let valid = all(gid.xy < frame.size.xy);
    let center = vec2f(gid.xy) + 0.5;
    let origin = vec2f(wg.xy * DG_TILE_SIZE);
    var face_z = 1.0;
    if valid { face_z = dg_visible_depth(vec2i(gid.xy)); }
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
    let z_limit = stream.z + dg_depth_bias(stream.z);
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


// Packed light for skin. No second alpha raymarch through the mass: the
// depth-tested shell already owns camera coverage, including on curls.
fn dg_vol_slice(q: vec3u, f: vec2f) -> vec4f {
    let i = dg_voxel(q);
    let w = DG_VOL_SIZE.x;
    let a = mix(unpack4x8unorm(DG_HairVol[i]),unpack4x8unorm(DG_HairVol[i+1u]),f.x);
    let b = mix(unpack4x8unorm(DG_HairVol[i+w]),unpack4x8unorm(DG_HairVol[i+w+1u]),f.x);
    return mix(a,b,f.y);
}
fn dg_scatter_curl_skin(p: vec3f, c: DG_Cfg) -> vec4f {
    let voxel = (p-c.vol_min_sig.xyz)*c.vol_scale_ao.xyz-.5;
    if any(voxel<vec3f(0)) || any(voxel>=vec3f(DG_VOL_SIZE)-1.) { return DG_CLEAR_LIGHT; }
    let q = vec3u(voxel);
    let f = fract(voxel);
    return mix(dg_vol_slice(q,f.xy),dg_vol_slice(q+vec3u(0,0,1),f.xy),f.z);
}

fn dg_skin_undercoat(skin: vec3f, p: vec3f, roots: DG_RootSkinMod, c: DG_Cfg) -> vec3f {
    let r = dg_recipe(u32(max(c.cam.w, 0.)));
    let coat = r.coat*(.09*roots.ambient_vis+.31*roots.light.x+.19*roots.light.y);
    // Cut anterior hairline spray-paint halo on non-coiled hairlines and open
    // the broken silver part on s4 so connected scalp skin stays visible.
    let front_line = smoothstep(320.,360.,p.y)*smoothstep(75.,112.,p.z);
    let part_open = select(0.,dg_part(p,c,r),r.pigment.z>.8);
    let mask = roots.undercoat_mask*select(1.-.60*front_line,1.,r.coils)*(1.-.82*part_open);
    return mix(skin,coat,select(.34,.42,r.coils)*mask);
}

// Thirteen posed CPs with half2(radius, packed 4-bit key/rim + 3-bit ao), then
// root normal and (kind, tutamKod), then root translation and silver fraction.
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
    let detail = k==DG_BROW;
    let spring = vec3f(c.ellip_ctr_bx.w,c.ellip_inv_by.w,c.misc.x);
    let bend = (spring-n*min(0.,dot(n,spring)))*select(.64+.55*dg_rand(id),0.,detail);
    for (var j=0u; j<=DG_COIL_SEGS; j++) {
        let cp = dg_pose_cp(info.x,j,root,basis,n);
        let rest = DG_StrandCPs[2u*(info.x+j)+1u];
        let offset = rest.w*rest.w*bend;
        let tr = dg_lock_light(rest.xyz+offset,c);
        // Pack 4-bit key, 4-bit rim, 3-bit volume AO into exact FP16 integer 0..2047.
        let light = dot(round(saturate(tr.xyz)*vec3f(15.,15.,7.)),vec3f(1.,16.,256.));
        let packed = fiber::pack_half2(vec2f(cp.w,light));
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
// The mass gets hardware depth. Only the visible surface needs internal
// fibers. The K-buffer and ribbon accumulator carry no interior geometry.
struct DG_Surface {
    @builtin(position) clip: vec4f,
    @location(0) rest: vec3f,
    @location(1) normal: vec3f,
    @location(2) tangent: vec3f,
    @location(3) view: vec3f,
    @location(4) uv_span: vec4f,
    @location(5) @interpolate(flat) id_kind: vec2u,
}

struct DG_JawFrame {
    root0: vec3f,
    root1: vec3f,
    rot: mat3x3f,
}
fn dg_jaw_frame(id: u32, kind: u32) -> DG_JawFrame {
    let eye = mat3x3f(vec3f(1,0,0),vec3f(0,1,0),vec3f(0,0,1));
    if kind!=HM_JAW { return DG_JawFrame(vec3f(0),vec3f(0),eye); }
    let b = DG_LockBinds[id];
    let w = dg_bary(b.w);
    let root0 = dg_interp(b.xyz,w,2);
    let root1 = dg_interp(b.xyz,w,0);
    // Rigid triangle-frame rotation matching individual strand attachments:
    // P' = P_root' + B_posed * B_rest^T * (P - P_root).
    let rot = dg_attach(b.xyz,0)*transpose(dg_attach(b.xyz,2));
    return DG_JawFrame(root0,root1,rot);
}
fn dg_jaw_delta(id: u32, kind: u32, p: vec3f) -> vec3f {
    let jf = dg_jaw_frame(id,kind);
    return jf.root1+jf.rot*(p-jf.root0)-p;
}
fn dg_jaw_pose(jf: DG_JawFrame, p: vec3f) -> vec3f {
    return jf.root1+jf.rot*(p-jf.root0);
}
fn dg_ring(index: u32) -> vec2f {
    // Literal seam closure matters for depth at the macro camera.
    return array<vec2f,8>(vec2f(1,0),vec2f(.70710678,.70710678),vec2f(0,1),
        vec2f(-.70710678,.70710678),vec2f(-1,0),vec2f(-.70710678,-.70710678),
        vec2f(0,-1),vec2f(.70710678,-.70710678))[index%HM_RING];
}
// Differentiate the same material rail on adjacent rings. The centreline
// alone misses twist, flattening and the roll of a fork. Limit the lateral
// slope at tight inside bends so a folded rail cannot flip the highlight.
fn dg_lock_axis(index: u32, j: u32, m: HM_Section, h: vec2f) -> vec3f {
    let a = dg_section(index-min(j,1u)*3u);
    let b = dg_section(index+min(HM_STEPS-j,1u)*3u);
    let axis = fiber::safely(b.p-a.p,cross(m.u,m.v));
    let rail = h.x*(b.u*b.ab.x-a.u*a.ab.x)+h.y*(b.v*b.ab.y-a.v*a.ab.y);
    let lateral = rail-axis*dot(axis,rail);
    let slope = lateral*inverseSqrt(max(.01,dot(b.p-a.p,b.p-a.p)+3.*dot(lateral,lateral)));
    return normalize(axis+slope);
}
@vertex
fn dg_lock_vs(@builtin(vertex_index) vertex: u32) -> DG_Surface {
    let panel = vertex/6u;
    let tube = panel/(HM_RING*HM_STEPS);
    let corner = vertex%6u;
    let side = panel%HM_RING+select(0u,1u,corner==1u || corner==3u || corner==4u);
    let j = (panel/HM_RING)%HM_STEPS+dg_corner(corner);
    let index = tube*HM_ROWS+3u*j;
    let m = dg_section(index);
    let kind = u32(DG_Locks[index].w);
    let end = select(1.,dg_child_end(tube/2u,kind),tube%2u!=0u);
    // Suppress broad Fair chin shell patches entirely while retaining bound
    // jaw guides; dense gradual individual beard/stubble strands own s0 chin.
    if kind==HM_DISABLED || (kind==HM_JAW && DG_GroomCfg[0].w==0.) || f32(j-dg_corner(corner))>=end*f32(HM_STEPS) {
        var culled: DG_Surface;
        culled.clip=vec4f(2,2,1,1);
        return culled;
    }
    let h = dg_ring(side);
    let rest = m.p+m.u*(h.x*m.ab.x)+m.v*(h.y*m.ab.y);
    let jf = dg_jaw_frame(tube/2u,kind);
    let p = dg_jaw_pose(jf,rest);
    let cam = dg_camera(dg_cfg());
    let t_rest = dg_lock_axis(index,j,m,h);
    let radial = m.u*(h.x*max(.03,m.ab.y))+m.v*(h.y*max(.03,m.ab.x));
    let n_rest = normalize(radial-t_rest*dot(radial,t_rest));
    let tangent = normalize(jf.rot*t_rest);
    let n = normalize(jf.rot*n_rest);
    let clip = plens_project_clip(cam,p);
    let span = vec4f(f32(side)/f32(HM_RING),f32(j)/(end*f32(HM_STEPS)),
                     2.*DG_PI*length(m.ab*h.yx),clip.w*cam.pixel_scale_at_1mm);
    return DG_Surface(clip,rest,n,tangent,cam.eye_mm-p,span,vec2u(tube,kind));
}

fn dg_lock_tint(r: DG_Recipe, kind: u32, seed: f32, flute: f32, root: f32) -> vec3f {
    let warrior = r.has_tusks && kind==HM_JAW;
    let silver = select(r.pigment.z,.26,warrior);
    let hue = select(vec3f(1),vec3f(1.27,1.18,1.11),r.coils);
    let base = mix(r.root,r.tip,.10+.24*seed+.17*root)*hue;
    let ash = select(vec3f(.29,.27,.24),vec3f(.065,.056,.047),r.coils);
    let pale = smoothstep(.85,1.22,silver+.51*seed+.46*flute);
    // Weathering builds up along exposed ridges. Keep the roots and
    // the sheltered face of each fork pigmented even on silver tufts.
    let wear = smoothstep(.16,.89,root+.13*flute);
    let grey = select(pale,pale*wear,warrior);
    var tone = select(mix(base,ash,grey),base,r.pigment.z==0.);
    // On the silver groom blend warm residual pigment beneath airy pearl-silver
    // fibers so fine thinning hair stays luminous instead of gray-brown tape.
    if r.pigment.z>.8 {
        let guard = smoothstep(-.78,.82,.65*flute+.55*(seed-.5));
        tone=mix(vec3f(.215,.192,.170),vec3f(.420,.415,.405),guard);
    }
    let crown = mix(.56,1.,smoothstep(.01,.24,root));
    let beard = mix(select(.67,.48,warrior),1.,smoothstep(.06,.52,root));
    return tone*(.76+.43*seed)*select(crown,beard,kind==HM_JAW);
}

// Evaluate exactly the same footprint in both draws. The partition
// precedes illumination so each visible sample is lit at most once.
fn dg_lock_sample(h: DG_Surface, translucent: bool) -> vec4f {
    let c = dg_cfg();
    let r = dg_recipe(u32(max(c.cam.w, 0.)));
    let style = u32(c.cam.w);
    let t = h.uv_span.y;
    let id = h.id_kind.x;
    let kind = h.id_kind.y;
    let n = normalize(h.normal);
    let v = normalize(h.view);
    let tangent = fiber::safely(h.tangent,cross(n,v));
    let facing = abs(dot(n,v));
    let pitch = h.uv_span.w/max(.25,facing);
    let seed = dg_hash(id+937u);
    let fibers = hm_fibers(n,tangent,h.uv_span.xy,seed,pitch,h.uv_span.z,kind==HM_COIL);
    // Each bundle has its own termination. A rejected filament must
    // leave hardware depth untouched so the next lock can shine through.
    let fringe = fibers.fringe;
    let soft_rim = kind==HM_COIL || (style==4u && (kind==HM_CROWN || kind==HM_TEMPLE));
    let edge = smoothstep(select(.025,.04,soft_rim),select(.45,.54,soft_rim),facing+select(.24,.32,soft_rim)*fringe);
    let tip_end = .89+.106*fringe;
    let feather = mix(.155,.062,smoothstep(.10,.88,abs(fringe)));
    let tip = 1.-smoothstep(tip_end-feather,min(1.,tip_end+.04),t);
    var onset = .205;
    if kind==HM_JAW && r.has_tusks { onset=.30; }
    else if kind==HM_TEMPLE { onset=.28; }
    else if kind==HM_COIL { onset=.22; }
    else if style==0u && kind==HM_CROWN { onset=.26; }
    else if style==2u && kind==HM_CROWN { onset=.27; }
    else if style==4u && kind==HM_CROWN { onset=.30; }
    let emergence = smoothstep(.014,onset-.13*fringe,t);
    var coverage = edge*tip*emergence;
    if style==4u && (kind==HM_CROWN || kind==HM_TEMPLE) {
        // Expose connected scalp along Elder-74F's broken silver part.
        coverage*=1.-.52*dg_part(h.rest,c,r);
    }
    if kind==HM_TEMPLE { coverage*=.84+.15*fringe; }
    if kind==HM_TENDRIL { coverage*=.58+.32*fringe; }
    if coverage<.012 || (coverage<.98)!=translucent { discard; }
    let q = (h.rest-c.vol_min_sig.xyz)*c.vol_scale_ao.xyz;
    let tr = dg_sample_atlas(DG_HairShadow,q+.55*n*c.vol_scale_ao.xyz);
    let tint = dg_lock_tint(r,kind,dg_rand(id/2u+291u),fibers.fringe,t)*fibers.tone;
    let rough = .72+1.05*r.beta.x+select(0.,.46,r.coils);
    let silver = r.pigment.z>.8;
    let coil = kind==HM_COIL;
    let key = hm_bands(fibers,v,c.key_dir_i.xyz,tint,rough,silver,coil)*c.key_col_sp.rgb*c.key_dir_i.w*tr.x;
    let rim = hm_bands(fibers,v,c.rim_dir_b.xyz,tint,rough,silver,coil)*c.rim_col_fl.rgb*c.rim_dir_b.w*tr.y;
    let fill = dg_fill_bounce(fibers.normal,dg_fill_dir(c.key_dir_i.xyz),c);
    // The first diffuse return requires an open hemisphere. The second
    // is filtered through two pigments and two passages through the mass.
    // Both vanish in a cavity even if one specular direction is aligned.
    let open = tr.z*(1.-.68*tr.w);
    let sky = select(open,sqrt(open),r.coils);
    let cavity = fibers.groove*(.16+.84*sky);
    // Warm the exposed curl shoulders. The interior still loses both
    // direct light and this diffuse return through the same extinction.
    let diffuse = select(tint,tint*vec3f(1.28,1.25,1.19),r.coils);
    let bounce = diffuse*sky*(c.sky_bounce.rgb+fill);
    let indirect = bounce*(1.+.52*tint*sky*(1.-tr.x));
    return vec4f((key+indirect)*cavity+rim*mix(.52,1.,cavity),coverage);
}

@fragment
fn dg_lock_fs(h: DG_Surface) -> @location(0) vec4f {
    if h.clip.z>=textureLoad(DG_Z,vec2i(h.clip.xy),0) { discard; }
    return vec4f(dg_lock_sample(h,false).rgb,1);
}

@fragment
fn dg_lock_fringe_fs(h: DG_Surface) -> DG_Layers {
    if h.clip.z>=dg_visible_depth(vec2i(h.clip.xy)) { discard; }
    let sample = dg_lock_sample(h,true);
    // Fragment position.w is reciprocal clip W, i.e. reciprocal axial mm.
    let dz = 1./h.clip.w-plens_framing_mm(u32(DG_GroomCfg[0].y)).w;
    return dg_weighted_layer(sample.rgb,sample.a,dz);
}

// Fixed in material space. A wisp lifts off the section, drifts across
// the adjacent flutes and ends separately instead of rejoining the tip.
fn dg_escape(index: u32, t: f32, phase: f32, height: f32) -> vec3f {
    let m = dg_section(index);
    let a = phase+.32*sin(6.*t+phase)+.23*t;
    let free = smoothstep(.05,.38,t);
    let lift = height*free*(.74+.26*sin(11.*t+phase));
    let reach = m.ab+lift*vec2f(.66,1.);
    return m.p+reach.x*cos(a)*m.u+reach.y*sin(a)*m.v;
}
@vertex
fn dg_wisp_vs(@builtin(vertex_index) vertex: u32) -> DG_Ribbon {
    let strand = vertex/(6u*HM_STEPS);
    let id = strand/5u;
    let corner = vertex%6u;
    let segment = (vertex/6u)%HM_STEPS;
    let end = .65+.34*dg_rand(strand+783u);
    // Cull the entire quad together. Moving just one transparent
    // endpoint offscreen stretches the visible half across the portrait.
    if f32(segment)>=end*f32(HM_STEPS) { return dg_hidden(); }
    let j = segment+dg_corner(corner);
    let t = f32(j)/f32(HM_STEPS);
    let index = 2u*id*HM_ROWS+3u*j;
    let kind = u32(DG_Locks[index].w);
    if kind==HM_DISABLED || (kind==HM_JAW && DG_GroomCfg[0].w==0.) { return dg_hidden(); }
    let c = dg_cfg();
    let cam = dg_camera(c);
    let style = u32(c.cam.w);
    let r = dg_recipe(style);
    let front = id<hm_lock(style,0u,vec3f(0)).lanes || kind==HM_TEMPLE;
    let flutter = dg_rand(strand+41u);
    let angle = dg_rand(strand+335u);
    let phase = select(2.*DG_PI*angle,.48+2.14*angle,front && strand%5u<2u);
    let height = mix(.78,select(select(4.8,2.8,r.coils),1.95,kind==HM_JAW),flutter*flutter);
    let rest = dg_escape(index,t,phase,height);
    let jf = dg_jaw_frame(id,kind);
    let p = dg_jaw_pose(jf,rest);
    let v = plens_view_dir(cam,p);
    let m = dg_section(index);
    let d = rest-m.p;
    // A radius on a flattened ellipse is not its surface normal. Using
    // the radius lights stray stripes across the face of the ribbon.
    let uv = vec2f(dot(d,m.u),dot(d,m.v))/max(m.ab*m.ab,vec2f(.16));
    let radial = normalize(jf.rot*fiber::safely(uv.x*m.u+uv.y*m.v,m.v));
    let facing = dot(radial,v);
    let silhouette = 1.-smoothstep(.08,.44,abs(facing));
    let temple = style==4u && kind==HM_TEMPLE;
    let margin = select(0.,1.-smoothstep(.08,select(.32,.68,temple),t),front);
    // Allow front-facing wisps that lift clear of locks (strand%5>=2) to cross
    // visibly over the interior mass instead of limiting escapes to grazing edges.
    let cross_w = select(0.,select(.42,.68,style==2u || style==4u || kind==HM_DRAPE),strand%5u>=2u);
    let crossing = cross_w*smoothstep(.14,.56,facing)*smoothstep(.06,.24,t);
    let exposed = max(max(silhouette,crossing),margin*smoothstep(.03,select(.42,.34,temple),facing));
    let tr = dg_lock_light(rest,c);
    let loose = 1.-smoothstep(.12,select(.56,.72,temple || style==2u || style==4u),tr.w);
    let fade = exposed*loose*smoothstep(.0,.084,t)*(1.-smoothstep(end-.18,end,t));
    let dt = 1./f32(HM_STEPS);
    let a = dg_jaw_pose(jf,dg_escape(index-3u*min(j,1u),max(0.,t-dt),phase,height));
    let b = dg_jaw_pose(jf,dg_escape(index+3u*min(HM_STEPS-j,1u),min(1.,t+dt),phase,height));
    let tangent = fiber::safely(b-a,radial);
    let tint = dg_lock_tint(r,kind,dg_rand(id+291u),2.*angle-1.,t);
    let grey_w = select(0.,1.,r.pigment.z>.8);
    let fill = dg_fill_bounce(radial,dg_fill_dir(c.key_dir_i.xyz),c);
    let key_lobe = dg_dual_lobe(tangent,radial,v,c.key_dir_i.xyz,tint,r.beta.x,0.,grey_w);
    let rim_lobe = dg_dual_lobe(tangent,radial,v,c.rim_dir_b.xyz,tint,r.beta.x,0.,grey_w);
    let key_wrap = saturate(.5+.5*dot(radial,c.key_dir_i.xyz));
    let lit = tr.x*c.key_col_sp.rgb*c.key_dir_i.w*(.52*key_wrap*tint+key_lobe)
             +tr.y*c.rim_col_fl.rgb*c.rim_dir_b.w*(.22*tint+rim_lobe)
             +tr.z*tint*(c.sky_bounce.rgb+fill);
    let rad_w = select(mix(.026,.052,dg_rand(strand+92u)),mix(.020,.040,dg_rand(strand+92u)),style==2u || style==4u);
    let px = dg_screen(cam,vec4f(p,rad_w));
    let axis = dg_axis(dg_screen(cam,vec4f(b,0)).xy-dg_screen(cam,vec4f(a,0)).xy);
    return dg_ribbon(px,axis,corner,lit,fade,dot(p-cam.target_mm,cam.forward));
}

// Six intervals on each live guide. A legacy 16-row configuration has
// no optical guides. Never read its last row as a lash point.
@vertex
fn dg_lash_vs(@builtin(vertex_index) vertex: u32) -> DG_Ribbon {
    let base = 16u+(vertex/36u)*7u;
    if base+6u>=arrayLength(&DG_GroomCfg) { return dg_hidden(); }
    let corner = vertex%6u;
    let j = (vertex/6u)%6u+dg_corner(corner);
    let cp = DG_GroomCfg[base+j];
    let a = DG_GroomCfg[base+max(1u,j)-1u];
    let b = DG_GroomCfg[base+min(j+1u,6u)];
    let c = dg_cfg();
    let cam = dg_camera(c);
    let axis = dg_axis(dg_screen(cam,b).xy-dg_screen(cam,a).xy);
    let tangent = fiber::safely(b.xyz-a.xyz,vec3f(0,0,1));
    let v = plens_view_dir(cam,cp.xyz);
    let n = fiber::safely(v-tangent*dot(v,tangent),vec3f(0,0,1));
    let tr = dg_lock_light(cp.xyz,c);
    let s = u32(c.cam.w);
    let pigment = select(min(dg_recipe(s).root,vec3f(.013,.009,.008)),vec3f(.032,.026,.022),s==4u);
    let key_lobe = dg_dual_lobe(tangent,n,v,c.key_dir_i.xyz,pigment,.28,0.,select(0.,.6,s==4u));
    let rim_lobe = dg_dual_lobe(tangent,n,v,c.rim_dir_b.xyz,pigment,.28,0.,select(0.,.6,s==4u));
    let rgb = tr.z*pigment*c.sky_bounce.rgb
             +tr.x*c.key_col_sp.rgb*c.key_dir_i.w*(.42*pigment+key_lobe)
             +tr.y*c.rim_col_fl.rgb*c.rim_dir_b.w*rim_lobe;
    let t_lash = f32(j)/6.;
    // Physical radius taper already feathers tips; avoid double-attenuating lashes.
    let lash_alpha = mix(1.,.86,t_lash*t_lash);
    return dg_ribbon(dg_screen(cam,cp),axis,corner,rgb,lash_alpha,dot(cp.xyz-cam.target_mm,cam.forward));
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
    let detail = kind==DG_BROW;
    let grey = motion.w;
    let corner = index%6u;
    let j = (index/6u)%DG_COIL_SEGS+dg_corner(corner);
    let t = f32(j)/f32(DG_COIL_SEGS);
    let a = DG_CoilsBuf[base+max(1u,j)-1u];
    let cp = DG_CoilsBuf[base+j];
    let d = DG_CoilsBuf[base+min(j+1u,DG_COIL_SEGS)];
    let radius_vis = fiber::unpack_half2(bitcast<u32>(cp.w));
    let b = vec4f(cp.xyz,radius_vis.x);
    let packed_light = u32(round(radius_vis.y));
    let vis = f32(packed_light&15u)/15.;
    let rim_vis = f32((packed_light>>4u)&15u)/15.;
    let ao = f32((packed_light>>8u)&7u)/7.;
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
    let grazing = 1.-smoothstep(.08,.52,facing);
    // Live rim-opacity lift: unlit grazing silhouette feathers to 0.62, while
    // backlit rim coils recover full opacity up to 0.62 + rim_col_fl.w = 1.00.
    let silhouette = mix(.62,.96,smoothstep(.08,.45,facing));
    let canopy_gain = min(1.,silhouette+c.rim_col_fl.w*rim_lit*grazing);
    var gain = select(canopy_gain,.82,detail);
    let fill = dg_fill_dir(l);
    let tuft = dg_tutam_shade(tag>>16u,t,dg_rand(id),c.tutam_a,c.tutam_b,c.tutam_warm_vy.rgb);
    let r = dg_recipe(u32(max(c.cam.w, 0.)));
    let tint = dg_tint(r,.35,grey);
    let sky_ao = .16+.84*ao;
    let reflected = dg_fill_bounce(m.xyz,fill,c)*sky_ao;
    // Conserve local fiber + bulk optical depth across key and rim lobes.
    let tau_f = select(.14,.08,baby || detail);
    let tr_key = vis*exp(-tau_f/max(.35,abs(dot(m.xyz,l))+.20));
    let tr_rim = rim_vis*exp(-tau_f/max(.35,abs(dot(m.xyz,rim))+.20));
    let key_lobe = dg_dual_lobe(tangent,m.xyz,v,l,tint,r.beta.x,variance,grey);
    let rim_lobe = dg_dual_lobe(tangent,m.xyz,v,rim,tint,r.beta.x,variance,grey);
    let diffuse = tint*(sky_ao*c.sky_bounce.rgb+reflected+tr_key*c.key_col_sp.rgb*c.key_dir_i.w*saturate(.45+.55*dot(m.xyz,l)));
    let spec = c.key_col_sp.rgb*c.key_dir_i.w*tr_key*key_lobe
              +c.rim_col_fl.rgb*c.rim_dir_b.w*tr_rim*rim_lobe;
    let shine = select(1.,.72,baby || detail);
    let rgb = diffuse*mix(vec3f(1),tuft,.48)+spec*shine;
    if baby {
        gain*=smoothstep(0.,.14,t)*(1.-smoothstep(.55,1.,t));
    }
    let dz_mm = dot(b.xyz-cam.target_mm,cam.forward);
    return dg_ribbon(px,axis,corner,rgb,gain*(1.+.06*grey),dz_mm);
}
fn dg_weighted_layer(rgb: vec3f, coverage: f32, dz_mm: f32) -> DG_Layers {
    let tau = -log(max(.02,1.-coverage));
    // Target-relative mm preserve depth separation at portrait distance.
    // Bound the FP16 colour weight while leaving optical depth additive.
    let weight = tau*exp(-clamp(dz_mm*.032,-4.,4.));
    return DG_Layers(vec4f(rgb,1)*weight,vec4f(tau,0,0,0));
}
fn dg_layers(v: DG_Ribbon, rgb: vec3f) -> DG_Layers {
    let z_skin = dg_visible_depth(vec2i(v.clip.xy));
    let edge = 1.-smoothstep(v.edge_dz.z,1.,abs(v.edge_dz.x));
    let bias = dg_depth_bias(z_skin);
    let coverage = v.light.w*edge*smoothstep(-bias,.33*bias,z_skin-v.clip.z);
    return dg_weighted_layer(rgb,coverage,v.edge_dz.y);
}
@fragment
fn dg_coil_fs(v: DG_Ribbon) -> DG_Layers { return dg_layers(v,v.light.rgb); }

@fragment
fn dg_wisp_fs(v: DG_Ribbon) -> DG_Layers {
    // Compare actual fragment depth against opaque lock depth so front-facing
    // crossing wisps survive over opaque locks while occluded rear wisps discard.
    let z_lock = textureLoad(DG_LockZ,vec2i(v.clip.xy),0);
    if v.clip.z>=z_lock+dg_depth_bias(z_lock) { discard; }
    return dg_layers(v,v.light.rgb);
}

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
    let shell = textureLoad(DG_LockColor,q,0);
    let exterior = vec4f(sum.rgb*(alpha/max(1e-6,sum.w)),alpha);
    textureStore(DG_HairResolved,q,exterior+(1.-alpha)*shell);
}
