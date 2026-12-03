{{VIEW_SRC}}

@group(3) @binding(0) var {{COLOR_SRC}}: texture_2d<f32>;
@group(3) @binding(1) var GlowX: texture_2d<f32>;
// The resolve pairs color with depth. The display pairs color with halation.
@group(3) @binding(1) var SceneDepth: texture_depth_2d;
@group(1) @binding(1) var<storage, read> StormLut: array<u32>;

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let uv = vec2f(f32((i << 1u) & 2u),f32(i & 2u));
    return vec4f(uv*2.-1.,0,1);
}

fn signal(p: vec2i) -> f32 {
    let hi = vec2i(textureDimensions({{COLOR_SRC}}))-1;
    let a = textureLoad({{COLOR_SRC}},clamp(p,vec2i(0),hi),0).a;
    let b = textureLoad({{COLOR_SRC}},clamp(p+vec2i(1,0),vec2i(0),hi),0).a;
    let c = textureLoad({{COLOR_SRC}},clamp(p+vec2i(0,1),vec2i(0),hi),0).a;
    let d = textureLoad({{COLOR_SRC}},clamp(p+vec2i(1,1),vec2i(0),hi),0).a;
    return (a+b+c+d)*.25;
}

@fragment fn blur_emission(@builtin(position) p: vec4f) -> @location(0) vec4f {
    let xy = 2*vec2i(p.xy);
    let scale = f32(textureDimensions({{COLOR_SRC}}).x)/1024.;
    let radius = vec3f(1.8,6.,16.)*scale;
    let weights = array(.307,.221,.099,.026);
    var spread = vec3f(signal(xy))*weights[0];
    for(var i=1u;i<4u;i++) {
        let offset = vec3i(round(radius*f32(i)));
        spread += weights[i]*vec3f(
            signal(xy+vec2i(offset.x,0))+signal(xy-vec2i(offset.x,0)),
            signal(xy+vec2i(offset.y,0))+signal(xy-vec2i(offset.y,0)),
            signal(xy+vec2i(offset.z,0))+signal(xy-vec2i(offset.z,0)));
    }
    return vec4f(spread,1);
}

fn glow(p: vec2i) -> vec3f {
    return textureLoad(GlowX,clamp(p,vec2i(0),vec2i(textureDimensions(GlowX))-1),0).rgb;
}

fn lut(p: vec3u) -> vec3f {
    let rgb = StormLut[(p.x*65u+p.y)*65u+p.z];
    return vec3f(vec3u(rgb & 1023u,(rgb >> 10u) & 1023u,(rgb >> 20u) & 1023u))/1023.;
}

fn grade(c: vec3f) -> vec3f {
    let coordinate = 64.*log(1.+12.*clamp(c,vec3f(0),vec3f(32.)))/log(385.);
    let i = vec3u(coordinate);
    let j = min(vec3u(64),i+1u);
    let f = fract(coordinate);
    let a = mix(lut(i),lut(vec3u(i.xy,j.z)),f.z);
    let b = mix(lut(vec3u(i.x,j.y,i.z)),lut(vec3u(i.x,j.y,j.z)),f.z);
    let c0 = mix(lut(vec3u(j.x,i.yz)),lut(vec3u(j.x,i.y,j.z)),f.z);
    let d = mix(lut(vec3u(j.xy,i.z)),lut(j),f.z);
    return mix(mix(a,b,f.y),mix(c0,d,f.y),f.x);
}

fn far_focus(p: vec2i, size: vec2f) -> vec3f {
    let sample_color = textureLoad({{COLOR_SRC}},p,0).rgb;
    let depth = textureLoad(SceneDepth,p,0);
    let z = NEAR*FAR/(FAR-depth*(FAR-NEAR));
    if z < 20. { return sample_color; }
    let lens = Lens[0];
    let radius = size.y*lens.right.w/max(.002,2.*lens.forward.w)*
        max(0.,1./max(.1,lens.up.w)-1./z)*smoothstep(20.,27.,z);
    if radius < .8 { return sample_color; }
    let taps = array(vec2f(-.91,.17),vec2f(-.54,-.64),vec2f(.06,-.93),vec2f(.68,-.52),
                     vec2f(.86,.26),vec2f(.48,.77),vec2f(-.25,.87),vec2f(-.35,.22),
                     vec2f(.30,.33),vec2f(.26,-.34),vec2f(-.27,-.29));
    var sum = sample_color;
    var weight = 1.;
    for (var i=0u;i<11u;i++) {
        let uv = clamp(p+vec2i(round(radius*taps[i])),vec2i(0),vec2i(size)-1);
        let neighbor = textureLoad(SceneDepth,uv,0);
        // Preserve the foreground contour while letting the distant silhouettes soften.
        let w = step((1.-NEAR/20.)*FAR/(FAR-NEAR),neighbor);
        sum += w*textureLoad({{COLOR_SRC}},uv,0).rgb;
        weight += w;
    }
    return sum/weight;
}

@fragment fn resolve_marsh(@builtin(position) p: vec4f) -> @location(0) vec4f {
    let size = vec2f(textureDimensions({{COLOR_SRC}}));
    let xy = 2 * vec2i(p.xy);
    let taps = array(vec2i(0), vec2i(1,0), vec2i(0,1), vec2i(1));
    var radiance = vec3f(0);
    var energy = 0.;
    var weight = 0.;
    for (var i = 0u; i < 4u; i++) {
        let q = xy + taps[i];
        let sample_color = far_focus(q, size);
        // Keep ordinary edge coverage close to a box average. Compress the
        // influence of bright outliers while conserving the emitter signal.
        let w = 1. / (1. + .24 * dot(sample_color, vec3f(.2126,.7152,.0722)));
        radiance += w * sample_color;
        weight += w;
        energy += textureLoad({{COLOR_SRC}},q,0).a;
    }
    return vec4f(radiance / weight, .25 * energy);
}

@fragment fn display(@builtin(position) p: vec4f) -> @location(0) vec4f {
    let size = vec2f(textureDimensions({{COLOR_SRC}}));
    let xy = vec2i(p.xy*.5);
    let radius = vec3f(1.8,6.,16.)*(size.x/2048.);
    let weights = array(.307,.221,.099,.026);
    var spread = glow(xy)*weights[0];
    for(var i=1u;i<4u;i++) {
        let offset = vec3i(round(radius*f32(i)));
        spread += weights[i]*vec3f(
            glow(xy+vec2i(0,offset.x)).r+glow(xy-vec2i(0,offset.x)).r,
            glow(xy+vec2i(0,offset.y)).g+glow(xy-vec2i(0,offset.y)).g,
            glow(xy+vec2i(0,offset.z)).b+glow(xy-vec2i(0,offset.z)).b);
    }
    let spill = spread.r*vec3f(.155,.091,.032)+spread.g*vec3f(.114,.052,.014)+spread.b*vec3f(.064,.020,.004);
    let hdr = textureLoad({{COLOR_SRC}},vec2i(p.xy),0).rgb+spill;
    let uv = 2.*p.xy/size-1.;
    let vignette = 1.-.125*pow(min(dot(uv,uv)*.66,1.),1.55);
    let display_rgb = grade(hdr*vignette);
    // The sRGB attachment applies the final display transfer.
    let linear = select(display_rgb/12.92,pow((display_rgb+.055)/1.055,vec3f(2.4)),display_rgb>vec3f(.04045));
    return vec4f(linear,1);
}
