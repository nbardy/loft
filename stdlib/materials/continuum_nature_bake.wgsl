// SPDX-License-Identifier: Apache-2.0
//@import "continuum_nature_pages.wgsl"

// One on-load pass per level, in increasing order. Bind only NatureOut.
// Allocate CN_SLOTS * cn_chain_len() rows. The two-slot version bakes the
// last two materials into the first two physical slots.
// Tier (0|1|2) and slot count (2|4) are inferred from arrayLength(&NatureOut).
const CN_LEVEL: u32 = 1u;
@group(2) @binding(2) var<storage, read_write> NatureOut: array<ContinuumRow>;

// Physical point sample before seam, subcell or mip averaging. The donor
// already accounts for any loss inside its own probe in the fourth moment.
fn cn_point(rgb: vec3f, visibility: f32, slope: vec2f, height_m: f32, r4: f32, mask: f32) -> ContinuumTexel {
    return ContinuumTexel(vec4f(rgb,visibility),vec4f(slope,height_m,r4),
                          vec4f(slope.xxy*slope.xyy,mask));
}

// North Shore v6 humus and moss_bed, in millimetres. Keep the winning
// shoot's pigment and height together, including the gaps down to peat.
fn cn_humus(mm:vec2f)->vec4f {
    let fold=2.*noised2(mm/15.+3.4).x-1.;
    let seam=mm.x+.54*mm.y+3.1*fold;
    let pulp=noised2(vec2f(seam/3.1,mm.y/8.)).x;
    let fines=noised2(mm/1.8+9.1).x;
    let ribbon=smoothstep(.47,.77,pulp+.18*(fines-.5));
    let grit=noised2(mm/3.2+vec2f(12,17)).x;
    let flake=smoothstep(.66,.85,grit+.13*(fines-.5));
    let loam=mix(vec3f(.026,.015,.009),vec3f(.128,.082,.050),.42*ribbon+.58*grit);
    let peat=mix(loam,vec3f(.244,.210,.151),.74*flake)*(.71+.51*fines);
    return vec4f(peat,1.65*fold+.86*ribbon+.61*fines+1.45*flake);
}
fn cn_moss_bed(mm:vec2f)->vec4f {
    let peat=cn_humus(mm);
    let chart=mm+2.4*vec2f(noised2(mm/14.2+9.).x,noised2(mm/17.9-3.).x);
    let cell=vec2i(floor(chart/9.));let f=fract(chart/9.);
    var height=0.;var green=vec3f(0);
    for(var j=-1;j<=1;j++){for(var i=-1;i<=1;i++){
        let k=cell+vec2i(i,j);
        let d=9.*(f-vec2f(vec2i(i,j))-.1-.8*vec2f(lattice(vec3i(k,5)),lattice(vec3i(k,11))));
        let az=6.2831853*lattice(vec3i(k,19));let axis=vec2f(cos(az),sin(az));
        let u=dot(d,axis);let v=dot(d,vec2f(-axis.y,axis.x))+.045*u*u;
        let scale=.80+.47*lattice(vec3i(k,23));
        let reach=6.6*scale;
        let t=u/reach;let wing=3.8*scale*(1.-.55*t*t);
        let mat=1.-smoothstep(.65,1.,t*t+v*v/max(.2,wing*wing));
        let rib=u-.62*abs(v)+.18*v*v;
        let leaf=1.-smoothstep(.10,.50,abs(fract(rib/(2.10*scale)+.5)-.5));
        let lift=scale*mat*(3.4+2.0*leaf+.9*(1.-min(1.,abs(v)/3.)))*(1.+.21*t);
        if lift>height {
            height=lift;
            let hue=lattice(vec3i(k,29));
            let lamina=mix(vec3f(.119,.237,.019),vec3f(.293,.354,.057),hue);
            let edge=smoothstep(.35,.91,leaf)*smoothstep(-.4,.7,t+.21*abs(v));
            green=mix(lamina,vec3f(.364,.435,.110),.61*edge)*(.74+.39*leaf+.17*t);
        }
    }}
    // Interlocking shoots share the same depression in pigment and relief.
    let mound=noised2(chart/21.+vec2f(7,3)).x;
    let weakness=noised2(chart/28.+11.).x+.25*(noised2(chart/8.9-1.3).x-.5);
    let slot=(1.-smoothstep(.020,.101,abs(weakness-.54)))*smoothstep(.16,.57,mound+.11);
    let island=smoothstep(.11,.80,mound)*(1.-.91*slot);
    let cover=smoothstep(.04,1.55,height)*(1.-.94*slot);
    let litter=mix(peat.rgb,vec3f(.084,.148,.019),.83*island);
    let pigment=mix(litter,green*(.83+.39*island),cover);
    return vec4f(pigment,peat.w*.38+(3.3+3.4*island+height)*(1.-.90*slot));
}

fn cn_shoots(q: vec2f, pitch_m: f32) -> ContinuumTexel {
    let mm = 1000.*q;
    let step = 1000.*pitch_m;
    let x = vec2f(.5*step,0);
    let y = x.yx;
    let bed = cn_moss_bed(mm);
    // A centred metric stencil follows the actual pitch at every tier.
    let slope = vec2f(cn_moss_bed(mm+x).w-cn_moss_bed(mm-x).w,
                      cn_moss_bed(mm+y).w-cn_moss_bed(mm-y).w)/step;
    let visibility = mix(.68,1.,smoothstep(0.,9.,bed.w));
    return cn_point(bed.rgb,visibility,slope,.001*bed.w,pow(.78,4.),0.);
}

fn cn_mineral(q: vec2f, pitch_m: f32, finish: u32) -> ContinuumTexel {
    let s = granite_intact_texel(q+study_fine_origin(),pitch_m,finish);
    // Reserve alpha for visibility and carry the mica fraction in mask.
    return cn_point(s.color,1.,s.slope,s.height_m,s.r4,s.phase.x);
}

fn cn_granite_sheet(q: vec2f, pitch_m: f32) -> ContinuumTexel {
    // Blend the two *observations* across narrow guards at U=0 and .5.
    // The .04 guards lie outside both runtime patch interiors. Very broad
    // footprints converge to one joint mean without an internal hard seam.
    let u = q.x/cn_slot_span_m(CN_SLOT_GRANITE).x + .5;
    let aji = smoothstep(.21,.29,abs(fract(u+.25)-.5));
    if aji == 0. { return cn_mineral(q,pitch_m,0u); }
    if aji == 1. { return cn_mineral(q,pitch_m,1u); }
    return continuum_mix(cn_mineral(q,pitch_m,0u),cn_mineral(q,pitch_m,1u),aji);
}

fn cn_sheet(slot: u32, q: vec2f, pitch_m: f32) -> ContinuumTexel {
    switch slot {
        case CN_SLOT_BARK: {
            let s = wood_observe(q,pitch_m,4u);
            return cn_point(s.color,1.,s.slope,s.height_m,s.r4,0.);
        }
        case CN_SLOT_GRANITE: { return cn_granite_sheet(q,pitch_m); }
        case CN_SLOT_KARST: {
            // Dry limestone only. The mesh supplies its principal joint at
            // the hit, and wetting and ecological cover belong to the scene.
            let k = karst(vec3f(q,0),vec3f(0,0,1),0x4b415253u,vec4f(0,0,0,.35),pitch_m,1.,1.,.70);
            return cn_point(k.albedo,k.cavity,-k.normal.xy/max(k.normal.z,1e-6),k.height,pow(k.rough,4.),0.);
        }
        default: { return cn_shoots(q,pitch_m); }
    }
}

// At each edge the two translated observations exchange roles with equal
// weights and zero weight derivative. The corners mix four such images.
// Average Q itself so opposed slopes at the seam retain their variance.
fn cn_periodic_sheet(slot: u32, uv: vec2f, pitch_m: f32) -> ContinuumTexel {
    let p = fract(uv)-.5;
    let span = cn_slot_span_m(slot);
    let w = .5*smoothstep(vec2f(.34),vec2f(.5),abs(p));
    var sum: ContinuumTexel;
    for (var i=0u; i<4u; i++) {
        let side = vec2u(i&1u,i>>1u);
        let weight = select(1.-w,w,side==vec2u(1));
        let alpha = weight.x*weight.y;
        if alpha == 0. { continue; }
        let q = (p-vec2f(side)*sign(p))*span;
        cn_accumulate(&sum,cn_sheet(slot,q,pitch_m),alpha);
    }
    return sum;
}

fn cn_bake_bark_l0(uv: vec2f, pitch_m: f32) -> ContinuumTexel {
    let seed = 17u;
    let span = cn_slot_span_m(CN_SLOT_BARK);
    let q = fract(uv)*span;
    let wood = cn_periodic_sheet(CN_SLOT_BARK,uv,pitch_m);
    let cut = bark_furrows_periodic(q,span,pitch_m,seed,1.);
    let weather = bark_field_periodic(q,span,vec2f(.041,.092),seed ^ 0x63d83595u).x;
    let flakes = bark_field_periodic(q,span,vec2f(.014,.047),seed ^ 0x395ba493u);
    let pigment = bark_cedar_compose_calibrated(wood.pigment_phase.rgb,cut,weather,flakes,0.);
    let opening = saturate(cut.opening);
    let recess = smoothstep(.10,.78,opening);
    let rough = clamp(pow(max(wood.slope_height_r4.w,1e-5),.25)+.04+.06*pigment.a-.06*recess,.68,.96);
    // Apply .84 to the mean and .84² to Q before translating by the
    // periodic jets. This preserves negative cross-covariance as well.
    var t = continuum_pullback(wood,mat2x2f(.84,0,0,.84));
    t.pigment_phase = vec4f(pigment.rgb,opening);
    t.slope_height_r4.z *= .84;
    t.slope_height_r4.w = pow(rough,4.);
    t.second_mask.w = pigment.a;
    return cn_displace(t,cut.slope+.0035*flakes.yz,cut.height+.0035*(flakes.x-.5));
}

fn cn_bake_granite_l0(uv: vec2f, pitch_m: f32) -> ContinuumTexel {
    return cn_periodic_sheet(CN_SLOT_GRANITE,uv,pitch_m);
}
fn cn_bake_karst_l0(uv: vec2f, pitch_m: f32) -> ContinuumTexel {
    return cn_periodic_sheet(CN_SLOT_KARST,uv,pitch_m);
}
fn cn_bake_moss_l0(uv: vec2f, pitch_m: f32) -> ContinuumTexel {
    return cn_periodic_sheet(CN_SLOT_MOSS,uv,pitch_m);
}

fn cn_deposit_sample(slot: u32, uv: vec2f, pitch_m: f32) -> ContinuumTexel {
    switch slot {
        case CN_SLOT_BARK: { return cn_bake_bark_l0(uv,pitch_m); }
        case CN_SLOT_GRANITE: { return cn_bake_granite_l0(uv,pitch_m); }
        case CN_SLOT_KARST: { return cn_bake_karst_l0(uv,pitch_m); }
        default: { return cn_bake_moss_l0(uv,pitch_m); }
    }
}

// Dispatch (N/8, N/8, CN_SLOTS). T0 integrates the same physical points
// as a T1 2x2 block, with one quantization at the end of that block.
@compute @workgroup_size(8,8,1)
fn cn_deposit(@builtin(global_invocation_id) gid: vec3u) {
    let len = arrayLength(&NatureOut);
    let tier = cn_tier_from_len(len);
    let slots = cn_slots_from_len(len);
    let n = cn_side_for(tier);
    if gid.z >= slots || any(gid.xy >= vec2u(n)) { return; }
    let slot = gid.z + select(0u,CN_SLOT_KARST,slots==2u);
    let samples = select(1u,2u,tier==0u);
    let resolution = f32(n*samples);
    let pitch = cn_slot_span_m(slot).x/resolution;
    var t: ContinuumTexel;
    for (var y=0u; y<samples; y++) {
        for (var x=0u; x<samples; x++) {
            let uv = (vec2f(gid.xy*samples+vec2u(x,y))+.5)/resolution;
            cn_accumulate(&t,cn_deposit_sample(slot,uv,pitch),1./f32(samples*samples));
        }
    }
    t.pigment_phase -= vec4f(.25,.25,.25,0);
    NatureOut[cn_mip_offset_for(tier,gid.z,0u)+gid.y*n+gid.x] = continuum_pack_texel(t,CN_GAIN);
}

// Source and destination are disjoint intervals of the same table. No
// inter-thread communication is needed within a dispatch. Use a pass
// boundary before the next level. Keep the codec's RGB residual throughout.
fn cn_reduce_cell(tier: u32, slot: u32, xy: vec2u, dst: u32) {
    let side = cn_side_for(tier) >> dst;
    let stride = 2u*side;
    let i = cn_mip_offset_for(tier,slot,dst-1u)+2u*(xy.y*stride+xy.x);
    let a = continuum_unpack_texel(NatureOut[i],CN_GAIN);
    let b = continuum_unpack_texel(NatureOut[i+1u],CN_GAIN);
    let c = continuum_unpack_texel(NatureOut[i+stride],CN_GAIN);
    let d = continuum_unpack_texel(NatureOut[i+stride+1u],CN_GAIN);
    let mean = ContinuumTexel(.25*(a.pigment_phase+b.pigment_phase+c.pigment_phase+d.pigment_phase),
                              .25*(a.slope_height_r4+b.slope_height_r4+c.slope_height_r4+d.slope_height_r4),
                              .25*(a.second_mask+b.second_mask+c.second_mask+d.second_mask));
    NatureOut[cn_mip_offset_for(tier,slot,dst)+xy.y*side+xy.x] = continuum_pack_texel(mean,CN_GAIN);
}

// Generic dispatch (ceil(side/8), ceil(side/8), slots).
@compute @workgroup_size(8,8,1)
fn cn_reduce_level_cs(@builtin(global_invocation_id) gid: vec3u) {
    let len = arrayLength(&NatureOut);
    let tier = cn_tier_from_len(len);
    let slots = cn_slots_from_len(len);
    if CN_LEVEL == 0u || CN_LEVEL > cn_max_mip_for(tier) || gid.z >= slots { return; }
    if any(gid.xy >= vec2u(cn_side_for(tier) >> CN_LEVEL)) { return; }
    cn_reduce_cell(tier,gid.z,gid.xy,CN_LEVEL);
}

// Fixed dispatch (ceil(side*side/64), 1, slots). Extra levels exit
// before the first address calculation on smaller tiers.
fn cn_reduce_linear(gid: vec3u, dst: u32) {
    let len = arrayLength(&NatureOut);
    let tier = cn_tier_from_len(len);
    let slots = cn_slots_from_len(len);
    if dst > cn_max_mip_for(tier) || gid.z >= slots || gid.y != 0u { return; }
    let side = cn_side_for(tier) >> dst;
    if gid.x >= side*side { return; }
    cn_reduce_cell(tier,gid.z,vec2u(gid.x%side,gid.x/side),dst);
}
@compute @workgroup_size(64,1,1) fn cn_reduce_1(@builtin(global_invocation_id) gid: vec3u) { cn_reduce_linear(gid,1u); }
@compute @workgroup_size(64,1,1) fn cn_reduce_2(@builtin(global_invocation_id) gid: vec3u) { cn_reduce_linear(gid,2u); }
@compute @workgroup_size(64,1,1) fn cn_reduce_3(@builtin(global_invocation_id) gid: vec3u) { cn_reduce_linear(gid,3u); }
@compute @workgroup_size(64,1,1) fn cn_reduce_4(@builtin(global_invocation_id) gid: vec3u) { cn_reduce_linear(gid,4u); }
@compute @workgroup_size(64,1,1) fn cn_reduce_5(@builtin(global_invocation_id) gid: vec3u) { cn_reduce_linear(gid,5u); }
@compute @workgroup_size(64,1,1) fn cn_reduce_6(@builtin(global_invocation_id) gid: vec3u) { cn_reduce_linear(gid,6u); }
@compute @workgroup_size(64,1,1) fn cn_reduce_7(@builtin(global_invocation_id) gid: vec3u) { cn_reduce_linear(gid,7u); }
@compute @workgroup_size(64,1,1) fn cn_reduce_8(@builtin(global_invocation_id) gid: vec3u) { cn_reduce_linear(gid,8u); }
@compute @workgroup_size(64,1,1) fn cn_reduce_9(@builtin(global_invocation_id) gid: vec3u) { cn_reduce_linear(gid,9u); }
@compute @workgroup_size(64,1,1) fn cn_reduce_10(@builtin(global_invocation_id) gid: vec3u) { cn_reduce_linear(gid,10u); }
