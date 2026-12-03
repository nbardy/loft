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
@group(1) @binding(1) var StudyRelief: texture_2d<f32>;

const STUDY_EPS = .00003; // 30 µm geometric hit tolerance
const STUDY_BALL = vec3f(-.049,.048,0.);
const STUDY_RADIUS = .048;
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
    return vec3f(length(p-STUDY_BALL)-STUDY_RADIUS,ridge,study_ear(p-STUDY_EAR));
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
fn study_trace(o: vec3f, w: vec3f, limit: f32, steps: u32, ignore: u32) -> f32 {
    let q = o-vec3f(0,.045,0);
    let b = dot(q,w);
    let h = b*b-dot(q,q)+.115*.115;
    if h<0. { return limit; }
    let r = sqrt(h);
    let end = min(limit,-b+r);
    var t = max(0.,-b-r);
    var ignore_part = ignore;
    for (var i=0u; i<steps && t<end; i++) {
        var distances = vec4f(study_distances(o+t*w),limit);
        distances[ignore_part] = limit;
        let d = min(distances.x,min(distances.y,distances.z));
        if d<STUDY_EPS {
            if ignore_part!=2u && distances.z<min(distances.x,distances.y) {
                let p = o+t*w;
                let ng = study_normal(p);
                // The ear is one thin sheet. A cutout also passes shadow rays.
                if study_cutout(study_chart(p,ng,2u)) {
                    ignore_part = 2u;
                    continue;
                }
            }
            return t;
        }
        t += d;
    }
    return limit;
}
fn study_visible(o: vec3f, w: vec3f) -> f32 {
    return select(0.,1.,study_trace(o,w,.25,32u,3u)==.25);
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
// Each atlas tile evaluates one surface chart at a 0.5 mm pitch.
const STUDY_TEXEL = .0005;
const STUDY_ROWS = array(0.,768.,1152.,1536.);
const STUDY_ANCHORS = array(
    STUDY_BALL+vec3f(0,-.045,STUDY_RADIUS),
    STUDY_RIDGE+vec3f(0,-.045,.016),
    STUDY_EAR+vec3f(0,.5*STUDY_EAR_HEIGHT-.045,.0015+.5*STUDY_TAPER*STUDY_EAR_HEIGHT)
);
const STUDY_CHART_N = vec3f(0,0,1);

fn study_sphere_chart(n: vec3f) -> vec2f {
    // Stereographic chart with its pole at the rear. Reciprocal point
    // scale is (1+n.z)/2, equal along both chart axes.
    return 2.*STUDY_RADIUS*n.xy/max(.12,1.+n.z);
}
fn study_chart(p: vec3f, n: vec3f, part: u32) -> vec2f {
    if part==0u { return study_sphere_chart(n); }
    if part==1u {
        let q = p-STUDY_RIDGE;
        let core = vec2f(.031,.010);
        let wall = abs(n.xy);
        // Unroll each straight fillet by arc length before laying out its
        // wall. At a compound corner share the extension between the axes.
        let arc = .004*atan2(max(wall,vec2f(1e-6)),vec2f(max(n.z,1e-6)));
        let side = wall/max(1e-6,wall.x+wall.y)*max(0.,.012-q.z);
        return clamp(q.xy,-core,core)+sign(n.xy)*(arc+side);
    }
    let q = p-STUDY_EAR;
    let front_z = .0015+STUDY_TAPER*(STUDY_EAR_HEIGHT-q.y);
    return vec2f(q.x+n.x*max(0.,front_z-q.z),
        (q.y-.5*STUDY_EAR_HEIGHT)*sqrt(1.+STUDY_TAPER*STUDY_TAPER)
        +max(0.,(n.y-STUDY_TAPER)/(1.-STUDY_TAPER))*max(0.,front_z-q.z));
}
fn study_chart_point(uv: vec2f, part: u32) -> vec3f {
    // Keep depth as a third coordinate for volumetric pigment and
    // depth-skewed charts. The evaluator's height is a graph over XY.
    var depth = 0.;
    switch part {
        case 0u: {
            let q = uv/(2.*STUDY_RADIUS);
            depth = -2.*STUDY_RADIUS*dot(q,q)/(1.+dot(q,q));
        }
        case 1u: {
            let outside = max(vec2f(0),abs(uv)-vec2f(.031,.010));
            let travel = length(outside);
            depth = .004*(cos(min(.5*OP_PI,travel/.004))-1.)-max(0.,travel-.002*OP_PI);
        }
        default: {
            let edge = .5*STUDY_EAR_HEIGHT*sqrt(1.+STUDY_TAPER*STUDY_TAPER);
            let y = clamp(uv.y,-edge,edge);
            depth = -STUDY_TAPER*y/sqrt(1.+STUDY_TAPER*STUDY_TAPER)
                -max(max(0.,abs(uv.x)-.024),max(0.,uv.y-edge));
        }
    }
    return STUDY_ANCHORS[part]+vec3f(uv,depth);
}
fn study_chart_frame(n: vec3f) -> mat3x3f {
    // Shortest rotation from +Z is the orthonormal stereographic frame.
    // The excluded rear pole is outside every camera-visible chart.
    let k = 1./max(1e-4,1.+n.z);
    return mat3x3f(vec3f(1.-n.x*n.x*k,-n.x*n.y*k,-n.x),
                    vec3f(-n.x*n.y*k,1.-n.y*n.y*k,-n.y),n);
}
fn study_atlas_center(part: u32) -> vec2f {
    return vec2f(384.,.5*(STUDY_ROWS[part]+STUDY_ROWS[part+1u]));
}
@fragment fn bake_study_relief(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let part = u32(px.y>=768.)+u32(px.y>=1152.);
    let uv = (px.xy-study_atlas_center(part))*vec2f(1,-1)*STUDY_TEXEL;
    let s = {{EVALUATE}}(study_chart_point(uv,part),STUDY_CHART_N,{{PRESET}}(),STUDY_TEXEL);
    let p = {{OPTICS}}(s,{{PRESET}}());
    let cutout = part==2u && s.thickness_mm>0. && p.opacity<.5;
    return vec4f(s.height_m*1000.,f32(cutout),0,1);
}
fn study_cutout(uv: vec2f) -> bool {
    let xy = study_atlas_center(2u)+uv*vec2f(1,-1)/STUDY_TEXEL;
    let texel = vec2i(clamp(xy,vec2f(0,1152),vec2f(767,1535)));
    return textureLoad(StudyRelief,texel,0).y>.5;
}
fn study_height(uv: vec2f, part: u32) -> f32 {
    let texel = study_atlas_center(part)+uv*vec2f(1,-1)/STUDY_TEXEL-.5;
    let xy = clamp(texel,vec2f(0,STUDY_ROWS[part]),vec2f(766,STUDY_ROWS[part+1u]-2.));
    let lo = vec2i(floor(xy));
    let f = fract(xy);
    let a = textureLoad(StudyRelief,lo,0).x;
    let b = textureLoad(StudyRelief,lo+vec2i(1,0),0).x;
    let c = textureLoad(StudyRelief,lo+vec2i(0,1),0).x;
    let d = textureLoad(StudyRelief,lo+vec2i(1,1),0).x;
    return .001*mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
}
fn study_relief_horizon(uv: vec2f, basis: mat3x3f, part: u32, axis: vec3f, h0: f32) -> f32 {
    let local = transpose(basis)*axis;
    if length(local.xy)<.001 { return -1.; }
    let dir = normalize(local.xy);
    let tangent = basis*vec3f(dir,0);
    let steps = array(.00055,.0011,.0021,.0039,.0069,.012);
    var horizon = -1.;
    for (var k=0u; k<6u; k++) {
        let r = steps[k];
        var tap = uv+r*dir;
        var sag = 0.;
        if part==0u {
            let angle = r/STUDY_RADIUS;
            let neighbor = cos(angle)*basis[2]+sin(angle)*tangent;
            tap = study_sphere_chart(neighbor);
            sag = STUDY_RADIUS*(1.-cos(angle));
        }
        // A 0.09 mm bias rejects interpolation noise and isolated subtexel spikes.
        horizon = max(horizon,(study_height(tap,part)-h0-sag-.00009)/r);
    }
    return horizon;
}
fn study_relief_shadow(n: vec3f, w: vec3f, horizon: f32) -> f32 {
    let cosine = dot(n,w);
    let slope = cosine/max(.001,sqrt(max(0.,1.-cosine*cosine)));
    return smoothstep(-.055,.055,slope-horizon);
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
        *sqrt(tint)*exp(-sigma*(1000.*path))*b.base_darkening;
}

const STUDY_BRDF_TAPS = 16u;
const STUDY_LIGHT_TAPS = 8u;

fn study_shade(s: MicroSurface, p: vec3f, ng: vec3f, v: vec3f, rig: StudyRig,
               part: u32, horizons: vec2f) -> vec3f {
    let floor = part==3u;
    let n = normalize(s.normal+max(0.,.08-dot(s.normal,v))*v);
    let basis = openpbr_frame(n,s.tangent);
    let wo = transpose(basis)*v;
    var params = micro_to_openpbr(s);
    if !floor { params = {{OPTICS}}(s,{{PRESET}}()); }
    // The adapter uses the material frame. Transport uses the view-corrected base.
    if op_has_separate_coat(params) && any(n!=s.normal) {
        let coat = openpbr_frame(s.normal,s.tangent)*params.coat_normal;
        params.coat_normal = normalize(transpose(basis)*coat);
    }
    let b = openpbr_prepare(params,wo,DfgLut);
    let o = p+4.*STUDY_EPS*ng;
    var result = s.emission;
    let cavity = 1.-.22*smoothstep(.16,1.05,max(horizons.x,horizons.y));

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
        var incoming = study_sky(rig,w)*(s.micro_ao*cavity);
        if any(s.bent_normal!=s.normal) && sample.wi.z>0. {
            // Redirect only diffuse sky irradiance. Gloss and area lights keep
            // their original directions and MIS weights.
            let sky_delta = study_sky(rig,s.bent_normal)-study_sky(rig,s.normal);
            let diffuse = (1.-params.transmission)*b.sheen_pass*b.coat_pass*b.diffuse_scale*b.base_darkening
                *((1.-params.subsurface_weight)*eval_eon_diffuse(b.v,sample.wi,params.base_color,params.diffuse_roughness)
                  +params.subsurface_weight*params.subsurface_color/OP_PI);
            let delta = max(sky_delta,-study_sky(rig,w));
            result += diffuse*delta*(sample.wi.z/sample.pdf)*(s.micro_ao*cavity)/f32(STUDY_BRDF_TAPS);
        }
        for (var j=0u; j<2u && w.y>0.; j++) {
            let light = rig.lights[j];
            let pdf = study_light_pdf(light,transpose(study_light_frame(light.axis))*w);
            if pdf>0. {
                let ratio = f32(STUDY_LIGHT_TAPS)*pdf/(f32(STUDY_BRDF_TAPS)*sample.pdf);
                incoming += study_relief_shadow(ng,w,horizons[j])*light.radiance/(1.+ratio);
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
            if dot(ng,w)>0. && (wi.z>0. || op_has_separate_coat(params)) && study_visible(o,w)>0. {
                reflected = study_relief_shadow(ng,w,horizons[j])*openpbr_eval(b,wi)*abs(wi.z);
            }
            var transmitted = vec3f(0);
            if s.thickness_mm>0. {
                // The proxy is solid for macro shadows. A thin wall can
                // receive rear light through itself, with other solids still
                // occluding it. Limit that approximation to the curved rim.
                let rim = select(1.-smoothstep(.13,.44,dot(ng,v)),1.,part==2u);
                if dot(ng,w)<0. && rim>0. && study_trace(p,w,.25,32u,part)==.25 {
                    transmitted = rim*b.sheen_pass*b.coat_pass*b.diffuse_scale*b.base_darkening
                        *micro_thin_transmission(s,ng,v,w);
                }
            } else if part==2u {
                transmitted = study_transmit(s,b,p,ng,w);
            }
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
    let t = study_trace(eye,ray,floor_t,64u,3u);
    let specimen = t<floor_t;
    let p = eye+t*ray;
    var part = 0u;
    var ng = vec3f(0,1,0);
    var uv = clamp((eye+ray*.355-STUDY_BALL).xy,vec2f(-.12),vec2f(.12));
    if specimen {
        let d = study_distances(p);
        part = select(select(0u,1u,d.y<d.x),2u,d.z<min(d.x,d.y));
        ng = study_normal(p);
        uv = study_chart(p,ng,part);
    }
    let basis = study_chart_frame(ng);
    let pitch_m = pixel*min(t,.48)/max(.20,dot(ng,-ray));
    let chart_scale = select(1.,2./max(.12,1.+ng.z),part==0u);

    // Both material calls run outside non-uniform control flow. Shadow
    // rays read the same chart from the bake and need no pixel derivatives.
    var s = {{EVALUATE}}(study_chart_point(uv,part),STUDY_CHART_N,{{PRESET}}(),pitch_m*chart_scale);
    let rig = study_rig(u32(clamp({{RIG}}()+.5,0.,3.)));
    var horizons = vec2f(-1);
    if specimen {
        s.normal = normalize(basis*s.normal);
        s.coat_normal = normalize(basis*s.coat_normal);
        s.bent_normal = normalize(basis*s.bent_normal);
        if part==2u && ng.z<0. && s.thickness_mm>0. && all(s.back_color>=vec3f(0)) {
            let front_color = s.base_color;
            s.base_color = s.back_color;
            s.back_color = front_color;
        }
        s.tangent = normalize(basis*s.tangent);
        let h0 = study_height(uv,part);
        for (var j=0u; j<2u; j++) {
            if op_luma(rig.lights[j].flux)>0. {
                horizons[j] = study_relief_horizon(uv,basis,part,rig.lights[j].axis,h0);
            }
        }
    } else {
        if floor_t>=4. { return vec4f({{DISPLAY}}(vec3f(.18)),1); }
        part = 3u;
        s = micro_surface_default(vec3f(.18),ng);
        s.roughness = .8;
    }
    let radiance = study_shade(s,p,ng,-ray,rig,part,horizons);
    // Fade the grey floor into the sweep before reaching the camera horizon.
    let sweep = select(smoothstep(.65,1.8,t),0.,specimen);
    return vec4f({{DISPLAY}}(mix(radiance,vec3f(.18),sweep)),1);
}
