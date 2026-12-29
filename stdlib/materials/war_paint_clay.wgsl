// SPDX-License-Identifier: Apache-2.0
//@import "../skin/micro_breakup.wgsl"
// A dry mineral layer over a moving substrate. The stencil can be any
// positive-inside distance in rest mm with its gradient in yzw. Evaluate
// the two materials separately and mix their radiance by coverage.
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

// Upright GNM face, +X is the wearer's left. The thumb clears the right
// temple. Leave daylight between the oblique tracks below the right eye.
// A faint outside impression ends at the temple.
fn clay_hand_mm(p: vec2f) -> vec4f {
    let radii = vec2f(45,34);
    let q = (p-vec2f(-2,359))/radii;
    let r = max(.001,length(q));
    var print = vec4f(34.*(1.-r),-34.*q/(r*radii),0);
    let thumb = clay_drag(p,vec2f(-36,350),vec2f(-63,292),vec2f(10,4.4),-4.);
    let socket = clay_drag(p,vec2f(-23,338),vec2f(-52,260),vec2f(8.4,5.8),2.3);
    let bridge = clay_drag(p,vec2f(-4,333),vec2f(-32,246),vec2f(7.2,5.4),7.2);
    let cheek = clay_drag(p,vec2f(15,332),vec2f(29,249),vec2f(13,5.9),-3.8);
    let jaw = clay_drag(p,vec2f(37,349),vec2f(54,288),vec2f(7.2,2.1),7.);
    print = clay_union(print,thumb);
    print = clay_union(print,socket);
    print = clay_union(print,bridge);
    print = clay_union(print,cheek);
    return clay_union(print,jaw);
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

// dp spans a pixel on the receiving rest surface. pressure is contact
// during application, rub is later abrasion, flex is local crease strain.
// These controls are in [0,1]. Slow anatomical masks are locally constant.
fn war_paint_clay(p: vec3f, dp: mat2x3f, stencil: vec4f, pressure: f32,
                  rub: f32, flex: f32, seed: u32) -> ClayPaint {
    if pressure<=0. || stencil.x < -9. { return ClayPaint(); }
    let fp_major = sm_fp_major(dp);
    let wash = bcc_noise(p/8.9,seed);
    let load = vec4f(wash.x,wash.yzw/8.9);
    // Fibres of the dragged paste run downhill, with chips breaking the
    // edge across the stroke. Carry the gradients through the entire die.
    let scale = vec3f(.61,.29,.47);
    let k = sm_band_keep(sm_fp_major(mat2x3f(dp[0]*scale,dp[1]*scale)),.36,1.35);
    let drag = bcc_noise(p*scale,seed+3u);
    let streak = k*vec4f(drag.x,drag.yzw*scale);
    let fine = sm_band_keep(fp_major,.175,.72);
    var grain = vec4f(0);
    if fine>0. {
        let dust = bcc_noise(p/.54,seed+7u);
        grain = fine*vec4f(dust.x,dust.yzw/.54);
    }
    let edge = stencil+2.85*load+1.86*streak+.78*grain;
    let width = .66+.54*length(transpose(dp)*edge.yzw);
    let t = saturate(.5+.5*edge.x/width);
    if t<=0. { return ClayPaint(); }
    let pad = t*t*(3.-2.*t);
    let edge_slope = (3.*t*(1.-t)/width)*edge.yzw;
    let thick = smoothstep(.5,10.,edge.x);

    // Rubbing and sweat remove whole flakes from the high spots. The
    // ochre undercoat and the outer chalk share a broken, raised edge.
    let wear = .36*streak-.27*grain-.24*load;
    let w = saturate((wear.x+rub+.16*(1.-thick)-.39)/.51);
    let intact = 1.-w*w*(3.-2.*w);
    let worn_slope = (-6.*w*(1.-w)/.51)*wear.yzw;

    // Two scales of shrinkage. Secondary splits terminate near a
    // primary fault or follow an expression crease through the palm.
    let crust = bcc_noise(p/4.7,seed+11u);
    let joint = vec4f(4.7*crust.x,crust.yzw)+.58*streak+.14*grain;
    let d = joint*inverseSqrt(max(.25,dot(joint.yzw,joint.yzw)));
    let breakup = bcc_noise(p/13.7,seed+47u).x;
    let broken = smoothstep(-.12,.32,breakup+.31*load.x+.58*flex);
    let split = clay_fissure(d,dp,.064+.056*flex);
    let branch = clay_fissure(1.42*streak+.18*grain,dp,.051);
    let strength = (.37+.61*thick)*smoothstep(-.55,.29,load.x+.66*flex);
    let join = max(flex,1.-smoothstep(.22,1.48,abs(d.x)));
    let fracture = (.19+.81*broken)*strength*split+.34*join*k*branch;
    let buckle = smoothstep(.58,.96,flex)*smoothstep(-.31,.46,streak.x+.34*load.x);
    let retained = (1.-saturate(fracture.x))*(1.-.91*buckle);
    let chip = intact*retained;
    let deposit = pressure*pad*chip;
    let dry = saturate(.54+.42*load.x+.32*streak.x+.29*grain.x+.16*thick);
    let coverage = deposit*(.67+.22*thick+.11*dry);

    // Height is in mm. Differentiate the deposit, not the pigment.
    // Keep the raised margin even where a thin smear is translucent.
    let paste = .19+.052*load.x+.037*streak.x+.012*grain.x;
    let grain_slope = .052*load.yzw+.037*streak.yzw+.012*grain.yzw;
    let chip_slope = retained*worn_slope-intact*(1.-.91*buckle)*fracture.yzw;
    let gradient = deposit*grain_slope+paste*pressure*(chip*edge_slope+pad*chip_slope);
    let variance = deposit*deposit*(.00058*(1.-fine*fine)+.00034*(1.-k*k));
    let ash = mix(vec3f(.137,.143,.139),vec3f(.315,.332,.326),dry);
    let color = ash*(.90+.10*thick-.19*saturate(fracture.x));
    return ClayPaint(coverage,color,.70+.15*dry,paste*deposit,gradient,variance);
}
