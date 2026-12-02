// SPDX-License-Identifier: Apache-2.0
{{LIGHT}}
@group(1) @binding(0) var<storage,read> DualExposure: array<vec4f>;
@group(1) @binding(1) var<storage,read> DualAlbedo: array<vec4f>;
@group(1) @binding(2) var<storage,read> DualNormal: array<vec4f>;

fn dual_bytes(bytes: vec3u) -> vec4f {
    // Undo the target's sRGB conversion so the PNG channels carry exact bytes.
    let x = vec3f(bytes)/255.;
    return vec4f(select(x/12.92,pow((x+.055)/1.055,vec3f(2.4)),x>vec3f(.04045)),1);
}
fn dual_half_word(x: f32) -> u32 {
    // Round to even without requesting the optional float16 packing capability.
    let sign = (bitcast<u32>(x)>>16u)&32768u;
    let magnitude = min(65504.,abs(x));
    if magnitude<.00006103515625 {
        let scaled = magnitude*16777216.;
        let whole = u32(scaled);
        let frac = scaled-f32(whole);
        return sign | (whole+u32(frac>.5 || (frac==.5 && (whole&1u)!=0u)));
    }
    let bits = bitcast<u32>(magnitude);
    let rounded = bits+4095u+((bits>>13u)&1u);
    return sign | ((rounded-0x38000000u)>>13u);
}
@fragment fn readout(@builtin(position) pixel: vec4f) -> @location(0) vec4f {
    let i = u32(pixel.y)*frame.size.x+u32(pixel.x);
    if i>=arrayLength(&DualExposure) { return vec4f(0,0,0,1); }
    let exposure = DualExposure[i];
    let inv_count = 1./max(1.,exposure.w);
    let plane = u32(clamp({{PLANE}}(),0.,7.));
    let beauty = exposure.rgb*inv_count;
    if plane==0u { return vec4f({{FILM}}(beauty),1); }
    if plane==7u {
        let count = u32(exposure.w);
        return dual_bytes(vec3u(count&255u,count>>8u,0u));
    }
    var v = beauty;
    if plane>=3u { v = DualAlbedo[i].xyz*inv_count; }
    if plane>=5u {
        let n = DualNormal[i].xyz;
        v = n/max(length(n),1e-8);
    }
    let words = vec3u(dual_half_word(v.x),dual_half_word(v.y),dual_half_word(v.z));
    return dual_bytes((words>>vec3u(8u*((plane-1u)%2u)))&vec3u(255));
}
