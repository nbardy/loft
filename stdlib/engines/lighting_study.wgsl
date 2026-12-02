{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{SURFACE}}
{{LIBRARY}}

@group(1) @binding(0) var DfgLut: texture_2d<f32>;

const STUDY_EPS = .00003; // 30 µm geometric hit tolerance
const STUDY_BALL = vec3f(-.049,.048,0.);
const STUDY_RIDGE = vec3f(.043,.014,.047);
const STUDY_EAR = vec3f(.041,0.,-.022);
const STUDY_EAR_HEIGHT = .079;
const STUDY_TAPER = .10;

// Each plane is dot(n,p) <= w. The ear measures 18.8 mm at the base
// and 3 mm at the tip. The same planes define the light's interior path.
const STUDY_EAR_PLANES = array(
    vec4f(1,0,0,.024), vec4f(-1,0,0,.024),
    vec4f(0,1,0,STUDY_EAR_HEIGHT), vec4f(0,-1,0,0),
    vec4f(0,STUDY_TAPER,1,.0015+STUDY_TAPER*STUDY_EAR_HEIGHT),
    vec4f(0,STUDY_TAPER,-1,.0015+STUDY_TAPER*STUDY_EAR_HEIGHT)
);

fn study_ear(p: vec3f) -> f32 {
    var d = -1.;
    for (var i=0u; i<6u; i++) {
        let plane = STUDY_EAR_PLANES[i];
        d = max(d,(dot(plane.xyz,p)-plane.w)*inverseSqrt(dot(plane.xyz,plane.xyz)));
    }
    return d;
}
fn study_distances(p: vec3f) -> vec3f {
    let q = abs(p-STUDY_RIDGE)-vec3f(.031,.010,.012);
    let ridge = length(max(q,vec3f(0)))+min(max(q.x,max(q.y,q.z)),0.)-.004;
    return vec3f(length(p-STUDY_BALL)-.048,ridge,study_ear(p-STUDY_EAR));
}
fn study_distance(p: vec3f) -> f32 {
    let d = study_distances(p);
    return min(d.x,min(d.y,d.z));
}
fn study_normal(p: vec3f) -> vec3f {
    let e = vec2f(STUDY_EPS,0);
    return normalize(vec3f(
        study_distance(p+e.xyy)-study_distance(p-e.xyy),
        study_distance(p+e.yxy)-study_distance(p-e.yxy),
        study_distance(p+e.yyx)-study_distance(p-e.yyx)));
}

// All three solids fit in a 115 mm bounding sphere. Both camera and
// shadow rays use the same conservative field. The floor is analytic.
fn study_trace(o: vec3f, w: vec3f, limit: f32, steps: u32) -> f32 {
    let q = o-vec3f(0,.045,0);
    let b = dot(q,w);
    let h = b*b-dot(q,q)+.115*.115;
    if h<0. { return limit; }
    let r = sqrt(h);
    let end = min(limit,-b+r);
    var t = max(0.,-b-r);
    for (var i=0u; i<steps && t<end; i++) {
        let d = study_distance(o+t*w);
        if d<STUDY_EPS { return t; }
        t += d;
    }
    return limit;
}
fn study_visible(o: vec3f, w: vec3f) -> f32 {
    return select(0.,1.,study_trace(o,w,.25,32u)==.25);
}

struct StudyLight {
    axis: vec3f,
    half_size: vec2f, // tangent of angular half-width and half-height, zero for delta
    flux: vec3f, // incident RGB irradiance on a face aimed at the source
    radiance: vec3f,
}
struct StudyRig {
    lights: array<StudyLight,2>,
    sky: vec3f, // linear radiance near the horizon
    zenith: vec3f, // extra radiance towards +Y
    bounce: vec3f, // lower hemisphere or floor-reflected radiance
    skybreak: f32,
}
fn study_light(azimuth: f32, elevation: f32, half_size: vec2f, color: vec3f, energy: f32) -> StudyLight {
    let a = radians(azimuth);
    let e = radians(elevation);
    let axis = vec3f(sin(a)*cos(e),sin(e),cos(a)*cos(e));
    let flux = energy*color/max(1e-6,op_luma(color));
    // Projected solid angle of the origin-centred tangent-plane rectangle.
    let r = sqrt(1.+half_size*half_size);
    let projected = 2.*dot(half_size/r,atan(half_size.yx/r));
    return StudyLight(axis,half_size,flux,flux/max(1e-6,projected));
}
fn study_rig(id: u32) -> StudyRig {
    switch id {
        case 0u: { // Cool canopy, bright skybreak and a 2400 K lantern bounce.
            return StudyRig(array(
                study_light(-48.,63.,vec2f(.65,.48),vec3f(.78,.90,1.),.38),
                study_light(-65.,9.,vec2f(.39,.19),vec3f(1.,.3512,.0539),.24)),
                vec3f(.065,.085,.10),vec3f(.14,.20,.29),vec3f(.052,.047,.033),.12);
        }
        case 1u: { // 12° marsh sun, violet-blue sky and cool water bounce.
            return StudyRig(array(
                study_light(154.,12.,vec2f(0),vec3f(1.,.58,.28),1.85),
                study_light(-32.,12.,vec2f(.57,.18),vec3f(.62,.77,1.),.17)),
                vec3f(.064,.074,.12),vec3f(.11,.14,.28),vec3f(.038,.058,.080),0.);
        }
        case 2u: { // Sky contributes .4 on a horizontal face, versus the 1.2 face-on key.
            let fill = vec3f(.83,.91,1.);
            return StudyRig(array(
                study_light(40.,35.,vec2f(.55,.38),vec3f(1.,.94,.86),1.2),
                study_light(-147.,59.,vec2f(.40,.075),vec3f(.91,.96,1.),.74)),
                (.4/OP_PI)*fill/op_luma(fill),vec3f(0),vec3f(.042),0.);
        }
        default: { // A hard 14° rake and dim neutral fill.
            return StudyRig(array(
                study_light(-78.,14.,vec2f(0),vec3f(1),1.55),
                study_light(0.,45.,vec2f(0),vec3f(1),0.)),
                vec3f(.034),vec3f(0),vec3f(.025),0.);
        }
    }
}
fn study_sky(rig: StudyRig, w: vec3f) -> vec3f {
    let y = saturate(w.y);
    let sky = rig.sky+rig.zenith*y*y+rig.skybreak*smoothstep(.82,1.,y)*vec3f(.78,.90,1.);
    return mix(rig.bounce,sky,smoothstep(-.18,0.,w.y));
}
fn study_light_frame(axis: vec3f) -> mat3x3f {
    let right = normalize(cross(vec3f(0,1,0),axis));
    return mat3x3f(right,cross(axis,right),axis);
}
fn study_light_pdf(light: StudyLight, local: vec3f) -> f32 {
    if min(light.half_size.x,light.half_size.y)<=0. || local.z<=0. { return 0.; }
    if any(abs(local.xy)>local.z*light.half_size) { return 0.; }
    // Uniform tangent-plane area converted to solid angle.
    return .25/(light.half_size.x*light.half_size.y*local.z*local.z*local.z);
}

fn study_transmit(s: MicroSurface, b: OpenPbrBsdf, p: vec3f, n: vec3f, w: vec3f) -> vec3f {
    let cosine = -dot(n,w);
    if s.sss_weight<=0. || cosine<=0. { return vec3f(0); }
    let start = p-4.*STUDY_EPS*n;
    let local = start-STUDY_EAR;
    var path = .25;
    for (var i=0u; i<6u; i++) {
        let plane = STUDY_EAR_PLANES[i];
        let slope = dot(plane.xyz,w);
        if slope>0. { path = min(path,(plane.w-dot(plane.xyz,local))/slope); }
    }
    if path<=0. { return vec3f(0); }
    let exit = start+(path+4.*STUDY_EPS/max(.03,cosine))*w;
    if study_visible(exit,w)==0. { return vec3f(0); }
    // Beer-Lambert relative to survival at one material diffusion length.
    let tint = clamp(s.sss_color,vec3f(.006),vec3f(.98));
    let sigma = -log(tint)/max(.01,s.sss_radius_mm);
    return (cosine/OP_PI)*b.sheen_pass*b.coat_pass*b.diffuse_scale*s.sss_weight
        *sqrt(tint)*exp(-sigma*(1000.*path));
}

const STUDY_BRDF_TAPS = 16u;
const STUDY_LIGHT_TAPS = 8u;

fn study_shade(s: MicroSurface, p: vec3f, ng: vec3f, v: vec3f, rig: StudyRig, floor: bool, ear: bool) -> vec3f {
    let n = normalize(s.normal+max(0.,.08-dot(s.normal,v))*v);
    let basis = openpbr_frame(n,s.tangent);
    let wo = transpose(basis)*v;
    var params = micro_to_openpbr(s);
    if !floor { params = {{OPTICS}}(s,{{PRESET}}()); }
    let b = openpbr_prepare(params,wo,DfgLut);
    let o = p+4.*STUDY_EPS*ng;
    var result = s.emission;

    // BRDF samples cover the continuous sky and glossy reflections in the
    // rectangular sources. Balance MIS adds the complementary light samples.
    for (var i=0u; i<STUDY_BRDF_TAPS; i++) {
        let q = op_qmc(i,STUDY_BRDF_TAPS);
        let lobe = fract((f32(i)+.5)*.754877666);
        let sample = openpbr_sample(b,vec3f(q,lobe));
        if sample.pdf<=0. { continue; }
        let w = basis*sample.wi;
        let above = select(w.y>0.,dot(w,ng)>0.,!floor);
        if !above || study_visible(o,w)==0. { continue; }
        var incoming = study_sky(rig,w)*s.micro_ao;
        for (var j=0u; j<2u && w.y>0.; j++) {
            let light = rig.lights[j];
            let pdf = study_light_pdf(light,transpose(study_light_frame(light.axis))*w);
            if pdf>0. {
                let ratio = f32(STUDY_LIGHT_TAPS)*pdf/(f32(STUDY_BRDF_TAPS)*sample.pdf);
                incoming += light.radiance/(1.+ratio);
            }
        }
        result += sample.weight*incoming/f32(STUDY_BRDF_TAPS);
    }

    for (var j=0u; j<2u; j++) {
        let light = rig.lights[j];
        if op_luma(light.flux)<=0. { continue; }
        let area = light.half_size.x>0.;
        let count = select(1u,STUDY_LIGHT_TAPS,area);
        let light_basis = study_light_frame(light.axis);
        for (var i=0u; i<count; i++) {
            let q = (2.*op_qmc(i,count)-1.)*light.half_size;
            let local = normalize(vec3f(q,1));
            let w = light_basis*local;
            if w.y<=0. { continue; }
            let wi = transpose(basis)*w;
            var reflected = vec3f(0);
            if dot(ng,w)>0. && wi.z>0. && study_visible(o,w)>0. {
                reflected = openpbr_eval(b,wi)*wi.z;
            }
            var transmitted = vec3f(0);
            if ear { transmitted = study_transmit(s,b,p,ng,w); }
            if area {
                let pdf = study_light_pdf(light,local);
                let denom = f32(count)*pdf;
                let balance = denom/(denom+f32(STUDY_BRDF_TAPS)*openpbr_pdf(b,wi));
                result += light.radiance*(balance*reflected+transmitted)/denom;
            } else {
                result += light.flux*(reflected+transmitted);
            }
        }
    }
    return result;
}

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}

@fragment fn photograph(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let size = vec2f(frame.size.xy);
    let pixel = .62/min(size.x,size.y);
    let xy = (px.xy-.5*size)*vec2f(1,-1)*pixel;
    let eye = vec3f(.024,.151,.343);
    let forward = normalize(vec3f(-.008,.051,0)-eye);
    let right = normalize(cross(forward,vec3f(0,1,0)));
    let ray = normalize(forward+xy.x*right+xy.y*cross(right,forward));
    let floor_t = select(4.,min(4.,-eye.y/min(ray.y,-1e-6)),ray.y<0.);
    let t = study_trace(eye,ray,floor_t,64u);
    let specimen = t<floor_t;
    let p = eye+t*ray;
    let distances = study_distances(p);
    let ear = distances.z<min(distances.x,distances.y);
    let ng = select(vec3f(0,1,0),study_normal(p),specimen);
    let plane = select(eye+ray*.355,p,specimen);
    let pitch_m = pixel*t/max(.20,dot(ng,-ray));

    // The shared materials use fragment derivatives. Evaluate in uniform
    // control flow, with a bounded chart position in lanes that miss the object.
    var s = {{EVALUATE}}(plane-vec3f(0,.045,0),ng,{{PRESET}}(),pitch_m);
    let rig = study_rig(u32(clamp({{RIG}}()+.5,0.,3.)));
    if !specimen {
        if floor_t>=4. { return vec4f({{DISPLAY}}(vec3f(.18)),1); }
        s = micro_surface_default(vec3f(.18),ng);
        s.roughness = .8;
    }
    let radiance = study_shade(s,p,ng,-ray,rig,!specimen,specimen && ear);
    // Fade the grey floor into the sweep before reaching the camera horizon.
    let sweep = select(smoothstep(.65,1.8,t),0.,specimen);
    return vec4f({{DISPLAY}}(mix(radiance,vec3f(.18),sweep)),1);
}
