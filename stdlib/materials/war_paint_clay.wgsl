// SPDX-License-Identifier: Apache-2.0
//@import "../skin/micro_breakup.wgsl"
// Dry mineral gypsum-ash clay over cracked, moving hide. The stencil is a
// positive-inside distance in rest mm with gradient in yzw. Couple directly
// to hide_4k_micro's desiccation cracks so chalk packs into deep fissures
// and chips/flakes cleanly off raised dry hide ridges & flexing plates.
struct ClayPaint {
    coverage: f32,
    color: vec3f,
    alpha: f32,
    thickness_mm: f32,
    gradient: vec3f,
    variance_trace: f32,
}

fn clay_union(a: vec4f, b: vec4f) -> vec4f {
    return select(a,b,b.x>a.x);
}

// Pressure narrows as the pad lifts. Differentiate both the varying
// radius and the bowed drag path, including the rounded terminal pads.
fn clay_drag(p: vec2f, a: vec2f, b: vec2f, radii: vec2f, bow: f32) -> vec4f {
    let axis = b-a;
    let along = axis/max(.001,dot(axis,axis));
    let t = saturate(dot(p-a,along));
    let dt = select(vec2f(0),along,t>0. && t<1.);
    let across = vec2f(-axis.y,axis.x);
    let bend = across*(4.*bow*inverseSqrt(max(.001,dot(axis,axis))));
    let delta = p-mix(a,b,t)-bend*t*(1.-t);
    let r = length(delta);
    let u = delta/max(.001,r);
    let slope = radii.y-radii.x+dot(u,axis+bend*(1.-2.*t));
    return vec4f(mix(radii.x,radii.y,t)-r,dt*slope-u,0);
}

// Upright GNM face, +X is the wearer's left (image right), -X is the
// shadow cheek (image left). Broad palm spans the entire forehead up into
// the hairline; two bold, wide oblique diagonal finger bars slash steeply
// down-left across the -X cheek with a crisp bare dark-skin gap between
// them, flanked by an outer -X temple finger, a slender worn +X nasal drag
// (stopping cleanly above the lip), and an outer +X brow/temple thumb patch.
fn clay_hand_mm(p: vec2f) -> vec4f {
    let radii = vec2f(58.,46.);
    let q = (p-vec2f(-3.,374.))/radii;
    let r = max(.001,length(q));
    var mark = vec4f(46.*(1.-r),-46.*q/(r*radii),0);
    let outer_r = clay_drag(p,vec2f(-46.,352.),vec2f(-72.,284.),vec2f(9.6,4.6),-4.5);
    // Two unmistakable wide oblique diagonal finger bars across -X cheek with a
    // stark 14 mm bare-skin channel between them; inner finger drags across the
    // side of the nasal bridge and ends organically beside the mouth.
    let diag_1 = clay_drag(p,vec2f(-32.,328.),vec2f(-70.,240.),vec2f(9.8,6.8),1.5);
    let diag_2 = clay_drag(p,vec2f(4.,324.),vec2f(-42.,226.),vec2f(9.6,6.2),2.8);
    // Delicate worn +X nasal wing stroke (stops cleanly above the lip roll).
    let inner_l = clay_drag(p,vec2f(14.,322.),vec2f(21.,260.),vec2f(5.8,3.2),-1.4);
    // Crisp +X outer brow/temple thumb patch above the bare crimson cheek.
    let thumb_l = clay_drag(p,vec2f(37.,356.),vec2f(55.,306.),vec2f(9.8,4.8),3.6);
    mark = clay_union(mark,outer_r);
    mark = clay_union(mark,diag_1);
    mark = clay_union(mark,diag_2);
    mark = clay_union(mark,inner_l);
    return clay_union(mark,thumb_l);
}

// A fissure is a narrow missing strip. Convolve across its local normal,
// so a pixel running along a fracture doesn't wash it out. Return both
// lost area and the slope of the two facing flake walls.
fn clay_fissure(field: vec4f, dp: mat2x3f, width: f32) -> vec4f {
    let pixel = transpose(dp)*field.yzw;
    let s2 = width*width+dot(pixel,pixel)/12.;
    let opening = width*inverseSqrt(s2)*exp(-.5*field.x*field.x/s2);
    return vec4f(opening,-opening*field.x*field.yzw/s2);
}

// Coupled evaluator: hide_crack = (crack_trench, plate_edge, hide_ridge, plate_id),
// hide_crack_grad = rest-space gradient of hide_4k_micro's desiccation cracks.
// Chalk packs into deep hide fissures along worn/thin zones and chips/flakes
// cleanly off raised dry hide ridges & flexing hide plates.
fn war_paint_clay_coupled(p: vec3f, dp: mat2x3f, stencil: vec4f, pressure: f32,
                          rub: f32, flex: f32, hide_crack: vec4f,
                          hide_crack_grad: vec3f, seed: u32) -> ClayPaint {
    if pressure<=0. || stencil.x < -10. { return ClayPaint(); }
    let fp_major = sm_fp_major(dp);
    let hide_trench = hide_crack.x;
    let hide_edge = hide_crack.y;
    let hide_ridge = hide_crack.z;
    let hide_plate = hide_crack.w;

    let wash = bcc_noise(p/8.9,seed);
    let load = vec4f(wash.x,wash.yzw/8.9);
    // Fibres of dragged mineral paste run downhill with ragged chipped edges.
    let scale = vec3f(.61,.29,.47);
    let k = sm_band_keep(sm_fp_major(mat2x3f(dp[0]*scale,dp[1]*scale)),.36,1.35);
    let drag = bcc_noise(p*scale,seed+3u);
    let streak = k*vec4f(drag.x,drag.yzw*scale);
    // Coarse granular gypsum-chalk grit & pinhole relief break up putty smoothness at 4K.
    let k_grit = sm_band_keep(fp_major,.38,1.55);
    var grit = vec4f(0);
    if k_grit>0. {
        let g = bcc_noise(p/1.42,seed+19u);
        grit = k_grit*vec4f(g.x,g.yzw/1.42);
    }
    let fine = sm_band_keep(fp_major,.15,.62);
    var grain = vec4f(0);
    if fine>0. {
        let dust = bcc_noise(p/.44,seed+7u);
        grain = fine*vec4f(dust.x,dust.yzw/.44);
    }
    let edge = stencil+2.75*load+1.85*streak+.75*grit+.55*grain;
    let width = .48+.46*length(transpose(dp)*edge.yzw);
    let t = saturate(.5+.5*edge.x/width);
    if t<=0. { return ClayPaint(); }
    let pad = t*t*(3.-2.*t);
    // Cap edge slope so paint borders read as crisp 0.1 mm brittle chalk flakes,
    // never thick puffy marshmallow pillows along the nostril or cheeks.
    let raw_edge_slope = (3.*t*(1.-t)/width)*edge.yzw;
    let edge_slope = raw_edge_slope*inverseSqrt(max(1.,dot(raw_edge_slope,raw_edge_slope)/1.44));
    let thick = smoothstep(.5,9.5,edge.x);

    // Couple mineral flaking tightly to deep hide fissures, brow creases &
    // dragged palm streaks rather than isolated scattered grey dots.
    let flake_q = p*vec3f(.24,.13,.20)+.55*vec3f(streak.x,load.x,-streak.x);
    let chip_field = bcc_noise(flake_q,seed+31u);
    let palm_chips = smoothstep(.42,.78,chip_field.x+.55*hide_trench+.40*hide_edge+.45*flex+.28*streak.x)*thick;
    let pinhole = smoothstep(.66,.92,grit.x+.30*grain.x)*k_grit;
    let wear = .30*streak-.22*grain-.20*load+.24*grit;
    let plate_flake = .28*hide_edge+.18*hide_ridge+.22*(hide_plate-.5);
    let w = saturate((wear.x+rub+plate_flake+.14*(1.-thick)-.46)/.44);
    let intact = (1.-w*w*(3.-2.*w))*(1.-.64*palm_chips)*(1.-.12*pinhole);
    let worn_slope = (-6.*w*(1.-w)/.44)*wear.yzw - .45*palm_chips*(chip_field.yzw*vec3f(.24,.13,.20));

    // Couple dried clay fracturing directly to hide_4k_micro's desiccation
    // cracks, keeping secondary shrinkage splits tight and crusty.
    let crust = bcc_noise(p/5.1,seed+11u);
    let joint = vec4f(5.1*crust.x,crust.yzw)+.56*streak+.16*grit+.14*grain;
    let d = joint*inverseSqrt(max(.25,dot(joint.yzw,joint.yzw)));
    let breakup = bcc_noise(p/13.7,seed+47u).x;
    let broken = smoothstep(.10,.50,breakup+.35*load.x+.72*flex);
    let split = clay_fissure(d,dp,.072+.062*flex);
    let branch = clay_fissure(1.42*streak+.18*grain,dp,.048);
    let strength = (.30+.60*thick)*smoothstep(-.42,.34,load.x+.68*flex);
    let join = max(flex,1.-smoothstep(.22,1.38,abs(d.x)));

    let split_follow = (.24+.76*max(flex,broken))*(.42+.58*thick);
    let hide_split = saturate(hide_trench*split_follow*1.12);
    let local_split = (.04+.96*broken)*strength*split.x*.22+.11*join*k*branch.x;
    let fracture_x = saturate(max(hide_split,local_split)+.22*hide_split*local_split);
    let fracture_grad = split_follow*hide_crack_grad
                      + (.04+.96*broken)*strength*.22*split.yzw
                      + .11*join*k*branch.yzw;

    let buckle = smoothstep(.56,.94,flex+.24*hide_edge)*smoothstep(-.26,.46,streak.x+.34*load.x);
    let retained = (1.-fracture_x)*(1.-.84*buckle);
    let chip = intact*retained;
    let sheet_deposit = pressure*pad*chip;

    // Chalky mineral dust packs tightly into deep hide creases & fissures.
    let pack_margin = smoothstep(-2.4,2.6,edge.x);
    let scraped = saturate((1.-intact)+.52*(1.-thick));
    let packed = pressure*pack_margin*smoothstep(.16,.66,hide_trench)
               *scraped*(1.-.52*flex)*(.56+.44*smoothstep(-.4,.4,load.x));
    let deposit = max(sheet_deposit,.88*packed);
    let pack_share = saturate((deposit-sheet_deposit)/max(.001,deposit));

    let dry = saturate(.56+.34*load.x+.26*streak.x+.28*grit.x+.24*grain.x+.16*thick+.12*hide_edge);
    let coverage = saturate(deposit*(.82+.14*thick+.08*dry));

    // Thin crisp 0.09-0.14 mm dry mineral chalk crust with directional palm-drag tooth.
    let paste = .092+.036*load.x+.034*streak.x+.024*grit.x+.012*grain.x;
    let grain_slope = .036*load.yzw+.042*streak.yzw+.050*grit.yzw+.024*grain.yzw;
    let chip_slope = retained*worn_slope-intact*(1.-.84*buckle)*fracture_grad;
    let sheet_grad = sheet_deposit*grain_slope+paste*pressure*(chip*edge_slope+pad*chip_slope);
    let gradient = mix(sheet_grad,.34*hide_crack_grad,pack_share);
    let variance = deposit*deposit*(.0014*(1.-fine*fine)+.0011*(1.-k_grit*k_grit)+.00052*(1.-k*k));

    // Weathered bone-white mineral gypsum/chalk pigment calibrated to film
    // 00:06/00:55/01:52 — ultra-matte thick impasto over dark charcoal-slate hide.
    let ash = mix(vec3f(.178,.174,.164),vec3f(.358,.350,.332),dry);
    let crust_var = .90+.10*thick+.08*grit.x-.18*fracture_x;
    let color = ash*crust_var*mix(1.,.74,pack_share);
    return ClayPaint(coverage,color,clamp(.90+.08*dry,.90,.98),paste*deposit,gradient,variance);
}

// Backward-compatible wrapper when no substrate desiccation crack field is passed.
fn war_paint_clay(p: vec3f, dp: mat2x3f, stencil: vec4f, pressure: f32,
                  rub: f32, flex: f32, seed: u32) -> ClayPaint {
    return war_paint_clay_coupled(p,dp,stencil,pressure,rub,flex,vec4f(0),vec3f(0),seed);
}
