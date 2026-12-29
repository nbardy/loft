// SPDX-License-Identifier: Apache-2.0
//@import "aniso_footprint.wgsl"
//@import "continuum.wgsl"
//@import "../noise/value3.wgsl"
//@import "../noise/grad_deriv.wgsl"
//@import "../noise/ridged_spectra.wgsl"
//@import "../noise/bcc_field.wgsl"
//@import "../textures/micro_filter.wgsl"
//@import "../textures/micro_atoms.wgsl"
//@import "dfg_lut.wgsl"
//@import "openpbr.wgsl"
//@import "micro_surface.wgsl"
//@import "../textures/study_observation.wgsl"
//@import "../textures/bark_wood_study.wgsl"
//@import "../textures/granite_study.wgsl"
//@import "granite_observation.wgsl"
//@import "continuum_bark.wgsl"
//@import "continuum_granite.wgsl"
//@import "karst.wgsl"
//@import "habitat_pages.wgsl"

// The granite observer owns the study callbacks. Cedar uses wood_observe
// directly so the two legacy callback pairs never meet in the linker.
// Auto-detect MAT_TIER (0|1|2) and CN_SLOTS (2|4) directly from storage
// arrayLength so no WGSL pipeline-overridable constants are needed.
const CN_SLOT_BARK: u32 = 0u;
const CN_SLOT_GRANITE: u32 = 1u;
const CN_SLOT_KARST: u32 = 2u;
const CN_SLOT_MOSS: u32 = 3u;
const CN_GAIN: f32 = 0.50;

@group(1) @binding(2) var<storage, read> Nature: array<ContinuumRow>;
fn continuum_load(i: u32) -> ContinuumRow { return Nature[i]; }

fn cn_tier_from_len(len: u32) -> u32 {
    return select(select(0u, 1u, len > 400000u), 2u, len > 1600000u);
}
fn cn_slots_from_len(len: u32) -> u32 {
    return select(4u, 2u, len == 174762u || len == 699050u || len == 2796202u);
}
fn cn_side_for(tier: u32) -> u32 { return 256u << tier; }
fn cn_max_mip_for(tier: u32) -> u32 { return 8u + tier; }
fn cn_chain_len_for(tier: u32) -> u32 { let n = cn_side_for(tier); return (4u * n * n - 1u) / 3u; }
fn cn_mip_offset_for(tier: u32, slot: u32, mip: u32) -> u32 {
    let n = cn_side_for(tier);
    let d = n >> mip;
    return slot * cn_chain_len_for(tier) + (n * n - d * d) * 4u / 3u;
}

fn cn_side() -> u32 { return cn_side_for(cn_tier_from_len(arrayLength(&Nature))); }
fn cn_max_mip() -> u32 { return cn_max_mip_for(cn_tier_from_len(arrayLength(&Nature))); }
fn cn_chain_len() -> u32 { return cn_chain_len_for(cn_tier_from_len(arrayLength(&Nature))); }
fn cn_mip_offset(slot: u32, mip: u32) -> u32 {
    return cn_mip_offset_for(cn_tier_from_len(arrayLength(&Nature)), slot, mip);
}
fn cn_slot_span_m(slot: u32) -> vec2f {
    return vec2f(array(1.024, 0.768, 0.512, 0.256)[slot]);
}
fn cn_world_fp_to_mf(w: AnisoWorldFp) -> MaterialFootprint {
    return MaterialFootprint(w.dx_m, w.dy_m, w.width_m, w.min_axis_m);
}

struct CnHit {
    p_m: vec3f, ng: vec3f, fp: MaterialFootprint, seed: u32,
    clearance_m: f32, moisture: f32, retention: f32,
}
struct CnStem {
    lps: vec3f,       // reference arc U, station V, local radius, all in metres
    d_lps: mat2x3f,   // world tangents dP/dU and dP/dV
    reference_m: f32, // basal circumference, zero for an open sheet
    columns: u32,
    collar: BarkCut,  // slope in the unwarped (U,V) chart
    redwood: bool,
}
struct CnSurface {
    albedo: vec3f, ao: f32, normal: vec3f, rough: f32, height_m: f32,
    pore: f32, moss: f32, flake_n: vec3f, flake_area: f32,
}

// UV is in turns of the tile. Only the storage codec sees residual RGB.
// Bank alpha is cavity visibility except for bark, where cn_bark combines
// the baked opening with live wounds before computing visibility once.
fn cn_read_mip(slot: u32, uv: vec2f, mip: u32) -> ContinuumTexel {
    // A gorge table has exactly two chains. Its physical slots 0,1 hold
    // logical karst,moss. No extra draw configuration or dummy banks are needed.
    let compact = arrayLength(&Nature) == 2u * cn_chain_len();
    let bank = select(slot, slot & 1u, compact);
    let level = min(mip, cn_max_mip());
    let start = cn_mip_offset(bank, level);
    let d = cn_side() >> level;
    var t: ContinuumTexel;
    if d == 1u {
        t = continuum_unpack_texel(continuum_load(start), CN_GAIN);
    } else {
        let xy = fract(uv) * f32(d) - .5;
        let p = vec2i(floor(xy));
        let f = fract(xy);
        t = continuum_mix(
            continuum_mix(continuum_wrap_load(start,d,p,CN_GAIN),
                          continuum_wrap_load(start,d,p+vec2i(1,0),CN_GAIN), f.x),
            continuum_mix(continuum_wrap_load(start,d,p+vec2i(0,1),CN_GAIN),
                          continuum_wrap_load(start,d,p+vec2i(1,1),CN_GAIN), f.x), f.y);
    }
    t.pigment_phase += vec4f(.25,.25,.25,0);
    return t;
}

fn cn_tap_level(slot: u32, uv: vec2f, delta: vec2f, mip: u32) -> ContinuumTexel {
    if mip == cn_max_mip() || all(delta == vec2f(0)) { return cn_read_mip(slot,uv,mip); }
    return continuum_mix(cn_read_mip(slot,uv-delta,mip), cn_read_mip(slot,uv+delta,mip), .5);
}

fn cn_read_taps(slot: u32, uv: vec2f, tap: Aniso2Tap) -> ContinuumTexel {
    let mip = u32(tap.lod);
    let a = cn_tap_level(slot,uv,tap.delta_st,mip);
    let w = fract(tap.lod);
    if w == 0. { return a; }
    return continuum_mix(a, cn_tap_level(slot,uv,tap.delta_st,mip+1u), w);
}

fn cn_read(slot: u32, uv: vec2f, dx_tex: vec2f, dy_tex: vec2f) -> ContinuumTexel {
    let tap = aniso_ellipse_2tap(dx_tex, dy_tex, f32(cn_side()), 2., f32(cn_max_mip()));
    return cn_read_taps(slot,uv,tap);
}

// Add a deterministic displacement without counting its slope as noise.
fn cn_displace(t: ContinuumTexel, b: vec2f, height_m: f32) -> ContinuumTexel {
    let mu = t.slope_height_r4.xy;
    let dq = mu.xxy*b.xyy + b.xxy*mu.xyy + b.xxy*b.xyy;
    return ContinuumTexel(t.pigment_phase, t.slope_height_r4 + vec4f(b,height_m,0),
                          t.second_mask + vec4f(dq,0));
}

fn cn_accumulate(sum: ptr<function,ContinuumTexel>, t: ContinuumTexel, w: f32) {
    (*sum).pigment_phase += w*t.pigment_phase;
    (*sum).slope_height_r4 += w*t.slope_height_r4;
    (*sum).second_mask += w*t.second_mask;
}

// Overlapping metric patches. Interval is the horizontal range in the
// donor. For planar patches the largest excursion is .61*.58+.04 = .3938.
// For bark, wrap the key, never the point being differenced. A complete
// turn then changes neither the donor nor its local metric coordinates.
fn cn_patches(slot: u32, q: vec2f, dx: vec2f, dy: vec2f, seed: u32,
              interval: vec2f, period_m: f32, columns: u32) -> ContinuumTexel {
    let span = cn_slot_span_m(slot);
    // Patch translations leave the footprint unchanged. Solve once per
    // projection and read only one row when the whole tile is unresolved.
    let texels = f32(cn_side())/span;
    let tap = aniso_ellipse_2tap(texels*dx,texels*dy,f32(cn_side()),2.,f32(cn_max_mip()));
    if tap.lod >= f32(cn_max_mip()) { return cn_read_mip(slot,vec2f(0),cn_max_mip()); }
    let extent = vec2f(interval.y-interval.x,1);
    let center = vec2f(.5*(interval.x+interval.y),.5);
    var stride = .58*extent*span;
    if columns > 0u { stride.x = period_m / f32(columns); }
    let grid = q/stride;
    let cell = vec2i(floor(grid));
    let t = smoothstep(vec2f(.39),vec2f(.61),fract(grid));
    var sum: ContinuumTexel;
    for (var i=0u; i<4u; i++) {
        let side = vec2u(i&1u, i>>1u);
        let w = select(1.-t,t,side==vec2u(1));
        let weight = w.x*w.y;
        if weight == 0. { continue; }
        let site = cell + vec2i(side);
        let h = bark_event(site, i32(columns), seed);
        let offset = .08*extent*(unpack4x8unorm(h).xy-.5);
        let uv = center + offset + (q-vec2f(site)*stride)/span;
        cn_accumulate(&sum, cn_read_taps(slot,uv,tap), weight);
    }
    return sum;
}

// Project the same two axes for placement, footprint and the pullback of
// both raw moments. Keep +Y up on each wall, including the negative X cut.
fn cn_project(hit: CnHit, slot: u32, interval: vec2f) -> ContinuumTexel {
    let weights = granite_chart_weights(hit.ng);
    let frame = continuum_surface_frame(hit.ng);
    var sum: ContinuumTexel;
    for (var i=0u; i<3u; i++) {
        if weights[i] == 0. { continue; }
        let basis = continuum_box_basis(i,hit.ng);
        let u = select(basis[0], -basis[1]*sign(hit.ng.x), i==0u);
        let v = select(basis[1], vec3f(0,1,0), i==0u);
        let chart = transpose(mat2x3f(u,v));
        let j = chart * mat2x3f(frame[0],frame[1]);
        let seed = continuum_hash(hit.seed ^ (i*0x9e3779b9u));
        let t = cn_patches(slot,chart*hit.p_m,chart*hit.fp.dx_m,chart*hit.fp.dy_m,
                           seed,interval,0.,0u);
        cn_accumulate(&sum,continuum_pullback(t,j),weights[i]);
    }
    return sum;
}

fn cn_bark(hit: CnHit, stem: CnStem) -> ContinuumTexel {
    let gain = select(.90,1.10,stem.redwood);
    let tone = select(vec3f(1),vec3f(1.05,.98,.94),stem.redwood);
    let pu = stem.d_lps[0];
    let pv = stem.d_lps[1];
    let n = cross(pu,pv);
    let area2 = dot(n,n);
    let trace = dot(pu,pu)+dot(pv,pv);
    if area2 <= 1e-12*trace*trace {
        // No inverse chart at a collapsed fan. Retain the integrated
        // colour, cavity and slope energy without choosing a radial spoke.
        var cap = cn_read_mip(CN_SLOT_BARK,vec2f(0),cn_max_mip());
        cap.pigment_phase = vec4f(saturate(tone*cap.pigment_phase.rgb),mix(.54,1.,1.-.52*cap.pigment_phase.a));
        cap.slope_height_r4 = vec4f(0,0,gain*cap.slope_height_r4.z,cap.slope_height_r4.w);
        let energy = .5*gain*gain*(cap.second_mask.x+cap.second_mask.z);
        cap.second_mask = vec4f(energy,0,energy,cap.second_mask.w);
        return cap;
    }
    let dual = transpose(mat2x3f(cross(pv,n),cross(n,pu))) * (1./area2);
    let frame = continuum_surface_frame(hit.ng);
    let j = dual * mat2x3f(frame[0],frame[1]);
    let dx = dual*hit.fp.dx_m;
    let dy = dual*hit.fp.dy_m;
    let uv = stem.lps.xy;
    let period = stem.reference_m;
    let a = bark_field(uv,period,vec2f(.210,.285),hit.seed ^ 0xb2db499bu);
    let b = bark_field(uv,period,vec2f(.410,.590),hit.seed ^ 0x79bf73cdu);
    let bend = .046*(a-vec3f(.5,0,0))+.024*(b-vec3f(.5,0,0));
    // Fix the patch count for the whole stem. Local radius changes each
    // patch's metric extent, while its angular centre follows the trunk.
    // The supplied tangents describe P(U,V). Radius has no differential
    // in this ABI, so hold the radius scale constant over one footprint.
    var count = 0u;
    var scale = 1.;
    if period > 0. {
        let patches = u32(ceil(period/(.58*cn_slot_span_m(CN_SLOT_BARK).x)));
        count = max(1u,min(patches,stem.columns/2u));
        scale = 6.28318530718 * max(.001,stem.lps.z) / period;
    }
    let q = vec2f(scale*(uv.x+bend.x),uv.y);
    let warp = mat2x2f(vec2f(scale*(1.+bend.y),0),vec2f(scale*bend.z,1));
    let wood = cn_patches(CN_SLOT_BARK,q,warp*dx,warp*dy,hit.seed,vec2f(0,1),period*scale,count);
    var t = continuum_pullback(wood, gain*warp*j);
    t.slope_height_r4.z *= gain;
    let wound = bark_wound(uv,period,continuum_major_axis(dot(dx,dx),dot(dx,dy),dot(dy,dy)),
                           hit.seed,select(.30,.50,stem.redwood));
    t = cn_displace(t,transpose(j)*(wound.slope+stem.collar.slope),wound.height+stem.collar.height);
    let opening = saturate(max(t.pigment_phase.a,max(wound.opening,stem.collar.opening)));
    let callus = max(wound.shoulder,stem.collar.shoulder)*(1.-opening);
    let rind = mix(t.pigment_phase.rgb,vec3f(.215,.212,.205),callus);
    let color = mix(rind,vec3f(.032,.015,.008),saturate(2.*max(wound.opening,stem.collar.opening)));
    t.pigment_phase = vec4f(saturate(tone*color),mix(.54,1.,1.-.52*opening));
    t.second_mask.w = max(t.second_mask.w,callus);
    return t;
}

fn cn_granite(hit: CnHit, dressed: bool, quarry_m: f32) -> ContinuumTexel {
    // The two intact cuts occupy separate halves at the same physical
    // pitch. Quarry size changes the joints only, never crystal size.
    let interval = select(vec2f(0,.5),vec2f(.5,1),dressed);
    var block = hit;
    let mark = unpack4x8unorm(continuum_hash(hit.seed ^ 0x465a07u));
    block.p_m += 2.9*(mark.zxy-.5);
    var t = cn_project(block,CN_SLOT_GRANITE,interval);
    let scale = max(.001,quarry_m);
    let face = continuum_granite_macro(hit.p_m/scale, hit.ng, vec3f(0,-1,0),
                                      hit.fp.width_m/scale, hit.seed, .13, .50, .55);
    let reference = .55*vec3f(.53,.465,.389)+.32*vec3f(.250,.268,.276)+.13*vec3f(.073,.064,.055);
    let weight = select(.62,.43,dressed);
    let tint = mix(vec3f(1),face.albedo_mean/reference,weight);
    t.pigment_phase = vec4f(saturate(t.pigment_phase.rgb*tint),t.pigment_phase.a);
    let rough = pow(max(1e-6,t.slope_height_r4.w),.25);
    t.slope_height_r4.w = pow(clamp(rough+weight*(face.r_base-.69),.14,1.),4.);
    let base = transpose(continuum_surface_frame(hit.ng))*face.macro_normal_ws;
    return granite_compose_unfolded(t,base,dressed,scale*face.macro_height_m);
}

// joint = signed metres, strength, calcite fill, wear. d_joint is the
// derivative of signed distance in continuum_surface_frame(hit.ng).
fn cn_karst(hit: CnHit, joint: vec4f, d_joint: vec2f) -> ContinuumTexel {
    var t = cn_project(hit,CN_SLOT_KARST,vec2f(0,1));
    if joint.y <= 0. { return t; }
    let frame = continuum_surface_frame(hit.ng);
    let gradient = frame[0]*d_joint.x + frame[1]*d_joint.y;
    let footprint = vec2f(dot(gradient,hit.fp.dx_m),dot(gradient,hit.fp.dy_m));
    let mark = km_profile(joint.x,vec3f(d_joint,0),.0041+.0022*joint.w,dot(footprint,footprint)/12.,0.);
    let lift = joint.y*mix(-.0028,.0008,joint.z);
    t = cn_displace(t,lift*mark.grad.xy,lift*mark.value);
    t.slope_height_r4.w += .5*lift*lift*mark.lost;
    let c = saturate(joint.y*mark.value);
    let fringe = (joint.x+.022)/.026;
    let rust = (1.-joint.z)*joint.y*exp(-fringe*fringe);
    var color = mix(t.pigment_phase.rgb,vec3f(.184,.079,.021),.65*rust);
    color = mix(color,vec3f(.022,.021,.015),.54*c*(1.-joint.z));
    color = mix(color,vec3f(.459,.389,.268),c*joint.z);
    t.pigment_phase = vec4f(color,mix(t.pigment_phase.a,.50+.50*joint.z,c));
    return t;
}

fn cn_moss(hit: CnHit, cover: f32) -> ContinuumTexel {
    if cover <= 0. { return ContinuumTexel(); }
    // Coverage is a property of the resting colony. Changing mip must
    // never move its margin or apply the fractional cover twice.
    return cn_project(hit,CN_SLOT_MOSS,vec2f(0,1));
}

// All material evaluators return absolute dry RGB, visibility, and raw
// moments in one surface frame. Apply sky sheen at lighting time via
// hp_lit_sheen. The caller supplies the bare mineral flake area and normal.
fn cn_finish(hit: CnHit, base: ContinuumTexel, pad: ContinuumTexel,
             cover: f32, flake_area: f32, flake_n: vec3f) -> CnSurface {
    let c = saturate(cover);
    let t = continuum_mix(base,pad,c);
    let m = continuum_reconstruct_moments(t);
    let normal = continuum_surface_frame(hit.ng)*m.normal_ts;
    let pore = mix(saturate(.5+base.slope_height_r4.z/.024),saturate(.5+pad.slope_height_r4.z/.040),c);
    let area = (1.-c)*saturate(flake_area);
    let flake = select(hit.ng,flake_n,area>0.);
    return CnSurface(saturate(t.pigment_phase.rgb),saturate(t.pigment_phase.a),normal,
                     clamp(m.r_eff,.08,1.),t.slope_height_r4.z,pore,c,flake,area);
}
