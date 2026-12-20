// Orbital chiaroscuro lighting helpers extracted from the ship_look AAA chiaroscuro study.
// Eliminates double-counted secondary-bounce earthshine fog, attenuates art-directed studio
// bounce cards on secondary bounces and inside occluded crevices, sharpens directional solar
// key vs grazing rim ratios, and provides smooth 3D architectural spotlight pocket contrast.
// Pure functions: no frame uniforms, textures, or external globals.

const CH_DEFAULT_ZENITH: vec3f = vec3f(0.018, 0.030, 0.039);
const CH_DEFAULT_NADIR: vec3f = vec3f(0.126, 0.158, 0.164);

struct ChiaroscuroRig {
    sun_scale: f32,
    rim_scale: f32,
    card_fill_scale: f32,
    secondary_card_scale: f32,
    cavity_suppress: f32,
    zenith_floor: f32,
    nadir_earthshine: f32,
    nadir_exponent: f32,
    practical_boost: f32,
    pocket_atten: f32,
}
alias loft_type_ChiaroscuroRig = ChiaroscuroRig;

// Winning `aaa-chiaroscuro` orbital preset: deep shadow floors, grazing anisotropic rim
// strips, 0.18x secondary bounce gating, steepened cubic nadir earthshine, and popped practicals.
fn chiaroscuro_aaa() -> ChiaroscuroRig {
    return ChiaroscuroRig(1.12, 0.40, 0.16, 0.18, 0.35, 0.12, 0.34, 3.0, 1.75, 0.65);
}

// `sign-pocket` preset: preserves fuller broadside fill while carving recessed fixture pockets.
fn chiaroscuro_sign_pocket() -> ChiaroscuroRig {
    return ChiaroscuroRig(1.0, 0.80, 0.22, 0.55, 0.20, 0.45, 0.65, 2.0, 1.85, 0.38);
}

// Neutral baseline control (reproduces unmodified stock Cinema environment and card ratios).
fn chiaroscuro_baseline() -> ChiaroscuroRig {
    return ChiaroscuroRig(1.0, 1.0, 1.0, 1.0, 0.0, 1.0, 1.0, 2.0, 1.0, 1.0);
}

// Secondary-bounce environment earthshine with clamped zenith fog and physically tapered
// nadir lobe (`pow(low, nadir_exponent)`), preventing double-counted sky fill in shadow cavities.
fn env_earthshine_tinted(ray_d: vec3f, nadir_axis: vec3f, sky_radiance: vec3f,
                         zenith_tint: vec3f, nadir_tint: vec3f, rig: ChiaroscuroRig) -> vec3f {
    let low = saturate(dot(normalize(ray_d), normalize(nadir_axis)) * 0.62 + 0.38);
    let curve = pow(low, max(rig.nadir_exponent, 1.0));
    let zenith_fill = zenith_tint * max(rig.zenith_floor, 0.0);
    let nadir_fill = nadir_tint * max(rig.nadir_earthshine, 0.0);
    return sky_radiance + mix(zenith_fill, nadir_fill, curve);
}

fn env_earthshine(ray_d: vec3f, nadir_axis: vec3f, sky_radiance: vec3f, rig: ChiaroscuroRig) -> vec3f {
    return env_earthshine_tinted(ray_d, nadir_axis, sky_radiance, CH_DEFAULT_ZENITH, CH_DEFAULT_NADIR, rig);
}

// Bounce- and cavity-attenuated studio card multiplier: full weight on exposed primary hits
// (preserving crisp anisotropic specular catchlights), gated to `secondary_card_scale` on
// secondary bounces so crevices rely on physical light transport.
fn card_bounce_gain(primary: bool, cavity_ao: f32, rig: ChiaroscuroRig) -> f32 {
    let bounce = select(max(rig.secondary_card_scale, 0.0), 1.0, primary);
    let cavity = mix(1.0, saturate(cavity_ao), saturate(rig.cavity_suppress));
    return bounce * cavity;
}

// Grazing rim card gain combining `rim_scale`, bounce/cavity gating, and pocket mask.
fn card_rim_gain(primary: bool, cavity_ao: f32, pocket_mask: f32, rig: ChiaroscuroRig) -> f32 {
    return max(rig.rim_scale, 0.0) * card_bounce_gain(primary, cavity_ao, rig) * saturate(pocket_mask);
}

// Broadside fill card gain combining `card_fill_scale`, bounce/cavity gating, and pocket mask.
fn card_fill_gain(primary: bool, cavity_ao: f32, pocket_mask: f32, rig: ChiaroscuroRig) -> f32 {
    return max(rig.card_fill_scale, 0.0) * card_bounce_gain(primary, cavity_ao, rig) * saturate(pocket_mask);
}

// Narrows studio cards into tighter anisotropic grazing rim strips as `rim_scale` drops.
fn card_rim_width(rig: ChiaroscuroRig) -> f32 {
    return mix(1.0, 0.65, saturate(1.0 - rig.rim_scale));
}

// Physical engine/drive bounce gain with a floor (0.35) on secondary rays so thruster glow stays warm.
fn drive_bounce_gain(primary: bool, rig: ChiaroscuroRig) -> f32 {
    let scale = mix(1.0, 0.88, saturate(1.0 - rig.rim_scale));
    let bounce = select(max(0.35, rig.secondary_card_scale), 1.0, primary);
    return scale * bounce;
}

// Tightens solar disc angular radius slightly when `sun_scale > 1` for crisper orbital cast shadows.
fn key_sun_radius(base_radius: f32, rig: ChiaroscuroRig) -> f32 {
    return base_radius * mix(1.0, 0.8, saturate((rig.sun_scale - 1.0) * 20.0));
}

fn key_sun_energy(base_energy: vec3f, rig: ChiaroscuroRig) -> vec3f {
    return base_energy * max(rig.sun_scale, 0.0);
}

// Smooth 3D architectural shadow-pocket mask for recessed signs, hatches, and cockpit bays.
// Returns 1.0 outside `half_outer`, smoothly attenuating to `floor_atten` inside `half_inner`.
fn architectural_pocket(p: vec3f, center: vec3f, half_inner: vec3f,
                        half_outer: vec3f, floor_atten: f32) -> f32 {
    let d = abs(p - center);
    let hi = max(half_outer, half_inner + vec3f(1e-5));
    let m = vec3f(1.0) - smoothstep(half_inner, hi, d);
    return mix(1.0, saturate(floor_atten), m.x * m.y * m.z);
}

// Scales practical fixture bar dimensions and radiance so recessed signs/indicators pop cleanly.
fn practical_bar_size(base_size: vec2f, rig: ChiaroscuroRig) -> vec2f {
    let boost = saturate(rig.practical_boost - 1.0);
    return mix(base_size, base_size * vec2f(1.3333, 1.2143), boost);
}

fn practical_radiance(base_radiance: vec3f, rig: ChiaroscuroRig) -> vec3f {
    return base_radiance * max(rig.practical_boost, 0.0);
}

// One-stop orbital chiaroscuro light combiner balancing directional solar key, bounce-gated
// grazing rim and fill cards, nadir-clamped earthshine, and boosted local practicals.
fn chiaroscuro_balance(key_direct: vec3f, rim_spec: vec3f, fill_cards: vec3f,
                       earthshine: vec3f, practical: vec3f, primary: bool,
                       cavity_ao: f32, pocket_mask: f32, rig: ChiaroscuroRig) -> vec3f {
    let k = key_direct * max(rig.sun_scale, 0.0);
    let r = rim_spec * card_rim_gain(primary, cavity_ao, pocket_mask, rig);
    let f = fill_cards * card_fill_gain(primary, cavity_ao, pocket_mask, rig);
    let e = earthshine * max(rig.nadir_earthshine, 0.0);
    let pr = practical * max(rig.practical_boost, 0.0);
    return k + r + f + e + pr;
}
