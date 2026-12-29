// SPDX-License-Identifier: Apache-2.0
// Linear HDR. Evaluate planes and eyes where the optical hit is available.
// Finish with the visible wet layer and premultiplied groom before bloom.
// Depth is in mm. Normals, view and light directions share the head frame.
const STYL_SKIN = 1u;
const STYL_EYE = 2u;
const STYL_ORAL = 3u;
const STYL_LUMA = vec3f(.2126,.7152,.0722);

struct STYL_Params {
    style_mix: f32,
    ramp: vec4f, // shadow and light thresholds, feather, shadow value
    sss: vec4f,  // coral gain, shadow and light widths, midtone value
    hair: vec4f, // primary and secondary gains, primary exponent, zigzag amplitude
    ink: vec3f,  // relative depth threshold, opacity, reference distance
}

fn styl_preset(mode: u32) -> STYL_Params {
    return STYL_Params(select(0.,1.,mode==1u),vec4f(.08,.58,.035,.42),
        vec4f(.52,.115,.055,.72),vec4f(.90,.44,56,.075),vec3f(.022,.88,950));
}

// The ramp sees the *signed* key cosine and its real shadow. Quantizing
// reflected luminance instead would assign dark skin to perpetual shade.
fn styl_eval_facial_planes(albedo: vec3f, n: vec3f, view: vec3f, key: vec3f, rim: vec3f,
                           visibility: vec2f, lip: f32, p: STYL_Params) -> vec3f {
    let m = dot(n,key);
    let t = p.ramp.xy;
    let effective = mix(min(m,t.x-.22),m,smoothstep(.12,.85,visibility.x));
    let split = smoothstep(t-p.ramp.z,t+p.ramp.z,vec2f(effective));
    let value = mix(mix(p.ramp.w,p.sss.w,split.x),1.,split.y);
    let y_a = dot(albedo,STYL_LUMA);
    let mu_skin = smoothstep(.06,.42,y_a);
    let shadow = mix(vec3f(.69,.64,.91),vec3f(.77,.72,.97),mu_skin);
    let tint = mix(shadow,vec3f(1.07,1.,.94),.72*split.x+.28*split.y);
    // A wider scatter tail in shadow keeps the lit edge of the band sharp.
    let width = select(p.sss.y,p.sss.z,effective>=t.x);
    let x = (effective-t.x)/width;
    let coral = mix(vec3f(.95,.24,.10),vec3f(1.,.34,.22),mu_skin);
    let glow = albedo*clamp(.18/max(y_a,.0001),1.,2.5);
    let band = glow*coral*(p.sss.x*exp(-.5*x*x));
    let edge = (1.-smoothstep(.30,.38,dot(n,view)))*smoothstep(.02,.36,dot(n,rim))*visibility.y;
    // Localize the white accent to the key-facing lip roll.
    let h = (key+view)*inverseSqrt(max(1e-8,dot(key+view,key+view)));
    let shine = lip*visibility.x*smoothstep(.967,.988,dot(n,h));
    return albedo*tint*value+band+vec3f(1.05,.84,.72)*(.14*edge+.24*shine);
}

// iris is the refracted coordinate in limbus radii. Use actual aperture
// coverage and HDR glints, so no sparkle can appear behind a closing lid.
fn styl_eval_eye(hdr: vec3f, iris: vec2f, iris_weight: f32, pupil: f32, reflection: f32) -> vec4f {
    let y = dot(hdr,STYL_LUMA);
    let r = length(iris);
    let lit = smoothstep(.18,.34,y);
    let sclera = mix(vec3f(.46,.43,.55),vec3f(.94,.91,.91),lit);
    let white = mix(.66*hdr+.34*sclera,sclera,.54*lit)*smoothstep(0.,.11,y);
    let color = max(vec3f(0),mix(vec3f(y),hdr,1.45));
    let crescent = smoothstep(.20,.64,-iris.y)*(1.-smoothstep(.78,.94,r));
    let jewel = color*(.86+.62*smoothstep(.04,.24,y)+1.25*crescent);
    let plum = vec3f(.013,.008,.021);
    let annulus = smoothstep(pupil-.035,pupil+.035,r)*(1.-smoothstep(.86,.97,r));
    let iris_rgb = mix(plum,max(jewel,plum),annulus)*smoothstep(0.,.002,y);
    let tissue = mix(white,iris_rgb,iris_weight);
    // A pale iris or sclera alone cannot trigger a catchlight. Return
    // its mask separately to keep the ink off the reflected rectangles.
    let hot = smoothstep(.16,.40,min(y,reflection));
    return vec4f(max(tissue,hdr*hot)+vec3f(.52,.56,.62)*hot,hot);
}

// Octahedral encoding fits a whole macro normal in two unused half channels.
// Use a nonzero sign on the axes to keep the negative pole distinct.
fn styl_pack_normal(n: vec3f) -> vec2f {
    let q = n.xy/max(dot(abs(n),vec3f(1)),1e-6);
    return select(q,(1.-abs(q.yx))*select(vec2f(-1),vec2f(1),q>=vec2f(0)),n.z<0.);
}

fn styl_normal(q: vec2f) -> vec3f {
    let z = 1.-dot(abs(q),vec2f(1));
    let xy = q-select(vec2f(-1),vec2f(1),q>=vec2f(0))*max(0.,-z);
    return normalize(vec3f(xy,z));
}

// Guide = unit normal + linear forward depth. The farther side of a step
// cannot lay a second contour outside the foreground. No pore normals enter.
fn styl_ink_edge(center: vec4f, neighbor: vec4f, different: bool, p: STYL_Params) -> f32 {
    let dz = (neighbor.w-center.w)/max(center.w,1.);
    let depth = smoothstep(.18*p.ink.x,p.ink.x,dz);
    let crease = smoothstep(.085,.28,1.-dot(center.xyz,neighbor.xyz));
    let front = 1.-smoothstep(.18*p.ink.x,p.ink.x,-dz);
    return max(depth,front*max(.82*crease,select(0.,.88,different)));
}

fn styl_ink_color(tissue: u32, albedo_y: f32) -> vec3f {
    switch tissue {
        case STYL_EYE: { return vec3f(.032,.020,.034); }
        case STYL_ORAL: { return vec3f(.18,.064,.057); }
        default: {
            return mix(vec3f(.085,.024,.019),vec3f(.200,.055,.038),smoothstep(.06,.42,albedo_y));
        }
    }
}

// Tangent sidecar xy is encoded as t*0.5+0.5 before unsigned half packing.
// Without it, form a 3x3 Sobel structure tensor from four overlapping
// 2x2 gradients. Summing outer products preserves opposing strand edges.
fn styl_hair_tangent(sidecar: vec4f, pixel: vec2i, last: vec2i,
                     fibers: texture_2d<f32>, coils: texture_2d<f32>) -> vec4f {
    if sidecar.w>0. {
        return vec4f(2.*sidecar.xy-1.,clamp(sidecar.z,-.55,.55),saturate(sidecar.w));
    }
    var sample_y: array<f32,9>;
    for (var i=0;i<9;i++) {
        let q = clamp(pixel+vec2i(i%3,i/3)-1,vec2i(0),last);
        let a = textureLoad(fibers,q,0);
        let b = textureLoad(coils,q,0);
        let hair = a+(1.-saturate(a.w))*b;
        // Include opacity so the silhouette of near-black hair has direction.
        sample_y[i] = dot(hair,vec4f(STYL_LUMA,.10));
    }
    var j = vec3f(0);
    var sobel = vec2f(0);
    for (var i=0;i<4;i++) {
        let k = i+i/2;
        let d = sample_y[k+4]-sample_y[k];
        let e = sample_y[k+1]-sample_y[k+3];
        let g = vec2f(d+e,d-e);
        sobel += g;
        j += g.xxy*g.xyy;
    }
    // Give the whole-window direction equal weight to the four
    // quadrants when the gradients agree.
    j += .25*sobel.xxy*sobel.xyy;
    let axis = vec2f(j.x-j.z,2.*j.y);
    let gap = length(axis);
    let coherence = gap/(j.x+j.z+.0001);
    // Minor eigenvector. Choose the longer row to avoid cancellation.
    let t = select(vec2f(gap-axis.x,-axis.y),vec2f(-axis.y,gap+axis.x),axis.x>=0.);
    return vec4f(t*inverseSqrt(max(dot(t,t),1e-16)),0,coherence);
}

struct STYL_Inputs {
    cel: vec3f,
    tissue: u32, // zero marks uncovered background
    ink_guide: f32, // skin albedo luminance or eye catchlight coverage
    guide: vec4f,
    edge: f32,
    wet: vec4f,
    hair: vec4f,
    tangent: vec4f,
    crown: vec3f, // normal on the groom's head ellipsoid
    key: vec3f,
    view: vec3f,
    screen: mat3x3f, // right, down, forward
}

// The band sits on the head, including locks outside the skin silhouette.
// Use squared alignment so t and -t give identical highlights on a curl.
fn styl_eval_angel_ring(s: STYL_Inputs, p: STYL_Params) -> vec3f {
    let rgb = s.hair.rgb/max(s.hair.w,.0001);
    let y = dot(rgb,STYL_LUMA);
    let value = .024+.055*smoothstep(.054,.078,y)+.16*smoothstep(.145,.19,y)
              + .34*smoothstep(.35,.46,y);
    let chroma = clamp(rgb/max(.018,y),vec3f(.35),vec3f(2.3));
    let base = mix(vec3f(.025,.021,.044),chroma*value,smoothstep(.008,.036,y));
    let n = s.crown;
    let h = (s.key+s.view)*inverseSqrt(max(1e-8,dot(s.key+s.view,s.key+s.view)));
    let u = n.x;
    let zig = p.hair.w*(2.*abs(2.*fract(3.5*u)-1.)-1.);
    let gaps = smoothstep(.14,.38,.5+.5*sin(19.*u+.7*zig));
    let t = s.screen*s.tangent.xyz;
    let tangent = t*inverseSqrt(max(1e-8,dot(t,t)));
    let axis = dot(tangent,h);
    let coherence = s.tangent.w;
    let a = n.y-h.y-.13-zig;
    let b = n.y-h.y-.32-.6*zig;
    let r = pow(saturate(1.-a*a-.12*axis*axis),.5*p.hair.z);
    let trt = pow(saturate(1.-b*b-.16*axis*axis),8.);
    let key = smoothstep(.02,.42,dot(n,s.key))*smoothstep(.12,.34,n.y);
    let primary = smoothstep(.80,.93,r)*(.35+.65*gaps)*smoothstep(.18,.65,coherence);
    let warm = smoothstep(.40,.72,trt)*(.45+.55*coherence);
    let ring = vec3f(1.15,1.08,1.02)*p.hair.x*primary+base*vec3f(1.35,.92,.62)*p.hair.y*warm;
    // Ink the inside of a partially covered lock. Let individual wisps
    // retain their own color as they taper down to subpixel coverage.
    let ink = max(rgb,vec3f(.07))*vec3f(.17,.16,.25);
    let mass = smoothstep(.28,.78,s.hair.w);
    return mix(rgb,mix(ink,base,mass),smoothstep(.10,.32,s.hair.w))+ring*key*mass;
}

fn styl_apply_portrait(base: vec3f, s: STYL_Inputs, p: STYL_Params) -> vec3f {
    if p.style_mix<=0. { return base; }
    var cel = s.cel;
    if s.tissue!=0u {
        let key = dot(s.guide.xyz,s.key);
        let weight = clamp(p.ink.z/max(1.,s.guide.w),.66,1.35)
                   * mix(1.38,.56,smoothstep(.05,.72,key))*(1.-.18*s.guide.y);
        let opacity = select(p.ink.y,.49,s.tissue==STYL_ORAL);
        let protect = select(1.,1.-smoothstep(.06,.25,s.ink_guide),s.tissue==STYL_EYE);
        let ink = opacity*smoothstep(.22,.68,weight*s.edge)*protect;
        cel = mix(cel,styl_ink_color(s.tissue,s.ink_guide),ink);
    }
    cel = s.wet.rgb+(1.-saturate(s.wet.w))*cel;
    if s.hair.w>.0001 {
        cel = mix(cel,styl_eval_angel_ring(s,p),saturate(s.hair.w));
    }
    return mix(base,max(vec3f(0),cel),saturate(p.style_mix));
}
