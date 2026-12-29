// SPDX-License-Identifier: Apache-2.0


@group(0) @binding(2) var<storage, read> loft_params: array<vec4f>;
const HH2_SUBJECT_ABI_VERSION = 2u;
const HH2_GLOBE_MM = 14.600;
const HH2_CORNEA_MM = 7.242;
const HH2_CAP_Z_MM = 8.980;
const HH2_LIMBUS_MM = 5.256;
// Squared pore gradients exceed 65504 on the nose. Scale only the
// raw second moments by a power of two through the half-float atlas.
const HH2_MOMENT_SCALE = 64.;


fn hh2_age() -> f32 { return clamp(loft_params[3].x, 8.0, 90.0); }
fn hh2_angle() -> u32 { return u32(round(clamp(loft_params[4].x, 0.0, 3.0))); }
fn hh2_clay() -> bool { return loft_params[5].x >= 0.5; }
fn hh2_closeup() -> u32 { return u32(round(clamp(loft_params[6].x, 0.0, 4.0))); }
fn hh2_expr() -> f32 { return saturate(loft_params[7].x); }
fn hh2_rig() -> u32 { return u32(round(clamp(loft_params[8].x, 0.0, 2.0))); }
fn hh2_style() -> f32 { return saturate(loft_params[9].x); }
fn hh2_subject() -> u32 { return u32(round(clamp(loft_params[10].x, 0.0, 4.0))); }
fn hh2_tier() -> u32 { return select(0u, 1u, loft_params[11].x >= 0.5); }
fn hh2_yaw() -> f32 { return clamp(loft_params[12].x, -90.0, 90.0); }
fn hh2_has_tusks() -> bool { return hh2_subject() == 3u; }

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
    iris: vec3f,    // eumelanin, pheomelanin, stromal scatter
    sss: vec3f,
    narrow: vec3f,  // direct GGX alpha at forehead, nose, cheek
    broad: vec3f,
    film: vec4f,    // oil, oblique SH gain, pore gain, freckling
    age: f32,
    enamel: f32,
    ear_sigma: vec3f,
}

// ABI order is Fair 58M, Dark 46M, Silvan 28F, scarred Orc 45M, Elder 74F.
const HH2_RECIPES = array<HH2_Recipe,5>(
    HH2_Recipe(vec4f(.022,.018,.72,.08), vec3f(.285,.135,.112), vec3f(.355,.162,.132),
        vec3f(.32,.73,.85), vec3f(1.22,1,.95), vec3f(.21,.185,.31), vec3f(.42,.40,.52),
        vec4f(.50,.08,1.12,.52), 58,.24,vec3f(.205,.394,.599)),
    HH2_Recipe(vec4f(.265,.025,.70,.05), vec3f(.052,.028,.021), vec3f(.138,.062,.046),
        vec3f(1.18,.42,.42), vec3f(1.12,.82,.78), vec3f(.205,.185,.285), vec3f(.41,.39,.49),
        vec4f(.56,1,1.08,.08), 46,.10,vec3f(.278,.532,.808)),
    HH2_Recipe(vec4f(.012,.015,.78,.04), vec3f(.375,.155,.132), vec3f(.430,.182,.152),
        vec3f(.13,.43,.91), vec3f(1.28,1.08,1.08), vec3f(.21,.18,.30), vec3f(.44,.41,.53),
        vec4f(.42,.05,.78,.22), 28,.03,vec3f(.148,.284,.431)),
    HH2_Recipe(vec4f(.145,.024,.62,.22), vec3f(.088,.076,.048), vec3f(.118,.095,.058),
        vec3f(.41,1.50,.34), vec3f(1.02,.96,.68), vec3f(.30,.29,.37), vec3f(.52,.48,.60),
        vec4f(.42,.45,1.48,.28), 45,.74,vec3f(.285,.345,.690)),
    HH2_Recipe(vec4f(.015,.014,.68,.16), vec3f(.295,.148,.118), vec3f(.345,.168,.134),
        vec3f(.04,.02,.91), vec3f(1.25,.98,.90), vec3f(.235,.215,.34), vec3f(.47,.44,.55),
        vec4f(.34,.06,.86,.44), 74,.46,vec3f(.180,.346,.526))
);

@vertex fn hh2_screen(@builtin(vertex_index) index: u32) -> @builtin(position) vec4f {
    let xy = vec2u((index << 1u) & 2u, index & 2u);
    return vec4f(vec2f(xy) * 2.0 - 1.0, 0, 1);
}
