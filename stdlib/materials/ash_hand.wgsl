// SPDX-License-Identifier: Apache-2.0
//@import "../noise/bcc_field.wgsl"
// Palm and five dragged prints in the local XY plane, in millimetres.
// The consumer supplies the transfer pressure and sweat on the receiving hide.
struct AshPrint {
    coverage: f32,
    color: vec3f,
    gradient: vec3f,
    alpha: f32,
}

fn ash_drag(p: vec2f, start: vec2f, end: vec2f, widths: vec2f) -> f32 {
    let axis = end-start;
    let t = saturate(dot(p-start,axis)/dot(axis,axis));
    return mix(widths.x,widths.y,t)-length(p-mix(start,end,t));
}

fn ash_hand_distance(p: vec2f) -> f32 {
    let palm = (p-vec2f(-6,353))/vec2f(45,39);
    var d = (1.-length(palm))*39.;
    d = max(d,ash_drag(p,vec2f(-36,353),vec2f(-63,297),vec2f(10,4)));
    d = max(d,ash_drag(p,vec2f(-14,336),vec2f(-45,263),vec2f(8,5.7)));
    d = max(d,ash_drag(p,vec2f(4,327),vec2f(-30,247),vec2f(7.4,5.1)));
    d = max(d,ash_drag(p,vec2f(10,324),vec2f(26,254),vec2f(7.3,4.4)));
    d = max(d,ash_drag(p,vec2f(27,353),vec2f(55,301),vec2f(8.4,5.1)));
    return d;
}

fn ash_hand(p: vec3f, pressure: f32, wear: f32, fp: f32) -> AshPrint {
    let warp = bcc_noise(p/8.8,431u);
    let edge = bcc_noise(p*vec3f(.54,.31,.48),433u);
    let grains = bcc_noise(p/.76,439u);
    let keep = 1.-smoothstep(.24,.76,fp);
    let q = p.xy+vec2f(2.7*warp.x,1.6*edge.x);
    let width = ash_hand_distance(q)+2.5*edge.x+1.42*grains.x*keep;
    let contact = smoothstep(-1.5-fp,1.6+fp,width)*pressure;
    // Shrinkage breaks only the thicker deposit. A partial flake
    // reveals a strip of the original sweat film along the fracture.
    let slab = bcc_noise((p+.67*edge.x)/4.1,443u);
    let fault = slab.x+.126*grains.x*keep;
    let filter_mm = max(.06,fp);
    let line = 1.-smoothstep(.009,.039+.24*filter_mm,abs(fault));
    let crack = line*min(1.,.21/filter_mm)*smoothstep(-.34,.33,warp.x);
    let dry = smoothstep(-.7,.48,edge.x+.65*grains.x+.43*warp.x);
    let loss = smoothstep(.47,.89,wear+.35*edge.x-.32*grains.x);
    let loaded = smoothstep(1.6,11.,width);
    let coverage = contact*saturate(.78+.28*loaded+.27*dry-.84*loss-.94*crack);
    let chalk = mix(vec3f(.36,.335,.285),vec3f(.78,.766,.70),.28+.58*dry+.14*loaded);
    let slope = .12*edge.yzw+.16*grains.yzw*keep+.56*slab.yzw*sign(fault)*crack;
    return AshPrint(coverage,chalk,slope,mix(.65,.85,dry));
}
