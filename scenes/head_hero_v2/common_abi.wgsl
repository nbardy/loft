// SPDX-License-Identifier: Apache-2.0
//@import "../../stdlib/character/continuum_shape_macro.wgsl"

@group(0) @binding(2) var<storage, read> loft_params: array<vec4f>;
const HH2_SUBJECT_ABI_VERSION = 2u;
const HH2_GLOBE_MM = 14.600;
const HH2_CORNEA_MM = 7.242;
const HH2_CAP_Z_MM = 8.980;
const HH2_LIMBUS_MM = 5.256;
// Squared pore gradients exceed 65504 on the nose. Scale only the
// raw second moments by a power of two through the half-float atlas.
const HH2_MOMENT_SCALE = 64.;
// First free texel below the 512, 256 and 128 square mip rectangles.
const HH2_CAVITY_ORIGIN = vec2i(1024,896);

fn hh2_age() -> f32 { return clamp(loft_params[3].x, 8.0, 90.0); }
fn hh2_angle() -> u32 { return u32(round(clamp(loft_params[4].x, 0.0, 5.0))); }
fn hh2_audit() -> u32 { return u32(round(clamp(loft_params[5].x, 0.0, 5.0))); }
fn hh2_clay() -> bool { return loft_params[6].x >= 0.5; }
fn hh2_closeup() -> u32 { return u32(round(clamp(loft_params[7].x, 0.0, 4.0))); }
fn hh2_expr() -> f32 { return saturate(loft_params[8].x); }
fn hh2_grain() -> f32 { return saturate(loft_params[9].x); }
fn hh2_rig() -> u32 { return u32(round(clamp(loft_params[10].x, 0.0, 2.0))); }
// style in [0,1] blends photo->cel; style == 3 enables true bald mode (zero hair/stubble/roots).
fn hh2_bald() -> bool {
    return loft_params[11].x >= 2.5;
}
fn hh2_style() -> f32 { return select(0.,saturate(loft_params[11].x),!hh2_clay() && !hh2_bald() && hh2_audit()==0u); }
fn hh2_subject() -> u32 { return u32(round(clamp(loft_params[12].x, 0.0, 4.0))); }
fn hh2_tier() -> u32 { return select(0u, 1u, loft_params[13].x >= 0.5); }
fn hh2_active_corners() -> u32 { return select(107508u, 425424u, hh2_tier() != 0u); }
fn hh2_unsharp() -> f32 { return saturate(loft_params[14].x); }
fn hh2_yaw() -> f32 { return clamp(loft_params[15].x, -90.0, 90.0); }
fn hh2_has_tusks() -> bool { return hh2_subject() == 3u; }

// Angles 0..3 preserve plens_turntable_deg exactly; 4 (+25 deg) and 5 (-25 deg)
// support PhotoSkin++ 9-view high and low-nostril capture.
fn hh2_turntable_deg(angle_id: u32) -> vec2f {
    switch angle_id {
        case 1u: { return vec2f(22.0, -2.0); }
        case 2u: { return vec2f(82.0, 0.0); }
        case 3u: { return vec2f(-28.0, -14.0); }
        case 4u: { return vec2f(0.0, 25.0); }
        case 5u: { return vec2f(0.0, -25.0); }
        default: { return vec2f(0.0); }
    }
}

fn hh2_eye_center(left: bool) -> vec3f {
    return select(vec3f(-30.867,303.113,99.006), vec3f(30.839,303.164,98.915), left);
}

// Header words are little-endian uints. Rows 1 and 2 describe the two tiers
// as (first row, rows per subject, element count, rows per element).
fn hh2_valid(header: vec4u, magic: u32, subjects: u32, rows: u32) -> bool {
    return all(header == vec4u(magic, HH2_SUBJECT_ABI_VERSION, subjects, rows));
}

struct HH2_Recipe {
    pigment: vec4f, // melanin, blood, oxygenation, bilirubin
    upper: vec3f,
    lower: vec3f,
    lip_mix: vec2f, // upper and lower pigment fractions over spectral skin
    iris: vec3f,    // eumelanin, pheomelanin, stromal scatter
    sss: vec3f,
    narrow: vec3f,  // direct GGX alpha at forehead, nose, cheek
    broad: vec3f,
    film: vec4f,    // oil, oblique SH gain, pore gain, freckling
    f0_tzone: f32,
    tint_lo: vec3f, // linear multipliers after spectral lookup
    tint_hi: vec3f,
    age: f32,
    enamel: f32,
    ear_sigma: vec3f,
}

// ABI order is Fair 58M, Dark 46M, Silvan 28F, scarred Orc 45M, Elder 74F.
// Vermilion reflectance and coverage are independent of the surface film.
// The olive range compensates for the warmer key without tinting the GGX film.
const HH2_RECIPES = array<HH2_Recipe,5>(
    HH2_Recipe(vec4f(.022,.018,.72,.08), vec3f(.340,.118,.102), vec3f(.420,.145,.124), vec2f(.54,.58),
        vec3f(.32,.73,.85), vec3f(1.00,1.00,.95), vec3f(.232,.216,.295), vec3f(.44,.42,.54),
        vec4f(.52,.08,1.24,.64), 1.05,vec3f(1),vec3f(1), 58,.24,vec3f(.205,.394,.599)),
    HH2_Recipe(vec4f(.265,.025,.70,.05), vec3f(.108,.044,.038), vec3f(.205,.076,.060), vec2f(.52,.55),
        vec3f(1.18,.42,.42), vec3f(1.00,.85,.80), vec3f(.246,.232,.305), vec3f(.49,.47,.57),
        vec4f(.52,1,1.18,.08), 1.04,vec3f(1),vec3f(1), 46,.10,vec3f(.278,.532,.808)),
    HH2_Recipe(vec4f(.012,.015,.78,.04), vec3f(.415,.142,.130), vec3f(.478,.168,.150), vec2f(.58,.62),
        vec3f(.13,.43,.91), vec3f(1.05,1.02,1.02), vec3f(.232,.218,.295), vec3f(.45,.43,.54),
        vec4f(.46,.05,.90,.28), 1.03,vec3f(1),vec3f(1), 28,.03,vec3f(.148,.284,.431)),
    HH2_Recipe(vec4f(.205,.022,.46,.22), vec3f(.088,.056,.054), vec3f(.124,.072,.068), vec2f(.72,.74),
        vec3f(.24,1.48,.36), vec3f(.95,.78,.66), vec3f(.325,.295,.385), vec3f(.56,.52,.65),
        vec4f(.38,.35,1.88,.58), .88,vec3f(.42,.45,.39),vec3f(.64,.67,.55), 45,.74,vec3f(.390,.410,.620)),
    HH2_Recipe(vec4f(.015,.014,.68,.16), vec3f(.318,.126,.114), vec3f(.372,.148,.134), vec2f(.46),
        vec3f(.04,.02,.91), vec3f(1.02,.98,.90), vec3f(.236,.222,.298), vec3f(.48,.46,.56),
        vec4f(.36,.06,1.02,.70), 1.05,vec3f(1),vec3f(1), 74,.46,vec3f(.180,.346,.526))
);

// The socket midpoint stays fixed as the face and neck change scale.
// Both the vertex and fragment fields must use the same registration.
const HH2_EYE_DELTA = vec3f(0,1.14,3.94);
const HH2_SHAPES = array<SHPM_Archetype,5>(
    SHPM_Archetype(HH2_EYE_DELTA,vec3f( .03, .02, .04),.20, .25, .05,-.20,0,0),
    SHPM_Archetype(HH2_EYE_DELTA,vec3f(-.05, .08, .05),.55, .55, .25, .05,0,0),
    SHPM_Archetype(HH2_EYE_DELTA,vec3f(-.10, .05,   0),.65,-.40,-.60,-.40,1,0),
    SHPM_Archetype(HH2_EYE_DELTA,vec3f( .10, .01, .02),.95, .75, .45,-.25,0,1),
    SHPM_Archetype(HH2_EYE_DELTA,vec3f(-.09,-.05,-.04),.40,-.65,-.70,-.58,0,0)
);

// Shared regional vascular gain (x) and tear-trough venous mask (y) so local
// bands in pass_head and spatial bands in pass_gi evaluate the same local blood.
fn hh2_blood_regions(rest: vec3f, s: u32, crease: f32) -> vec2f {
    let nose = (1.-smoothstep(9.,25.,abs(rest.x)))*smoothstep(247.,270.,rest.y)
             * (1.-smoothstep(293.,315.,rest.y))*smoothstep(102.,129.,rest.z);
    let shape = HH2_SHAPES[s];
    let frames = shpm_meso_frames(rest,shape);
    let cheek = mix(vec3f(42,268,116),vec3f(47,280,110),saturate(shape.silvan));
    let malar = shpm_pad(frames.p_face,cheek,vec3f(19,15,22)).x;
    let trough = shpm_pad(frames.p_eye,vec3f(30.5,287.8,113.5),vec3f(16,6.5,14)).x;
    return vec2f(1.+.28*nose+.12*crease+.14*malar+.10*trough, trough);
}

// Canonical spatially varying local blood shared by both near SSS bands
// (pass_head) and far UV bands (pass_gi) so w0..w2 + w3..w6 == 1.0 exactly.
fn hh2_sss_blood(log_hb: f32, rest: vec3f, s: u32, oxy: f32) -> f32 {
    return clamp(exp(log_hb)*hh2_blood_regions(rest,s,0.).x*(.30+oxy),.004,.15);
}

fn hh2_muscle(t: f32, a: SHPM_Archetype) -> SHPM_Expression {
    let angry = t*a.orc;
    return SHPM_Expression(t-angry,.32*t,.12*t,angry,.85*angry,.27*t);
}

@vertex fn hh2_screen(@builtin(vertex_index) index: u32) -> @builtin(position) vec4f {
    let xy = vec2u((index << 1u) & 2u, index & 2u);
    return vec4f(vec2f(xy) * 2.0 - 1.0, 0, 1);
}
