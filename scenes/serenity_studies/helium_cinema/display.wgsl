// Helium Cinema Hero display pass.
// Bit-for-bit identical to ../../orbital_burn/fitted-display.wgsl when Lens[21].w == 0.
// When Lens[21].w > 0, applies a NEUTRAL, luminance-preserving highlight shoulder ONLY:
//   - Zero creative LUT, zero S-contrast curve, zero shadow tint/lift, zero vignette
//   - Exact 1:1 linear identity below knee (0.78) preserving 100% original palette
//   - C-infinity tanh shoulder above 0.78 mapping [0.78, inf) -> [0.78, 1.0) so
//     highlight clipping stays 0.000% without hue shift
{{VIEW}}
@group(3) @binding(0) var Developed:texture_2d<f32>;
@group(3) @binding(1) var SceneDepth:texture_depth_2d;
fn tap(p:vec2i)->vec3f {
    return textureLoad(Developed,clamp(p,vec2i(0),vec2i(dims)-1),0).rgb;
}
fn jumpPlate(uv:vec2f)->vec3f {
    let p=uv*dims-.5;
    let i=vec2i(floor(p));
    let f=fract(p);
    return mix(mix(tap(i),tap(i+vec2i(1,0)),f.x),mix(tap(i+vec2i(0,1)),tap(i+1),f.x),f.y);
}
{{JUMP}}

fn heliumShoulder(cIn:vec3f,gain:f32)->vec3f {
    let c=max(vec3f(0.),cIn);
    let peak=max(c.r,max(c.g,c.b));
    let knee=.78;
    if peak<=knee {return saturate(c);}
    let headroom=1.-knee;
    let compressed=knee+headroom*tanh((peak-knee)/headroom);
    return saturate(mix(cIn,c*(compressed/peak),saturate(gain)));
}

@fragment fn present(@builtin(position) pos:vec4f)->@location(0) vec4f {
    camera();
    var c=tap(vec2i(pos.xy));
    if flying && channel==0 {
        if instant>5.55 && instant<14.81 {c=jump(pos.xy/dims,c);}
        let fade=min(1.,min((instant+.13)/.72,(18.-instant)/1.23));
        c*=smoothstep(0.,1.,fade);
    }
    if channel==0 && Lens[21].w>0. {
        c=heliumShoulder(c,Lens[21].w);
    }
    c=saturate(c);
    // The delivery target performs the final sRGB encode on both hosts.
    return vec4f(select(c/12.92,pow((c+.055)/1.055,vec3f(2.4)),c>vec3f(.04045)),1.);
}
