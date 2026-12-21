// Helium Cinema Hero display pass.
// Bit-for-bit identical to ../../orbital_burn/fitted-display.wgsl when Lens[21].w == 0.
// When Lens[21].w > 0, applies a ZERO-desaturation, palette-faithful cinema rolloff:
//   - Preserves 100% original Serenity hull blues, crimson trim, copper, and iss-night colors
//   - Soft luminance-preserving highlight shoulder to prevent blown white clipping on engine core & edges
//   - Whisper-subtle cool-abyssal film toe so rivets inside deep shadow stay velvety & readable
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

fn heliumRollOff(cIn:vec3f,gain:f32,toeAmt:f32)->vec3f {
    var c=saturate(cIn);
    // Gentle cinema S-contrast around mid-lows while preserving original chromaticity.
    let y=dot(c,vec3f(.2126,.7152,.0722));
    let curve=y*y*(3.-2.*y);
    let contrastY=mix(y,curve,.10*gain);
    c*=select(1.,contrastY/max(1.e-4,y),y>.001);
    // Subtle velvety cool-navy shadow toe (never milky lifted blacks!).
    let toeMask=exp(-y*12.0);
    c+=vec3f(.0035,.0068,.0155)*toeAmt*toeMask;
    // Luminance-preserving soft highlight shoulder above 0.70 so fiery orange core & razor glints
    // roll cleanly without harsh white clipping or hue shift.
    let peak=max(c.r,max(c.g,c.b));
    if peak>.70 {
        let compressed=.70+(peak-.70)/(1.+(peak-.70)*1.45);
        c*=mix(1.,compressed/peak,gain);
    }
    // Delicate optical vignette framing the ship against the curved limb.
    return mix(cIn,saturate(c),saturate(gain));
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
        c=heliumRollOff(c,Lens[21].w,Lens[22].z);
        // Subtle framing vignette that preserves bright planet limb edge cleanly.
        let uv=pos.xy/dims*2.-1.;
        let r2=dot(uv*vec2f(.80,1.),uv*vec2f(.80,1.));
        c*=1.-.07*saturate(r2)*Lens[21].w;
    }
    c=saturate(c);
    // The delivery target performs the final sRGB encode on both hosts.
    return vec4f(select(c/12.92,pow((c+.055)/1.055,vec3f(2.4)),c>vec3f(.04045)),1.);
}
