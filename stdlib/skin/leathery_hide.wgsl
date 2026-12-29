// SPDX-License-Identifier: Apache-2.0
//@import "micro_breakup.wgsl"
// Relief in rest mm. The same 0.18 mm pits cover two pixels at 4K
// portrait scale and about three pixels on a 1K cheek insert.
struct HideSample {
    detail: SM_Breakup,
    oil: f32,
    bruise: f32,
    wear: f32,
}

fn leathery_hide(p: vec3f, fp: f32, oil_zone: f32, tension: f32, seed: u32) -> HideSample {
    let mottling = bcc_noise(p/17.,seed);
    let hide = bcc_noise(p*vec3f(.25,.34,.29),seed+3u);
    let ridge = smoothstep(.07,.62,hide.x);
    let loose = mix(.54,1.25,tension);
    let strain = mix(vec3f(1),vec3f(1.4,.69,1),tension);
    var d = sm_epidermis(p*strain,fp,.84*loose,seed+5u);
    d.gradient *= strain;
    d.gradient += (.087+.218*ridge)*loose*hide.yzw;
    // Two bands of grain below the stretched nodules. Transfer lost
    // slope energy to the GGX widths as each band goes below Nyquist.
    let pitch = vec2f(1.21,.46);
    for (var i=0u;i<2u;i++) {
        let k = sm_band_keep(fp,.31*pitch[i],1.48*pitch[i]);
        let amp = loose*select(.137,.108,i==1u);
        d.variance_trace += 1.17*amp*amp*(1.-k*k);
        if k>0. {
            let cell = bcc_noise(p*strain/pitch[i],seed+17u+i);
            let pit = max(0.,-cell.x);
            d.gradient += k*amp*(.69+1.4*pit)*cell.yzw*strain;
            d.spec_mul *= 1.-.45*k*pit;
            d.height_mm += k*amp*pitch[i]*cell.x;
        }
    }
    d.log_mel_blood = vec2f(.48*mottling.x+.26*hide.x,.76*hide.x-.29*mottling.x);
    let oil = saturate(.27+.44*oil_zone+.26*ridge+.31*mottling.x+.14*hide.x);
    return HideSample(d,oil,saturate(.42+.58*mottling.x+.31*hide.x),ridge);
}
