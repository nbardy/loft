// SPDX-License-Identifier: Apache-2.0
//@import "common_abi.wgsl"
//@import "../../stdlib/groom/dual_groom_v2.wgsl"
//@import "../../stdlib/character/living_huy.wgsl"
//@import "../../stdlib/lighting/ltc_rect.wgsl"
//@import "../../stdlib/skin/km_lut.wgsl"
//@import "../../stdlib/skin/micro_breakup.wgsl"
//@import "../../stdlib/materials/kac_rice_glints.wgsl"
//@import "../../stdlib/character/wet_eye_optics.wgsl"
//@import "../../stdlib/character/oral_aperture.wgsl"
//@import "../../stdlib/post/stylized_portrait.wgsl"

@group(1) @binding(0) var<storage, read> HeadPosed: array<vec4f>;
@group(1) @binding(1) var<storage, read> HeadTopo: array<vec4f>;
// Group 1 slot 2 belongs to SkmLut in km_lut.wgsl.
@group(1) @binding(3) var<storage, read> SceneOpticalBuf: array<vec4f>;
@group(3) @binding(0) var DfgLut: texture_2d<f32>;
@group(3) @binding(1) var Tier2Albedo: texture_2d<f32>;
@group(3) @binding(2) var Tier2Relief: texture_2d<f32>;
@group(3) @binding(3) var Tier2Moments: texture_2d<f32>;
@group(3) @binding(4) var KeyZ: texture_depth_2d;
@group(3) @binding(5) var RimZ: texture_depth_2d;
@group(3) @binding(6) var Transport: texture_2d<f32>;
@group(3) @binding(7) var Linear: sampler;

@group(2) @binding(0) var<storage,read_write> GroomOut: array<vec4f>;

const HH2_HIDDEN = vec4f(2,2,1,1);
const HH2_AIM = vec3f(0,268,66);
const HH2_UP = vec3f(0,1,0);

// Both the clay plate and shaded portrait use the same 85 mm full-frame lens.
const_assert PLENS_FOCAL_MM == 85.0 && PLENS_SENSOR_H_MM == 24.0;
// Fitted lid contact and the refractive surface must share one shell.
const_assert HH2_GLOBE_MM == WEYE_GLOBE && HH2_CORNEA_MM == WEYE_CORNEA;
const_assert HH2_CAP_Z_MM == WEYE_CORNEA_Z && HH2_LIMBUS_MM == WEYE_IRIS_RADIUS;
const_assert PLENS_SOFTBOX_CORE_FRAC == 0.55;

fn hh2_camera() -> PLENS_Camera {
    return plens_build_camera(hh2_angle(),hh2_closeup(),hh2_yaw(),vec2f(frame.size.xy));
}

// Studio emitter specification: azimuth, elevation, width and height in mm.
// The shadow and reflection paths use exactly the same axes.
struct HH2_Emitter {
    rect: LTC_Rect,
    radiance: vec3f,
    facing: vec3f,
}

// Keep the area and radiance of alternate studio boxes when moving them
// below the brow. Shadow maps, skin, fibers and corneas share this frame.
fn hh2_aim_box(box: PLENS_Softbox, angles: vec2f) -> PLENS_Softbox {
    let dir = plens_direction(angles);
    let right = normalize(cross(HH2_UP,dir));
    var b = box;
    b.center_mm = HH2_AIM+box.dist_mm*dir;
    b.normal = -dir;
    b.u_half_mm = right*length(box.u_half_mm);
    b.v_half_mm = cross(dir,right)*length(box.v_half_mm);
    return b;
}

fn hh2_studio(face: bool) -> PLENS_StudioRig {
    var rig = plens_make_studio_rig(HH2_AIM,hh2_rig(),0.);
    let s = hh2_subject();
    // The 43 degree key intersects the brow 7.4 mm from the cornea.
    // Keep portrait keys at 18–25 degrees and fill at 14–17 degrees.
    let k = array<vec4f,5>(vec4f(-36,25,1450,2200),vec4f(-35,24,1550,2250),
        vec4f(-34,23,1700,2300),vec4f(-36,18,1350,2050),vec4f(-38,24,1850,2350))[s];
    let f = array<vec4f,5>(vec4f(52,15,3800,2600),vec4f(48,14,4000,2700),
        vec4f(50,16,3800,2600),vec4f(54,16,3600,2500),vec4f(48,17,4000,2700))[s];
    if hh2_rig()==0u {
        let r = array<vec4f,5>(vec4f(129,27,300,1400),vec4f(136,22,360,1600),
            vec4f(148,18,450,1500),vec4f(132,24,320,1450),vec4f(134,28,340,1500))[s];
        let d = array<vec3f,5>(vec3f(1280,1550,1380),vec3f(1250,1500,1280),
            vec3f(1320,1550,1150),vec3f(1300,1500,1300),vec3f(1300,1500,1360))[s];
        let power = array<vec3f,5>(vec3f(.96,.37,.18),vec3f(1.04,.42,.28),vec3f(.94,.38,.44),
            vec3f(1.02,.39,.30),vec3f(.94,.40,.22))[s];
        let dark = HH2_RECIPES[s].film.y;
        let fill_tint = mix(vec3f(1),vec3f(.995,.990,.980),smoothstep(.10,1.,dark));
        let rim_tint = mix(vec3f(1.035,.985,.930),vec3f(1.075,.985,.900),dark);
        rig.key = plens_make_softbox(HH2_AIM,k.x,k.y,d.x,k.z,k.w,power.x,vec3f(1.038,.988,.942),0,0);
        rig.fill = plens_make_softbox(HH2_AIM,f.x,f.y,d.y,f.z,f.w,power.y,fill_tint,0,0);
        rig.rim = plens_make_softbox(HH2_AIM,r.x,r.y,d.z,r.z,r.w,power.z,rim_tint,0,52);
        rig.ambient_bot = vec3f(.058,.045,.035);
        rig.ambient_top = vec3f(.062,.066,.074);
        // Scale before deriving E/pi so the direct, specular and GI paths
        // agree. The eye card and groom still see the original softboxes.
        if face {
            let dark_or_orc = s==1u || s==3u;
            rig.fill.radiance *= select(.80,.90,dark_or_orc);
            if !dark_or_orc {
                rig.key.radiance *= vec3f(1.012,.998,.980);
                rig.ambient_bot = vec3f(.061,.044,.032);
            }
        }
    } else if !hh2_clay() {
        // Clay studies retain the original raking and overcast directions.
        rig.key = hh2_aim_box(rig.key,k.xy);
        rig.fill = hh2_aim_box(rig.fill,f.xy);
    }
    if hh2_angle()==3u { rig.rim.radiance *= 1.45; }
    return rig;
}

fn hh2_box(id: u32) -> PLENS_Softbox {
    let rig = hh2_studio(false);
    return array<PLENS_Softbox,3>(rig.key,rig.fill,rig.rim)[id];
}

fn hh2_emitter(b: PLENS_Softbox, p: vec3f) -> HH2_Emitter {
    let factor = plens_nested_form_factor(2.*length(b.u_half_mm),2.*length(b.v_half_mm),b.dist_mm);
    return HH2_Emitter(LTC_Rect(b.center_mm-p,b.u_half_mm,b.v_half_mm),b.radiance,b.radiance*factor/LTC_PI);
}

fn hh2_groom() -> DG_Cfg {
    let rig = hh2_studio(false);
    let k = hh2_emitter(rig.key,HH2_AIM);
    let r = hh2_emitter(rig.rim,HH2_AIM);
    let shot = vec3f(f32(hh2_angle()),f32(hh2_closeup()),hh2_yaw());
    // Groom takes a single continuous cut. End it at the brow so its
    // 3.9 mm follicle exclusion never reaches the eyelash roots.
    let scar = select(vec4f(0),vec4f(20,336,25.6,320.4),SHPM_CREASES[hh2_subject()].scar_bevel>0.);
    return dg_config(hh2_subject(),shot,hh2_tier(),k.rect.center,r.rect.center,k.facing,r.facing,scar);
}

fn hh2_eye_seed(left: bool) -> u32 {
    return 2701u+79u*hh2_subject()+select(2u,1u,left);
}

const_assert WEYE_LASHES*2u==314u && WEYE_LASH_STEPS==6u;
@compute @workgroup_size(64)
fn hh2_groom_cs(@builtin(global_invocation_id) id: vec3u) {
    if id.x==0u {
        let rows = dg_config_rows(hh2_groom());
        for (var i=0u;i<16u;i++) { GroomOut[i] = rows[i]; }
    }
    // Follow the live lid without invalidating the subject's cached locks.
    if id.x>=WEYE_LASHES*2u { return; }
    let left = id.x>=WEYE_LASHES;
    let eye = hh2_lids(left);
    let base = 16u+id.x*(WEYE_LASH_STEPS+1u);
    for (var j=0u;j<=WEYE_LASH_STEPS;j++) {
        GroomOut[base+j]=weye_lash_point(eye,hh2_eye_seed(left),id.x%WEYE_LASHES,f32(j)/f32(WEYE_LASH_STEPS));
    }
}

fn hh2_shadow_position(p: vec3f, id: u32) -> vec4f {
    let l = -hh2_box(id).normal;
    let side = normalize(cross(HH2_UP,l));
    let d = p - HH2_AIM;
    return vec4f(dot(side,d)/240.0,dot(cross(l,side),d)/240.0,.5-dot(l,d)/520.0,1);
}

// Unit Vogel disk shared by blocker search and PCF. The two radii
// normalize the first 8 and all 16 samples respectively.
fn hh2_vogel(i: u32) -> vec2f {
    let phi = 2.39996323*f32(i);
    return sqrt(f32(i)+.5)*vec2f(cos(phi),sin(phi));
}

// TL, TR, BL, BR in texel-center coordinates. Compare each depth before
// interpolation so the nose and cheek never form a fictitious blocker.
fn hh2_depth_quad(z: texture_depth_2d, xy: vec2i) -> vec4f {
    return vec4f(textureLoad(z,xy,0),textureLoad(z,xy+vec2i(1,0),0),
                 textureLoad(z,xy+vec2i(0,1),0),textureLoad(z,xy+vec2i(1),0));
}

fn hh2_bilinear(f: vec2f) -> vec4f {
    return vec4f(1.-f.x,f.x,1.-f.x,f.x)*vec4f(1.-f.y,1.-f.y,f.y,f.y);
}

fn hh2_visibility(map_z: texture_depth_2d, p: vec3f, n: vec3f, id: u32) -> f32 {
    let q = hh2_shadow_position(p+.55*n,id);
    let dim = vec2i(textureDimensions(map_z));
    let pixel = (q.xy*vec2f(.5,-.5)+.5)*vec2f(dim)-.5;
    let last = vec2f(dim-1);
    let box = hh2_box(id);
    let l = -box.normal;
    let r = normalize(cross(HH2_UP,l));
    let slope = vec2f(dot(n,r),-dot(n,cross(l,r)))/max(.35,dot(n,l));
    let half_ang = .5*(length(box.u_half_mm)+length(box.v_half_mm))/max(box.dist_mm,1.);
    let mm_per_tex = 480./f32(dim.x);
    let search = clamp(18.*half_ang,4.,14.)*inverseSqrt(8.);
    var blockers = 0.;
    var total = 0.;
    for (var i=0u; i<8u; i++) {
        let uv = clamp(pixel+search*hh2_vogel(i),vec2f(0),last);
        let xy = min(vec2i(uv),dim-2);
        let occ = (q.z-hh2_depth_quad(map_z,xy))*520.;
        let w = hh2_bilinear(uv-vec2f(xy))*smoothstep(vec4f(.8),vec4f(1.6),occ);
        total += dot(w,min(occ,vec4f(90.)));
        blockers += dot(w,vec4f(1));
    }
    if blockers==0. { return 1.; }

    // A tangent plane ceases to predict depth beyond the nose or jaw.
    let pen_mm = clamp((total/blockers)*half_ang*.72,1.4,18.);
    let radius = max(1.5,.25*pen_mm/mm_per_tex);
    let bias = .45+.06*pen_mm;
    let soft = max(.85,.22*pen_mm);
    var vis = 0.;
    for (var i=0u; i<16u; i++) {
        let uv = clamp(pixel+radius*hh2_vogel(i),vec2f(0),last);
        let xy = min(vec2i(uv),dim-2);
        let offsets = vec4f(0,slope.x,slope.y,slope.x+slope.y);
        let plane = clamp((dot(slope,vec2f(xy)-pixel)+offsets)*mm_per_tex,vec4f(-2.5),vec4f(2.5));
        let clearance = (hh2_depth_quad(map_z,xy)-q.z)*520.-plane+bias;
        vis += dot(hh2_bilinear(uv-vec2f(xy)),smoothstep(vec4f(-soft),vec4f(.15*soft),clearance));
    }
    return mix(1.,vis/16.,smoothstep(0.,1.,blockers));
}

fn hh2_corner(i: u32) -> vec4f {
    let tier = bitcast<vec4u>(HeadTopo[1u+hh2_tier()]);
    let count = arrayLength(&HeadTopo);
    if !hh2_valid(bitcast<vec4u>(HeadTopo[0]),0x48544f50u,1u,count) ||
       i >= tier.z || tier.x+i >= count { return vec4f(-1); }
    let c = HeadTopo[tier.x+i];
    if (c.w == 6.0 && !hh2_has_tusks()) || 4u*u32(c.x)+3u >= arrayLength(&HeadPosed) {
        return vec4f(-1);
    }
    return c;
}

fn hh2_cast(i: u32, id: u32) -> vec4f {
    let c = hh2_corner(i);
    if c.x < 0.0 { return HH2_HIDDEN; }
    return hh2_shadow_position(HeadPosed[4u*u32(c.x)].xyz,id);
}

@vertex fn hh2_key_vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return hh2_cast(i,0u);
}
@vertex fn hh2_rim_vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return hh2_cast(i,2u);
}
@fragment fn hh2_depth_fs() {}

struct HH2_Surface {
    @builtin(position) clip: vec4f,
    @location(0) p_ao: vec4f,
    @location(1) normal_rate: vec4f,
    @location(2) rest_skin: vec4f,
    @location(3) weights: vec4f,
    @location(4) uv: vec2f,
    @location(5) @interpolate(flat) tissue: u32,
    @location(6) @interpolate(flat) pu: vec3f,
    @location(7) @interpolate(flat) pv: vec3f,
}

fn hh2_surface(i: u32) -> HH2_Surface {
    var v: HH2_Surface;
    v.clip = HH2_HIDDEN;
    let c = hh2_corner(i);
    if c.x < 0.0 { return v; }
    let base = 4u*u32(c.x);
    v.p_ao = HeadPosed[base];
    v.normal_rate = HeadPosed[base+1u];
    v.rest_skin = HeadPosed[base+2u];
    v.weights = HeadPosed[base+3u];
    v.uv = c.yz;
    v.tissue = u32(c.w);
    // lip_feather pads only the contour's 4 mm neighbourhood. Decode the
    // unmarked exterior before interpolation or zero looks like -1.35 mm
    // and the widened feather reaches the entire face. Preserve dental W.
    if v.tissue==0u && !hh2_has_tusks() {
        let w = v.weights.x+v.weights.y;
        v.weights.w = select(2.7*(w+v.weights.w-.5),-4.,w==0. && v.weights.w==0.);
    }

    // Per-corner UVs keep the mouth and ear seams off the adjacent island.
    let first = i-i%3u;
    let b = hh2_corner(first+(i+1u)%3u);
    let d = hh2_corner(first+(i+2u)%3u);
    let uv1 = b.yz-c.yz;
    let uv2 = d.yz-c.yz;
    let det = uv1.x*uv2.y-uv1.y*uv2.x;
    if abs(det) > 1e-12 {
        let e1 = HeadPosed[4u*u32(b.x)].xyz-v.p_ao.xyz;
        let e2 = HeadPosed[4u*u32(d.x)].xyz-v.p_ao.xyz;
        v.pu = (e1*uv2.y-e2*uv1.y)/det;
        v.pv = (e2*uv1.x-e1*uv2.x)/det;
    }
    return v;
}

@vertex fn hh2_head_vs(@builtin(vertex_index) i: u32) -> HH2_Surface {
    var v = hh2_surface(i);
    if v.p_ao.w==0. { return v; }
    var camera = hh2_camera();
    // Register the gloss sweep to one raster. Vary view and footprint
    // independently in the fragment stage at identical material points.
    if hh2_audit()==1u { camera = plens_build_camera(0u,4u,0.,vec2f(frame.size.xy)); }
    v.clip = plens_project_clip(camera,v.p_ao.xyz);
    return v;
}

@vertex fn hh2_uv_vs(@builtin(vertex_index) i: u32) -> HH2_Surface {
    var v = hh2_surface(i);
    if v.tissue==0u && v.p_ao.w>0. { v.clip = vec4f(v.uv*vec2f(2,-2)+vec2f(-1,1),.5,1); }
    return v;
}

struct HH2_Chart {
    @location(0) pos: vec4f,
    @location(1) normal: vec4f,
    @location(2) metric: vec4f,
    @location(3) rest: vec4f,
}

@fragment fn hh2_chart_fs(v: HH2_Surface) -> HH2_Chart {
    let chart = sm_chart_footprint(v.pu,v.pv,vec3f(0),vec3f(0),1.,0.);
    // A one-ring mask here would stamp the border back into baked pores.
    var lip = v.weights.x+v.weights.y;
    if !hh2_has_tusks() { lip = hh2_human_lips(v).pigment; }
    return HH2_Chart(vec4f(v.p_ao.xyz,1),vec4f(normalize(v.normal_rate.xyz),1),
        vec4f(chart.uv_per_mm[0],chart.uv_per_mm[1]),
        vec4f(v.rest_skin.xyz-vec3f(0,300,0),v.weights.z-lip));
}

struct HH2_Plates {
    @location(0) diffuse: vec4f,
    @location(1) specular: vec4f,
    @location(2) albedo: vec4f,
    @location(3) cel: vec4f,
}

fn hh2_solid(rgb: vec3f) -> HH2_Plates {
    return HH2_Plates(vec4f(rgb,0),vec4f(0),vec4f(1),vec4f(0));
}

// Groom samples diffuse.rgb * albedo.rgb, so preserve those plates.
// The two unused alpha channels hold the macro normal for ink. Leave
// half a unit between tags to keep them distinct after half rounding.
fn hh2_cel(photo: HH2_Plates, color: vec3f, normal: vec3f, tissue: u32, ink_guide: f32) -> HH2_Plates {
    var result = photo;
    let oct = styl_pack_normal(normal);
    result.diffuse.w = oct.x;
    result.specular.w = oct.y;
    result.cel = vec4f(color,f32(tissue)+.5*saturate(ink_guide));
    return result;
}

fn hh2_matte(v: HH2_Surface, n: vec3f, view: vec3f, key: HH2_Emitter, vis: f32) -> HH2_Plates {
    let skin = v.tissue == 0u || v.tissue == 8u;
    let roughness = select(.65,.72,skin);
    let rho = select(.38,.50,skin);
    let diffuse = ltc_softbox_two_zone(key.rect,ltc_lambert(n));
    let gloss = ltc_softbox_two_zone(key.rect,ltc_ggx(n,view,roughness*roughness,.04));
    let fill = .26*(.55+.45*n.y);
    let rim = .42*pow(1.0-saturate(dot(n,view)),2.8)*saturate(dot(n,-hh2_box(2u).normal));
    let value = key.radiance.x*vis*(rho*diffuse+gloss) + v.p_ao.w*(rho*fill+rim);
    return hh2_solid(vec3f(value));
}

fn hh2_lids(left: bool) -> WEYE_Eye {
    let rows = arrayLength(&SceneOpticalBuf);
    let info = bitcast<vec4u>(SceneOpticalBuf[3]);
    let base = info.x+info.y*hh2_subject()+select(0u,4u,left);
    // Legacy optical tables have no lid block in directory entry 3.
    if !hh2_valid(bitcast<vec4u>(SceneOpticalBuf[0]),0x484f5054u,5u,rows) ||
       any(info.yzw!=vec3u(16,4,4)) || info.x<4u || base+11u>=rows {
        return weye_gnm_eye(left);
    }
    var curve: array<vec4f,4>;
    for (var i=0u; i<4u; i++) {
        curve[i] = mix(SceneOpticalBuf[base+i],SceneOpticalBuf[base+8u+i],hh2_expr());
    }
    return WEYE_Eye(curve[0].xyz,curve[0].w,curve[1].xy,curve[2],curve[3]);
}

fn hh2_eye_fill(fill: HH2_Emitter, axes: vec3f) -> WEYE_Light {
    // An opposite bounce card clears the medial canthus independently
    // of the key's depth map. Mirror the incident direction with the eye.
    return WEYE_Light(axes*plens_direction(vec2f(42,14)),
                      LTC_PI*max(fill.facing,vec3f(.34)),1.,vec2f(.15,.11));
}

fn hh2_eye_lamp(box: HH2_Emitter, axes: vec3f, vis: f32, span: vec2f) -> WEYE_Light {
    return WEYE_Light(normalize(box.rect.center)*axes,LTC_PI*box.facing,vis,span);
}

fn hh2_eye(v: HH2_Surface, view: vec3f, fp: f32, rig: PLENS_StudioRig,
           vis: f32, r: HH2_Recipe) -> HH2_Plates {
    let left = v.tissue==1u;
    let eye = hh2_lids(left);
    let axes = weye_gnm_axes(left);
    let p = v.p_ao.xyz;
    let pupil = huy_pupil_radius_mm(180000.,hh2_age());
    let optics = WEYE_Iris(r.iris,pupil,hh2_age(),hh2_eye_seed(left));
    let h = weye_trace_eye(eye,eye.center_mm+axes*(p-eye.center_mm),axes*view,optics,fp);
    let key = hh2_emitter(rig.key,p);
    let fill = hh2_emitter(rig.fill,p);
    let k = hh2_eye_lamp(key,axes,vis,vec2f(.18,.22));
    let f = hh2_eye_fill(fill,axes);
    let rim = hh2_eye_lamp(hh2_emitter(rig.rim,p),axes,hh2_visibility(RimZ,p,v.normal_rate.xyz,2u),vec2f(.13,.56));
    var caustic: WEYE_Caustic;
    if h.iris_weight>0. { caustic = weye_caustic(h.iris_mm,k.direction); }
    let hdr = weye_shade_eye_with_rim(eye,h,k,f,rim,rig.ambient_top,caustic);
    let photo = hh2_solid(hdr);
    if hh2_style()<=0. { return photo; }
    // Reuse the fitted aperture and reflected ray. Thresholding total
    // luminance alone would put glints on bright sclera and pale irises.
    let ray = h.surface.reflected;
    let blur = .018+.11*h.fp;
    let boxes = weye_softbox(ray,k,blur)+weye_softbox(ray,f,blur)+weye_softbox(ray,rim,blur);
    let scale = weye_scale(eye);
    let flag = weye_flag_at(eye,h.surface.p*scale,ray,.05+.5*h.fp*scale);
    let reflection = flag*dot(boxes,STYL_LUMA)*weye_fresnel(dot(h.surface.n,h.view),WEYE_IOR.g);
    let iris = weye_iris_xy(h.iris_mm.xy)/WEYE_IRIS_RADIUS;
    let jewel = styl_eval_eye(hdr,iris,h.iris_weight,h.pupil/WEYE_IRIS_RADIUS,reflection);
    return hh2_cel(photo,jewel.rgb,axes*h.surface.n,STYL_EYE,jewel.w);
}

// Two tear strips, two waterlines, caruncle and lateral canthus per eye.
// Mirror positions and ray directions together, keeping nasal X negative.
struct HH2_Wet {
    @builtin(position) clip: vec4f,
    @location(0) p: vec3f,
    @location(1) uv: vec2f,
    @location(2) @interpolate(flat) part: u32,
    @location(3) @interpolate(flat) left: u32,
}

fn hh2_patch(part: u32, eye: WEYE_Eye, uv: vec2f, side: f32) -> WEYE_Vertex {
    switch part {
        case 0u,1u: { return weye_tear_age_vertex(eye,uv,side,hh2_age()); }
        case 2u,3u: { return weye_waterline_vertex(eye,uv,side); }
        case 4u: { return weye_caruncle_vertex(eye,uv); }
        default: { return weye_lateral_canthus_vertex(eye,uv); }
    }
}

const HH2_EYE_VERTS = 6u*(2u*192u*(7u+10u)+80u*48u+28u*28u);
@vertex fn hh2_wet_vs(@builtin(vertex_index) index: u32) -> HH2_Wet {
    var v: HH2_Wet;
    v.clip = HH2_HIDDEN;
    if hh2_clay() { return v; }
    v.left = index/HH2_EYE_VERTS;
    let left = v.left==1u;
    let eye = hh2_lids(left);
    let grids = array<vec2u,6>(WEYE_TEAR_GRID,WEYE_TEAR_GRID,WEYE_WATERLINE_GRID,
        WEYE_WATERLINE_GRID,WEYE_CARUNCLE_GRID,WEYE_LATERAL_GRID);
    var i = index%HH2_EYE_VERTS;
    for (var j=0u;j<6u;j++) {
        let count = 6u*grids[j].x*grids[j].y;
        if i<count {
            v.part = j;
            v.uv = weye_patch_uv(i,grids[j],left);
            break;
        }
        i -= count;
    }
    let side = select(WEYE_UPPER,WEYE_LOWER,v.part%2u==1u);
    let wet = hh2_patch(v.part,eye,v.uv,side);
    v.p = eye.center_mm+weye_gnm_axes(left)*(wet.position_mm-eye.center_mm);
    v.clip = plens_project_clip(hh2_camera(),v.p);
    return v;
}

@group(3) @binding(21) var FaceDepth: texture_depth_2d;
@fragment fn hh2_wet_fs(v: HH2_Wet) -> @location(0) vec4f {
    let cam = hh2_camera();
    let z_wet = plens_linear_depth_mm(cam,v.clip.z);
    let z_face = plens_linear_depth_mm(cam,textureLoad(FaceDepth,vec2i(v.clip.xy),0));
    let depth_fade = 1.-smoothstep(-.15,.65,z_wet-z_face);
    if depth_fade<=.001 { discard; }
    let left = v.left==1u;
    let axes = weye_gnm_axes(left);
    let eye = hh2_lids(left);
    let side = select(WEYE_UPPER,WEYE_LOWER,v.part%2u==1u);
    let wet = hh2_patch(v.part,eye,v.uv,side);
    let view = axes*plens_view_dir(cam,v.p);
    let fp = cam.pixel_scale_at_1mm*z_wet;
    let vis = hh2_visibility(KeyZ,v.p,axes*wet.normal,0u);
    let rig = hh2_studio(false);
    let key = hh2_eye_lamp(hh2_emitter(rig.key,v.p),axes,vis,vec2f(.18,.22));
    let fill = hh2_eye_fill(hh2_emitter(rig.fill,v.p),axes);
    let sky = rig.ambient_top;
    switch v.part {
        case 0u,1u: {
            var tear = weye_shade_tear_meniscus(eye,v.uv,side,hh2_age(),fp,view,key,fill,sky);
            let line = weye_bell((v.uv.y-.5)/(.09+fp));
            tear = vec4f(tear.rgb+line*tear.a*(.35*fill.irradiance+.22*vis*key.irradiance)/LTC_PI,tear.a);
            return depth_fade*tear;
        }
        case 2u,3u: { return depth_fade*weye_shade_waterline(wet,v.uv,side,fp,view,key,fill,sky); }
        default: { return depth_fade*weye_shade_canthus(wet,v.uv,fp,view,key,fill,sky); }
    }
}

fn hh2_rim_row(base: u32) -> vec4f {
    return mix(SceneOpticalBuf[base],SceneOpticalBuf[base+51u],hh2_expr());
}

fn hh2_oral(v: HH2_Surface, n: vec3f, view: vec3f, fp: f32, rig: PLENS_StudioRig,
            vis: f32, recipe: HH2_Recipe) -> vec3f {
    let count = arrayLength(&SceneOpticalBuf);
    let info = bitcast<vec4u>(SceneOpticalBuf[1]);
    let base = info.x+info.y*hh2_subject();
    if !hh2_valid(bitcast<vec4u>(SceneOpticalBuf[0]),0x484f5054u,5u,count) ||
       info.y != 102u || base+101u >= count { return vec3f(.08,.025,.02); }
    let bounds = hh2_rim_row(base);
    var a: ORAL_Aperture;
    a.lip_x_mm = bounds.xy;
    a.arch_x_mm = bounds.zw;
    for (var i = 0u; i < 33u; i++) { a.lip_rim[i] = hh2_rim_row(base+1u+i); }
    for (var i = 0u; i < 17u; i++) { a.incisal[i] = hh2_rim_row(base+34u+i); }
    let p = v.p_ao.xyz;

    let key = hh2_emitter(rig.key,p);
    let fill = hh2_emitter(rig.fill,p);
    let kl = ORAL_Lamp(normalize(key.rect.center),LTC_PI*key.facing);
    let fl = ORAL_Lamp(normalize(fill.rect.center),LTC_PI*fill.facing);
    let rest = v.rest_skin.xyz;
    var surface: ORAL_Surface;
    switch v.tissue {
        case 5u: { surface = oral_gnm_tongue(rest,.28,fp); }
        case 7u: { surface = oral_cavity_mucosa(rest.xy,fp); }
        case 6u: {
            surface = oral_tooth_enamel(vec2f(0,22.0*(1.0-v.uv.y)),vec2f(9,22),recipe.enamel,fp);
            let light = ORAL_Light(ORAL_Lamp(kl.dir,kl.irradiance*vis),fl,vec3f(.08));
            return oral_shade(surface,openpbr_frame(n,vec3f(1,0,0)),view,light);
        }
        default: {
            surface = oral_dental_surface(a,p,v.tissue==3u,v.weights.w,recipe.enamel,
                                          hh2_age(),19331u+hh2_subject(),fp);
        }
    }
    let light = oral_aperture_light_visible(a,p,kl,fl,mix(.35,1.,vis));
    return oral_shade(surface,oral_arch_frame(n,v.tissue!=4u),view,light);
}

fn hh2_level(map: texture_2d<f32>, uv: vec2f, delta: vec2f, lod: f32) -> vec4f {
    let size = 1024.*exp2(-lod);
    let origin = select(vec2f(0),vec2f(1024,1024.-2.*size),lod>0.);
    let a = origin+clamp((uv-delta)*size,vec2f(.5),vec2f(size-.5));
    let b = origin+clamp((uv+delta)*size,vec2f(.5),vec2f(size-.5));
    let dim = vec2f(textureDimensions(map));
    return .5*(textureSampleLevel(map,Linear,a/dim,0.)+textureSampleLevel(map,Linear,b/dim,0.));
}

fn hh2_filtered(map: texture_2d<f32>, uv: vec2f, taps: Aniso2Tap) -> vec4f {
    let lod = clamp(taps.lod,0.,3.);
    return mix(hh2_level(map,uv,taps.delta_st,floor(lod)),
               hh2_level(map,uv,taps.delta_st,ceil(lod)),fract(lod));
}

// Rows of the transport operator are indexed by surface reflectance,
// never by the light level. Creases replace a fraction of the pore field.
// The disjoint areas sum to one even where a pit lands inside a fold.
fn hh2_cavity(rgb: vec3f, pore: f32, crease: f32) -> mat2x3f {
    let origin = vec2f(HH2_CAVITY_ORIGIN)+.5;
    let u = (origin.x+saturate(rgb)*63.)/1536.;
    var direct: vec3f;
    var diffuse: vec3f;
    for (var i=0u;i<3u;i++) {
        let gain = textureSampleLevel(Tier2Relief,Linear,vec2f(u[i],origin.y/1024.),0.);
        let pair = mix(mix(vec2f(1),gain.xy,saturate(pore)),gain.zw,saturate(crease));
        direct[i] = pair.x;
        diffuse[i] = pair.y;
    }
    return mat2x3f(direct,diffuse);
}

// Cook #3 replaces only the narrow key NDF. The ratio leaves the LTC
// directional energy, Smith term and film Fresnel in hh2_reflection.
fn hh2_glint(h: vec3f, fp_major: f32, rough: vec2f, uv_mm: vec2f,
             seed: u32, density: f32) -> f32 {
    let base = krg_lobe(h,fp_major,rough,density);
    if base.weight<=0. { return 1.; }
    let field = krg_eval_aniso_field(h,fp_major,rough,uv_mm,seed,density);
    return field/max(base.ggx,1e-8);
}

fn hh2_diffuse_box(box: HH2_Emitter, lobe: LTC_Lobe) -> vec3f {
    return box.radiance*ltc_softbox_two_zone(box.rect,lobe);
}

fn hh2_reflection(lobe: SM_Lobe, f0: f32, view: vec3f, key: HH2_Emitter,
                  fill: HH2_Emitter, rim: HH2_Emitter, vis: vec2f, glint: f32, clip_k: f32) -> vec3f {
    let n = transpose(lobe.to_local)[2];
    var fitted = ltc_ggx(n,view,lobe.alpha,f0);
    // Keep the fit's shape but use the compensated DFG energy actually
    // debited by sm_prepare. The strip evaluates GGX directly.
    fitted.albedo = lobe.albedo;
    let front = vis.x*glint*hh2_diffuse_box(key,fitted)+hh2_diffuse_box(fill,fitted);
    let strip = vis.y*rim.radiance*lobe.compensation*ltc_rim_quadrature_2x5(rim.rect,n,view,lobe.alpha,f0);
    return sm_ines_rational_clip(front+strip,clip_k);
}

// Evaluate narrow specular once, rationally clipping the smooth base envelope
// (zero waxy glare) while applying zero-mean Kac-Rice micro-oil sparkles with
// a high-ceiling shoulder so raised cobblestone domes catch living glints.
fn hh2_reflection_narrow(lobe: SM_Lobe, f0: f32, view: vec3f, key: HH2_Emitter,
                         fill: HH2_Emitter, rim: HH2_Emitter, vis: vec2f,
                         glint_delta: f32, clip_k: f32, glint_clip_k: f32) -> vec3f {
    let n = transpose(lobe.to_local)[2];
    var fitted = ltc_ggx(n,view,lobe.alpha,f0);
    fitted.albedo = lobe.albedo;
    let key_spec = vis.x*hh2_diffuse_box(key,fitted);
    let fill_spec = hh2_diffuse_box(fill,fitted);
    let strip = vis.y*rim.radiance*lobe.compensation*ltc_rim_quadrature_2x5(rim.rect,n,view,lobe.alpha,f0);
    let base = sm_ines_rational_clip(key_spec+fill_spec+strip,clip_k);
    let delta = key_spec*glint_delta;
    let pos = sm_ines_rational_clip(max(vec3f(0),delta),glint_clip_k);
    let neg = min(vec3f(0),delta);
    return max(vec3f(0),base+pos+neg);
}

fn hh2_ambient(n: vec3f, rig: PLENS_StudioRig) -> vec3f {
    return mix(rig.ambient_bot,rig.ambient_top,.5+.5*n.y);
}

struct HH2_Lips {
    pigment: f32,
    lip_spec: f32,
    wet: SM_Wetness,
}

const HH2_DRY_SKIN = HH2_Lips(0.,0.,SM_Wetness(0.,0.,0.,1.));
const HH2_PILLOW_COVERAGE = .60;

// W holds signed 3D distance to the neutral half-weight contour in mm. The
// atlas, GI and camera must share this edge even at different mip levels.
fn hh2_human_lips(v: HH2_Surface) -> HH2_Lips {
    let s = hh2_subject();
    let d_mm = v.weights.w;
    let half_mm = select(1.8,2.25,s==4u);
    if d_mm<=-half_mm-.25 { return HH2_DRY_SKIN; }
    let rest_mm = v.rest_skin.xyz;
    let noise = clamp(bcc_noise(rest_mm/1.35,19331u+71u*s+137u).x,-1.,1.);
    let edge_mm = d_mm+.25*noise;
    let pigment = smoothstep(-half_mm,half_mm,edge_mm);
    let satin = smoothstep(-.5,half_mm,edge_mm);

    // Only the lower pillow carries saliva. Leave the corners, upper lip
    // and outer millimetre dry, even where the mesh weights overlap.
    let lower = smoothstep(.15,.90,v.weights.y-v.weights.x);
    let pillow = lower*(1.-smoothstep(12.,22.,abs(rest_mm.x)))*smoothstep(1.,2.8,d_mm);
    let cov = HH2_PILLOW_COVERAGE*pillow*mix(.75,1.,smoothstep(-.32,.32,noise));
    return HH2_Lips(pigment,satin,SM_Wetness(cov,.08*cov,.22*cov,1.));
}

fn hh2_lips(v: HH2_Surface, oxy: f32) -> HH2_Lips {
    if !hh2_has_tusks() { return hh2_human_lips(v); }
    // Retain the Orc's olive-umber border and film around the tusks.
    let w = v.weights.x+v.weights.y;
    let edge = w+v.weights.w;
    if edge<=0. { return HH2_DRY_SKIN; }
    let noise = bcc_noise(v.rest_skin.xyz/2.2,19331u+71u*hh2_subject()+137u).x;
    let lip = smoothstep(.04,.95,edge+smoothstep(0.,.2,edge)*(.06*(oxy-.5)+.08*noise));
    let lip_spec = smoothstep(.24,.92,w+.04*(oxy-.5))*smoothstep(.46,.90,edge);
    let lower_pillow = smoothstep(.08,.92,v.weights.y);
    // edge = .5 + signed distance / 2.7 mm. Keep the saliva shoreline
    // inside the vermilion, broken up by the same moist patches as pigment.
    let shore = smoothstep(.56,1.,edge+.05*noise);
    let cov = .34*lip_spec*shore*mix(.62,1.,lower_pillow)*mix(.68,1.,smoothstep(-.32,.32,noise));
    let saliva = cov*(.45+.55*lower_pillow);
    return HH2_Lips(lip,lip_spec,SM_Wetness(cov,.08*saliva,.22*saliva,1.));
}

fn hh2_scar(rest: vec3f) -> f32 {
    let gain = SHPM_CREASES[hh2_subject()].scar_bevel;
    if gain<=0. { return 0.; }
    // The same signed field includes the orbital fade in the fold shader.
    return gain*shpm_scar_mm(rest,vec2f(20,336),vec2f(48,258)).x;
}

fn hh2_pigment(v: HH2_Surface, r: HH2_Recipe, pigment: vec4f, variation: vec2f,
                oxy: f32, lips: HH2_Lips, crease: f32, scar: f32) -> vec4f {
    let rest = v.rest_skin.xyz;
    let nose = (1.-smoothstep(9.,25.,abs(rest.x)))*smoothstep(247.,270.,rest.y)
             * (1.-smoothstep(293.,315.,rest.y))*smoothstep(102.,129.,rest.z);
    // The malar pad follows face scale. The tear trough stays in the
    // unscaled socket frame used by shpm_orbital_relief, even on a wide jaw.
    let shape = HH2_SHAPES[hh2_subject()];
    let frames = shpm_meso_frames(rest,shape);
    let cheek = mix(vec3f(42,268,116),vec3f(47,280,110),saturate(shape.silvan));
    let malar = shpm_pad(frames.p_face,cheek,vec3f(19,15,22)).x;
    let trough = shpm_pad(frames.p_eye,vec3f(30.5,287.8,113.5),vec3f(16,6.5,14)).x;
    let fractions = exp(pigment.xy+variation);
    let blood = fractions.y*(1.+.28*nose+.12*crease+.14*malar+.10*trough)*(.30+oxy);
    var rho = skm_sample_albedo(fractions.x,blood,pigment.z,1.-.13*saturate(v.weights.z));
    // KM has a fixed Hb/O2 spectrum. Model the extra red absorption of
    // venous blood as optical depth, separate from the increased Hb load.
    let oxygenation = saturate(oxy-.08*trough);
    rho.r *= exp(-12.*blood*(oxy-oxygenation));
    // Bile alone barely shifts red/green under dense epidermal melanin.
    // Keep the spectral table universal and tint its linear output once.
    var mottle = .5;
    if any(r.tint_lo!=r.tint_hi) {
        mottle = saturate(.5+.55*bcc_noise(rest/24.,4193u).x+.35*bcc_noise(rest/7.5,4211u).x);
    }
    rho *= mix(r.tint_lo,r.tint_hi,mottle);
    rho = mix(rho,vec3f(.115,.068,.048),.72*saturate(-scar/2.2));
    rho = mix(rho,vec3f(.175,.158,.098),.40*saturate(scar/1.5));
    // The metric feather extends beyond the last classified lip vertex.
    // Fade to the mean there instead of drawing an upper-lip stripe below
    // the lower lip when both interpolated anatomical weights vanish.
    let w = v.weights.x+v.weights.y;
    let lower = mix(.5,saturate(v.weights.y/max(.001,w)),smoothstep(0.,.25,w));
    let lip_rgb = mix(r.upper,r.lower,lower);
    let flush = .55*variation.y+.12*(oxy-r.pigment.z);
    // Apply the pigment fraction once, before both halves of the Burley
    // split. Reducing the film mask here would erase the pleats as well.
    let opacity = mix(r.lip_mix.x,r.lip_mix.y,lower)*lips.pigment;
    rho = mix(rho,lip_rgb*exp(vec3f(.55,.85,1.)*flush),opacity);
    return vec4f(sm_wet_albedo(rho,lips.wet),blood);
}

struct HH2_Irradiance {
    @location(0) albedo: vec4f,
    @location(1) direct: vec4f,
    @location(2) outgoing: vec4f,
}

// E/pi throughout. The seed is outgoing diffuse radiance at the hit UV.
// A single 16-stratum gather adds only the occluding surface's bounce.
@fragment fn hh2_irradiance_fs(v: HH2_Surface) -> HH2_Irradiance {
    let p = v.p_ao.xyz;
    let n = normalize(v.normal_rate.xyz);
    let rig = hh2_studio(true);
    let key = hh2_emitter(rig.key,p);
    let fill = hh2_emitter(rig.fill,p);
    let rim = hh2_emitter(rig.rim,p);
    let a = hh2_level(Tier2Albedo,v.uv,vec2f(0),1.);
    let slope = hh2_level(Tier2Relief,v.uv,vec2f(0),1.);
    let lips = hh2_lips(v,slope.w);
    let r = HH2_RECIPES[hh2_subject()];
    let scar = hh2_scar(v.rest_skin.xyz);
    let c = hh2_pigment(v,r,a,vec2f(0),slope.w,lips,max(0.,-scar/SHPM_SCAR_DEPTH_MM),scar);
    let roots = dg_anatomical_roots(v.uv,v.rest_skin.xyz,v.weights.xyz,dot(n,normalize(key.rect.center)),hh2_groom());
    let rho = saturate(c.rgb*roots.albedo_mul);
    let diffuse = ltc_lambert(n);
    let e = roots.direct_vis*(roots.light.x*hh2_visibility(KeyZ,p,n,0u)*hh2_diffuse_box(key,diffuse)
          + hh2_diffuse_box(fill,diffuse)+roots.light.y*hh2_visibility(RimZ,p,n,2u)*hh2_diffuse_box(rim,diffuse))
          + roots.ambient_vis*v.p_ao.w*hh2_ambient(n,rig);
    // Sum successive diffuse returns before the single stratified gather.
    let mb_rho = rho/max(vec3f(.35),1.-.52*rho);
    return HH2_Irradiance(vec4f(rho,1),vec4f(e,roots.ambient_vis),vec4f(.96*mb_rho*e,1));
}

// Preserve the finite box response (including penumbra) and add the
// projected change in each local cosine relative to the deep normal.
fn hh2_local(box: HH2_Emitter, skin: SM_Skin, vis: f32) -> mat3x3f {
    let cosines = sm_burley_cosines(skin,normalize(box.rect.center));
    let deep = hh2_diffuse_box(box,ltc_lambert(skin.n_wide));
    let micro = max(vec3f(0),deep+box.facing*(cosines.x-cosines.z));
    let mid = max(vec3f(0),deep+box.facing*(cosines.y-cosines.z));
    return mat3x3f(micro,mid,deep)*vis;
}

fn hh2_ear_beam(z: texture_depth_2d, p: vec3f, n: vec3f, id: u32,
                lamp: HH2_Emitter, sigma: vec3f) -> vec3f {
    let clip = hh2_shadow_position(p,id);
    let last = vec2i(textureDimensions(z))-1;
    let q = clamp(vec2i((clip.xy*vec2f(.5,-.5)+.5)*vec2f(last+1)),vec2i(0),last);
    // The same depth path measures cartilage and rejects skull occlusion.
    let d = (clip.z-textureLoad(z,q,0))*520.;
    let receive = saturate(-dot(n,normalize(lamp.rect.center)))*(1.-smoothstep(7.,16.,d));
    return lamp.facing*receive*vec3f(.369,.215,.130)*exp(-sigma*max(1.75,d));
}

fn hh2_skin(v: HH2_Surface, geom: vec3f, n: vec3f, view: vec3f, dp: mat2x3f, fp_major: f32, fold_crease: f32,
            rig: PLENS_StudioRig, vis: f32, r: HH2_Recipe) -> HH2_Plates {
    let s = hh2_subject();
    let rest = v.rest_skin.xyz;
    let seed = 19331u+71u*s;
    let chart = sm_chart_footprint(v.pu,v.pv,dp[0],dp[1],1024.,3.);
    let pigment = hh2_filtered(Tier2Albedo,v.uv,chart.taps);
    let slope = hh2_filtered(Tier2Relief,v.uv,chart.taps);
    let lips = hh2_lips(v,slope.w);
    let scar = hh2_scar(rest);
    let key = hh2_emitter(rig.key,v.p_ao.xyz);
    let fill = hh2_emitter(rig.fill,v.p_ao.xyz);
    let k = normalize(key.rect.center);
    let groom = hh2_groom();
    let roots = dg_anatomical_roots(v.uv,rest,v.weights.xyz,dot(n,k),groom);
    let rim = hh2_emitter(rig.rim,v.p_ao.xyz);
    let rim_vis = hh2_visibility(RimZ,v.p_ao.xyz,n,2u);
    let shadow = vec2f(vis,rim_vis)*roots.light*roots.direct_vis;
    let style_mix = hh2_style();
    var cel = vec3f(0);
    var albedo_y = 0.;
    if style_mix>0. {
        // Suppress fine pigment in log space only on the illustrated
        // branch. Keep the spectral recipe, malar flush and lip feather.
        let clean = vec4f(mix(log(r.pigment.xy),pigment.xy,.15),pigment.zw);
        let pigment_cel = hh2_pigment(v,r,clean,vec2f(0),slope.w,lips,fold_crease,scar);
        let paint = saturate(pigment_cel.rgb*roots.albedo_mul);
        albedo_y = dot(paint,STYL_LUMA);
        let plane = normalize(mix(geom,n,.22));
        cel = styl_eval_facial_planes(paint,plane,view,k,normalize(rim.rect.center),
                                     shadow,lips.lip_spec,styl_preset(1u));
        cel *= mix(.65,1.,v.p_ao.w)*(1.-.32*fold_crease);
        cel = dg_skin_undercoat(cel,rest,roots,groom);
        // At the endpoint even vellus should pick up the cel color.
        if style_mix>=1. { return hh2_cel(hh2_solid(cel),cel,geom,STYL_SKIN,albedo_y); }
    }
    let moments = hh2_filtered(Tier2Moments,v.uv,chart.taps);
    // Beyond the coarsest packed mip the mean disappears. Preserve its
    // raw second moment for the single variance debit in sm_prepare_film.
    let keep_atlas = 1.-smoothstep(1.,3.,chart.taps.eff_tx/8.);
    let relief = sm_chart_relief(chart,keep_atlas*slope.xy,moments.xyz*HH2_MOMENT_SCALE);
    let nose = (1.-smoothstep(9.,25.,abs(rest.x)))*smoothstep(247.,270.,rest.y)
             * (1.-smoothstep(293.,315.,rest.y))*smoothstep(102.,129.,rest.z);
    let forehead = smoothstep(313.,339.,rest.y);
    let ear = saturate(v.weights.z);
    let lip = lips.pigment;
    let lip_spec = lips.lip_spec;
    let age = shpm_eval_aging(hh2_age());
    let dark = sm_melanin_darkness(r.pigment.x,r.film.y);
    let lid = 1.-smoothstep(6.,16.,distance(rest.xy,hh2_eye_center(rest.x>0.).xy));
    let aged = smoothstep(24.,80.,age.years);
    // Oil pores shrink on eyelids/lips, but Nobody-grade cobblestone micro-cells
    // stay strong right across the lower eyelid, tear trough, and malar cheek!
    let pore_gain = r.film.z*(1.+.36*nose)*(1.-.88*lip)*(1.-.78*lid)*(1.-.62*ear);
    let cell_gain = r.film.z*(1.+.34*lid*(.55+.65*aged))*(1.-.80*lip)*(1.-.45*ear);
    var detail = sm_skin_detail_split(rest,fp_major,pore_gain,cell_gain,seed);
    // Keep high-melanin dark skin (s1) clean luminous bronze without mottled blotches.
    let mel_damp = mix(1.0, 0.28, dark);
    detail.log_mel_blood.x *= mel_damp;
    // Crisp high-freq dendritic broken red capillaries (alar crease, nose sidewalls, malar)
    // and dark nose-bridge pore crater deepening at both portrait and 1:1 macro.
    let alar = smoothstep(8.,13.,abs(rest.x))*(1.-smoothstep(19.,27.,abs(rest.x)))
             * smoothstep(245.,253.,rest.y)*(1.-smoothstep(266.,276.,rest.y))*smoothstep(102.,118.,rest.z);
    let malar_c = smoothstep(16.,28.,abs(rest.x))*(1.-smoothstep(46.,60.,abs(rest.x)))
                * smoothstep(254.,265.,rest.y)*(1.-smoothstep(288.,300.,rest.y))*smoothstep(88.,108.,rest.z);
    let cap_k = sm_band_keep(fp_major,.22,1.12);
    var cap_oxy = 0.;
    if cap_k>0. && (alar+nose+malar_c)>0.01 {
        let cap_w = (1.20*alar+.62*nose+.75*malar_c)*(1.-lip)*(1.-lid);
        let cap_g = array<f32,5>(1.30,.14,.30,.40,1.50)[s]*(.45+.80*aged);
        let cw = rest + 0.55*bcc_noise(rest/2.6,seed+211u).yzw;
        let f1 = bcc_noise(cw/1.12,seed+223u).x;
        let f2 = bcc_noise(cw/0.58,seed+227u).x;
        let cap_env = smoothstep(0.04,0.50,bcc_noise(rest/5.8,seed+229u).x);
        let trunk = (1.-smoothstep(0.,.052+.03*fp_major,abs(f1)))*smoothstep(-.22,.45,f2);
        let branch = (1.-smoothstep(0.,.046+.03*fp_major,abs(f2)))*(1.-smoothstep(0.,.16,abs(f1)));
        let vessel = saturate(0.95*trunk+0.78*branch)*cap_env;
        let cap_val = cap_k*cap_w*cap_g*vessel;
        detail.log_mel_blood.y += 1.15*cap_val;
        cap_oxy = 0.18*cap_val;
    }
    let pit_keep = sm_band_keep(fp_major,.32,1.38);
    let pit_raw = saturate(1.-detail.spec_mul)*(1.-lip)*pit_keep;
    // Deepen melanin inside resolved nose-bridge/alar pore craters (tamed on dark skin).
    detail.log_mel_blood.x += 0.30*mel_damp*(nose+0.75*alar)*pit_raw;
    var furrow_h = 0.;
    if lip>.01 {
        // Unresolved pleat slopes broaden GGX. Keep the banks shallow and
        // put the contrast in the resolved vertical grooves.
        let strength = select(.25,.38,s==3u)*lip*(1.+.42*smoothstep(38.,80.,age.years));
        let scale = select(vec3f(1.,.065,.18),vec3f(1.,.09,.30),s==3u);
        let warp = bcc_noise(rest/3.5,seed+97u);
        let x = rest.x+.26*warp.x;
        let axis = vec3f(1,0,0)+(.26/3.5)*warp.yzw;
        let sp = fp_major*fp_major/12.;
        for (var i=0u; i<2u; i++) {
            let pitch = select(.85,.36,i==1u);
            let amp = strength*select(1.,.56,i==1u);
            let keep = plens_band_resolve(.22*pitch,sp);
            let field = bcc_noise(vec3f(x,rest.yz)*scale/pitch,seed+101u+i);
            detail.gradient += amp*keep*(axis*field.y+vec3f(0.,scale.yz*field.zw));
            detail.variance_trace += .65*amp*amp*(1.-keep*keep);
            furrow_h += keep*select(1.,.56,i==1u)*field.x;
        }
    }
    // Cartilage uses (back, up, out) in units of pinna height.
    let ear_coord = vec3f(24.-rest.z,rest.y-289.,abs(rest.x)-75.)/60.;
    let border = shpm_eval_metric_borders(v.uv,ear_coord,v.normal_rate.w,age.crease_gain,
                                          hh2_expr(),SHPM_CREASES[s],shpm_uv_metric(v.pu,v.pv));
    // fold_crease already includes the recessed side of the 3D scar.
    // The UV bevel is offset from that trench and would shade both banks.
    let crease = saturate(fold_crease+.64*lip*max(0.,-furrow_h)
                      +.31*max(border.upper_tarsal,border.alar_base)
                      +.16*max(0.,-border.philtrum_ridge)+.18*border.nostril_rim
                      +.24*max(0.,-border.nasolabial)+.18*max(0.,-border.ear_rim));
    let c = hh2_pigment(v,r,pigment,detail.log_mel_blood,saturate(slope.w-cap_oxy),lips,crease,scar);
    let rho = saturate(c.rgb*roots.albedo_mul);
    let blend = vec3f(forehead,nose,max(0.,1.-forehead-nose));
    let neck = 1.-smoothstep(163.,211.,rest.y);
    let chin = smoothstep(170.,200.,rest.y)*(1.-smoothstep(211.,229.,rest.y));
    let oil = saturate(slope.z+.17*chin-.22*neck);
    let zone = vec2f(dot(blend,r.narrow),dot(blend,r.broad))
             + vec2f(.05,.07)*neck+vec2f(.02,.035)*ear-vec2f(.025,.02)*chin;
    // The dry banks reflect a wider swath of the box than a film-covered
    // ridge. Match the pleat normal's footprint as its contrast fades.
    let furrow = saturate(-1.6*furrow_h)*lip_spec;
    let upper = saturate(v.weights.x);
    var dry_width = mix(.165,.190,upper)+.010*furrow;
    var width = .150+.010*furrow;
    var film_fraction = lips.wet.coverage/HH2_PILLOW_COVERAGE;
    if s==3u {
        width = mix(.170,.225,upper)+.035*furrow;
        film_fraction = lips.wet.coverage/.34;
        dry_width = width+.035*(1.-film_fraction);
    }
    // Pore coverage lives in detail.spec_mul. Apply it to both widths
    // here and let sm_prepare_film multiply it into the share just once.
    let groove = sm_groove_occlusion(1.-.21*crease-.12*pigment.w-select(.06*furrow,0.,s==3u),1.);
    let spatial = sm_skin_alpha_spatial(zone,oil,dark,detail.spec_mul*groove);
    let alpha = mix(spatial,vec2f(dry_width,.395+.035*furrow),lip_spec);
    let rate = abs(v.normal_rate.w);
    let f0 = sm_tzone_f0_mul(r.f0_tzone,saturate(forehead+nose),dark);
    let dry = sm_prepare_film(n,view,relief,detail,rate*dp[0],rate*dp[1],alpha,oil,groove,
                              DfgLut,f0,mix(.16,.30,smoothstep(24.,80.,age.years)));
    let mesh_var = rate*rate*12.*plens_fp_box_var_mm2(dp);
    let skin = sm_wet_skin(dry,lips.wet,vec4f(0),view,k,relief.w+detail.variance_trace,mesh_var,width,
                           vec2f(lips.wet.coverage,v.weights.x),groove,DfgLut);
    let local = (hh2_local(key,skin,vis*roots.light.x)+hh2_local(fill,skin,1.)+hh2_local(rim,skin,rim_vis*roots.light.y))*roots.direct_vis;
    let coord = clamp(v.uv,vec2f(.5/512.),vec2f(511.5/512.))*vec2f(.5,1);
    let wide = textureSampleLevel(Transport,Linear,coord,0.);
    let bounce = textureSampleLevel(Transport,Linear,coord+vec2f(.5,0),0.);
    // Irradiance is still unpigmented. Obliquity belongs to each patch,
    // independent of the camera's horizontal component in head space.
    let grazing = sqrt(max(0.,1.-pow(saturate(dot(n,view)),2.)));
    let tint = clamp(rho/max(.02,dot(rho,vec3f(.299,.587,.114))),vec3f(.65),vec3f(1.35));
    let ambient = sm_ines_sidelight_sh(mix(vec3f(1),tint,.38),hh2_ambient(n,rig),grazing,dark);
    let indirect = roots.ambient_vis*(ambient*v.p_ao.w+bounce.rgb);
    let d = sm_burley_d_mm(r.pigment.y)*r.sss;
    let wr = sm_burley_weights(d.x);
    let wg = sm_burley_weights(d.y);
    let wb = sm_burley_weights(d.z);
    var direct = vec3f(0);
    var local_weight = vec3f(0);
    for (var i=0u;i<3u;i++) {
        let weight = vec3f(wr[i],wg[i],wb[i]);
        direct += weight*local[i];
        local_weight += weight;
    }
    // Treat spatially scattered light as diffuse at the exit aperture.
    // wide.rgb already contains the first sqrt(A) and its validity mass.
    let discrete = rho*mix(local[0],direct,wide.a);
    let scattered = rho*indirect*mix(vec3f(1),local_weight,wide.a)+sqrt(rho)*wide.rgb;
    let pit = pit_raw;
    let nose_pore = (nose+0.8*alar)*pit;
    let cavity = hh2_cavity(rho,.46*pigment.w+.36*pit+.24*nose_pore,.68*crease);
    var body = skin.diffuse_pass*(cavity[0]*discrete+cavity[1]*scattered);
    body = dg_skin_undercoat(body,rest,roots,groom);
    var glint_delta = 0.;
    if fp_major<.44 && vis>0. {
        let h = skin.narrow.to_local*weye_unit(k+view);
        let rough = vec2f(min(.44,sqrt(skin.narrow.alpha)));
        let density = textureLoad(Tier2Moments,HH2_CAVITY_ORIGIN,0).xy;
        // Blend two stationary fields. Interpolating density itself
        // would move every cell as the wet edge crossed a lip pleat.
        var oil_field = 1.;
        var lip_field = 1.;
        if lip_spec<1. {
            oil_field = hh2_glint(h,fp_major,rough,rest.xy+vec2f(.37,-.29)*rest.z,seed,density.x);
        }
        if lip_spec>0. {
            // The narrow lobe's tangent follows X, across the furrows.
            lip_field = hh2_glint(h,fp_major,rough*vec2f(1.12,1./1.12),rest.xy,seed+1013u,density.y);
        }
        let field = mix(oil_field,lip_field,lip_spec);
        let omega = length(cross(key.rect.u,key.rect.v))/dot(key.rect.center,key.rect.center);
        // Gate micro-oil sparkles onto raised cobblestone crests so pits stay matte,
        // while keeping E[glint_delta] = 0 for <= 1.5% cross-scale zoom stability.
        let crest = mix(.20,1.40,smoothstep(.85,1.52,detail.spec_mul));
        let film = mix(.55+.45*oil,.45+.55*film_fraction,lip_spec)*crest;
        glint_delta = (field-1.)*film/(1.+.55*omega);
    }
    // Keep broad sheath tightly compressed (zero plastic wax) while letting
    // pinpoint narrow-lobe micro-oil glints sparkle cleanly on raised cell crests.
    let compression = smoothstep(.10,1.,dark);
    let clip_k = mix(mix(0.78,1.85,compression),SM_INES_LIP_CLIP_K,lip_spec);
    let glint_clip_k = mix(mix(0.22,0.58,compression),0.65,lip_spec);
    let broad_k = mix(mix(.85,.50*SM_INES_CLIP_K,compression),SM_INES_LIP_CLIP_K,lip_spec);
    let sharp = hh2_reflection_narrow(skin.narrow,skin.f0,view,key,fill,rim,shadow,glint_delta,clip_k,glint_clip_k);
    let broad = hh2_reflection(skin.broad,skin.f0,view,key,fill,rim,shadow,1.,broad_k);
    let spec_tint = mix(sm_grazing_spec_rolloff(n,view,rho,dark),vec3f(1),lip_spec);
    let gloss = spec_tint*mix(broad,sharp,skin.narrow_share);
    if hh2_audit()==1u { return hh2_solid(4.*gloss); }
    let veil = smoothstep(.16,.65,broad.g/(broad.g+body.g+1e-6));
    body = mix(body,SM_GRENK*dot(body,vec3f(.2126,.7152,.0722)),veil*.25*(1.-.88*dark));
    if hh2_audit()==2u {
        // Export oil for reconstructing the old width on the same patch.
        // The third channel is linear luminance before lens and development.
        return hh2_solid(vec3f(spatial.x,oil,dot(body+gloss,vec3f(.2126,.7152,.0722))));
    }
    var through = vec3f(0);
    if ear>0. {
        let gain = array<f32,5>(2.2,1.8,2.6,1.4,2.)[s];
        through = gain*ear*(roots.light.y*hh2_ear_beam(RimZ,v.p_ao.xyz,n,2u,rim,r.ear_sigma)
                + .35*roots.light.x*hh2_ear_beam(KeyZ,v.p_ao.xyz,n,0u,key,r.ear_sigma));
        through += .045*ear*vis*key.facing*pow(saturate(dot(n,weye_unit(k+view))),49.);
    }
    var photo = HH2_Plates(vec4f(body,1),vec4f(gloss+through,c.a),vec4f(1,1,1,lip),vec4f(0));
    if style_mix<=0. { return photo; }
    // Vellus reads Plate * AlbedoPlate. Interpolate its backing color
    // through the transition without blending Plate itself a second time.
    let backing = mix(vec3f(1),cel/max(body,vec3f(.0001)),style_mix);
    photo.albedo = vec4f(backing,lip);
    return hh2_cel(photo,cel,geom,STYL_SKIN,albedo_y);
}

@fragment fn hh2_head_fs(v: HH2_Surface) -> HH2_Plates {
    var camera = hh2_camera();
    if hh2_audit()==1u {
        camera = plens_build_camera(0u,4u,hh2_yaw(),vec2f(frame.size.xy));
        camera.pixel_scale_at_1mm *= plens_framing_mm(hh2_closeup()).w/plens_framing_mm(4u).w;
    }
    let p = v.p_ao.xyz;
    let view = plens_view_dir(camera,p);
    let geom = faceForward(normalize(v.normal_rate.xyz),-view,v.normal_rate.xyz);
    let dp = plens_world_fp_mm(camera,p,geom);
    let fp_major = max(.001,sm_fp_major(dp));
    var n = geom;
    var fold_crease = 0.;
    // Only exterior skin receives folds. The shape field guards the
    // aperture and lip seal independently of the rig's vertex pins.
    if v.tissue==0u && v.rest_skin.w>0. {
        let a = HH2_SHAPES[hh2_subject()];
        let folds = shpm_eval_micro_folds(v.rest_skin.xyz,geom,a,hh2_age(),hh2_muscle(hh2_expr(),a),fp_major);
        let weight = smoothstep(0.,1.,v.rest_skin.w);
        n = normalize(geom+weight*folds.d_normal);
        fold_crease = weight*folds.crease_sharpness;
    }
    if hh2_audit()==4u { return hh2_solid(.5+.5*n); }
    // Keep the shadow receiver on the geometry as relief bands fade.
    let vis = hh2_visibility(KeyZ,p,geom,0u);
    if hh2_clay() { return hh2_matte(v,n,view,hh2_emitter(hh2_box(0u),p),vis); }
    let r = HH2_RECIPES[hh2_subject()];
    let fp = max(.001,sqrt(length(cross(dp[0],dp[1]))));
    switch v.tissue {
        case 0u: { return hh2_skin(v,geom,n,view,dp,fp_major,fold_crease,hh2_studio(true),vis,r); }
        case 1u, 2u: { return hh2_eye(v,view,fp,hh2_studio(false),vis,r); }
        case 3u, 4u, 5u, 6u, 7u: {
            let rgb = hh2_oral(v,n,view,fp,hh2_studio(true),vis,r);
            if hh2_style()<=0. { return hh2_solid(rgb); }
            // Share one contour class so teeth do not form a black grid.
            let cel = rgb*mix(.78,1.12,smoothstep(.14,.18,dot(rgb,STYL_LUMA)));
            return hh2_cel(hh2_solid(rgb),cel,geom,STYL_ORAL,0.);
        }
        case 8u: {
            let rig = hh2_studio(false);
            let key = hh2_emitter(rig.key,p);
            let fill = hh2_emitter(rig.fill,p);
            let wet = WEYE_Vertex(p,n,vec3f(.24,.115,.095),1.,.09);
            let light = weye_shade_wet_vertex(wet,view,hh2_eye_lamp(key,vec3f(1),vis,vec2f(.18,.22)),
                hh2_eye_fill(fill,vec3f(1)),hh2_ambient(n,rig));
            if hh2_style()<=0. { return hh2_solid(light.rgb); }
            return hh2_cel(hh2_solid(light.rgb),light.rgb,geom,STYL_EYE,0.);
        }
        default: { return hh2_solid(vec3f(1,0,1)); }
    }
}
