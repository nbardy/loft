// SPDX-License-Identifier: Apache-2.0
//@import "common_abi.wgsl"
//@import "../../stdlib/groom/dual_groom_v2.wgsl"
//@import "../../stdlib/character/continuum_shape_macro.wgsl"
//@import "../../stdlib/character/living_huy.wgsl"
//@import "../../stdlib/lighting/ltc_rect.wgsl"
//@import "../../stdlib/skin/km_lut.wgsl"
//@import "../../stdlib/skin/micro_breakup.wgsl"
//@import "../../stdlib/materials/kac_rice_glints.wgsl"
//@import "../../stdlib/character/wet_eye_optics.wgsl"
//@import "../../stdlib/character/oral_aperture.wgsl"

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

fn hh2_studio() -> PLENS_StudioRig {
    var rig = plens_make_studio_rig(HH2_AIM,hh2_rig(),0.);
    if hh2_rig()==0u {
        let s = hh2_subject();
        // At 24 degrees the heavy supraorbital ridge intercepts the
        // reflected key 7.4 mm from the left cornea, beyond the lid.
        let k = array<vec4f,5>(vec4f(-36,25,1450,2200),vec4f(-35,24,1550,2250),
            vec4f(-34,23,1700,2300),vec4f(-36,18,1350,2050),vec4f(-38,24,1850,2350))[s];
        let f = array<vec4f,5>(vec4f(52,15,3800,2600),vec4f(48,14,4000,2700),
            vec4f(50,16,3800,2600),vec4f(54,16,3600,2500),vec4f(48,17,4000,2700))[s];
        let r = array<vec4f,5>(vec4f(129,27,300,1400),vec4f(136,22,360,1600),
            vec4f(148,18,450,1500),vec4f(132,24,320,1450),vec4f(134,28,340,1500))[s];
        let d = array<vec3f,5>(vec3f(1280,1550,1380),vec3f(1250,1500,1280),
            vec3f(1320,1550,1150),vec3f(1300,1500,1300),vec3f(1300,1500,1360))[s];
        let power = array<vec3f,5>(vec3f(.96,.37,.18),vec3f(1.04,.42,.28),vec3f(.94,.38,.44),
            vec3f(1.02,.39,.30),vec3f(.94,.40,.22))[s];
        let dark = HH2_RECIPES[s].film.y;
        let fill_tint = mix(vec3f(.965,.985,1.015),vec3f(.995,.990,.980),dark);
        let rim_tint = mix(vec3f(1.035,.985,.930),vec3f(1.075,.985,.900),dark);
        rig.key = plens_make_softbox(HH2_AIM,k.x,k.y,d.x,k.z,k.w,power.x,vec3f(1.015,.988,.96),0,0);
        rig.fill = plens_make_softbox(HH2_AIM,f.x,f.y,d.y,f.z,f.w,power.y,fill_tint,0,0);
        rig.rim = plens_make_softbox(HH2_AIM,r.x,r.y,d.z,r.z,r.w,power.z,rim_tint,0,52);
        rig.ambient_bot = vec3f(.052,.044,.038);
        rig.ambient_top = vec3f(.062,.066,.074);
    }
    if hh2_angle()==3u { rig.rim.radiance *= 1.45; }
    return rig;
}

fn hh2_box(id: u32) -> PLENS_Softbox {
    let rig = hh2_studio();
    return array<PLENS_Softbox,3>(rig.key,rig.fill,rig.rim)[id];
}

fn hh2_emitter(id: u32, p: vec3f) -> HH2_Emitter {
    let b = hh2_box(id);
    let factor = plens_nested_form_factor(2.*length(b.u_half_mm),2.*length(b.v_half_mm),b.dist_mm);
    return HH2_Emitter(LTC_Rect(b.center_mm-p,b.u_half_mm,b.v_half_mm),b.radiance,b.radiance*factor/LTC_PI);
}

fn hh2_groom() -> DG_Cfg {
    let k = hh2_emitter(0u,HH2_AIM);
    let r = hh2_emitter(2u,HH2_AIM);
    let shot = vec3f(f32(hh2_angle()),f32(hh2_closeup()),hh2_yaw());
    let scar = select(vec4f(0),vec4f(20,336,48,258),hh2_has_tusks());
    var c = dg_config(hh2_subject(),shot,hh2_tier(),k.rect.center,r.rect.center,k.facing,r.facing,scar);
    if hh2_clay() { c.misc.y = -1.; c.misc.z = 0.; }
    return c;
}

@compute @workgroup_size(1)
fn hh2_groom_cs() {
    let rows = dg_config_rows(hh2_groom());
    for (var i=0u;i<16u;i++) { GroomOut[i] = rows[i]; }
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

fn hh2_visibility(map_z: texture_depth_2d, p: vec3f, n: vec3f, id: u32) -> f32 {
    let q = hh2_shadow_position(p+.55*n,id);
    let dim = vec2i(textureDimensions(map_z));
    let pixel = (q.xy*vec2f(.5,-.5)+.5)*vec2f(dim);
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
        let xy = clamp(vec2i(floor(pixel+search*hh2_vogel(i))),vec2i(0),dim-1);
        let occ = (q.z-textureLoad(map_z,xy,0))*520.;
        if occ>1.2 { total += min(occ,90.); blockers += 1.; }
    }
    if blockers==0. { return 1.; }

    // A tangent plane ceases to predict depth beyond the nose or jaw.
    let pen_mm = clamp((total/blockers)*half_ang*.72,1.4,18.);
    let radius = .25*pen_mm/mm_per_tex;
    let bias = .45+.06*pen_mm;
    let soft = max(.85,.22*pen_mm);
    var vis = 0.;
    for (var i=0u; i<16u; i++) {
        let xy = clamp(vec2i(floor(pixel+radius*hh2_vogel(i))),vec2i(0),dim-1);
        let plane = clamp(dot(slope,vec2f(xy)+.5-pixel)*mm_per_tex,-2.5,2.5);
        let clearance = (textureLoad(map_z,xy,0)-q.z)*520.-plane+bias;
        vis += smoothstep(-soft,.15*soft,clearance);
    }
    return vis/16.;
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
    @location(2) rest_crease: vec4f,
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
    v.rest_crease = HeadPosed[base+2u];
    v.weights = HeadPosed[base+3u];
    v.uv = c.yz;
    v.tissue = u32(c.w);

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
    v.clip = plens_project_clip(hh2_camera(),v.p_ao.xyz);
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
    return HH2_Chart(vec4f(v.p_ao.xyz,1),vec4f(normalize(v.normal_rate.xyz),1),
        vec4f(chart.uv_per_mm[0],chart.uv_per_mm[1]),
        vec4f(v.rest_crease.xyz-vec3f(0,300,0),v.weights.z-v.weights.x-v.weights.y));
}

struct HH2_Plates {
    @location(0) diffuse: vec4f,
    @location(1) specular: vec4f,
    @location(2) albedo: vec4f,
}

fn hh2_solid(rgb: vec3f) -> HH2_Plates {
    return HH2_Plates(vec4f(rgb,0),vec4f(0),vec4f(1));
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

fn hh2_eye(v: HH2_Surface, view: vec3f, fp: f32, key: HH2_Emitter, fill: HH2_Emitter,
           vis: f32, r: HH2_Recipe) -> vec3f {
    let left = v.tissue==1u;
    let eye = hh2_lids(left);
    let axes = weye_gnm_axes(left);
    let p = v.p_ao.xyz;
    let pupil = huy_pupil_radius_mm(180000.,hh2_age());
    let optics = WEYE_Iris(r.iris,pupil,hh2_age(),2701u+79u*hh2_subject()+v.tissue);
    let h = weye_trace_eye(eye,eye.center_mm+axes*(p-eye.center_mm),axes*view,optics,fp);
    let k = hh2_eye_lamp(key,axes,vis,vec2f(.18,.22));
    let f = hh2_eye_fill(fill,axes);
    let rim = hh2_eye_lamp(hh2_emitter(2u,p),axes,hh2_visibility(RimZ,p,v.normal_rate.xyz,2u),vec2f(.13,.56));
    var caustic: WEYE_Caustic;
    if h.iris_weight>0. { caustic = weye_caustic(h.iris_mm,k.direction); }
    let rig = hh2_studio();
    return weye_shade_eye_with_rim(eye,h,k,f,rim,rig.ambient_top,caustic);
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
    let key = hh2_eye_lamp(hh2_emitter(0u,v.p),axes,vis,vec2f(.18,.22));
    let fill = hh2_eye_fill(hh2_emitter(1u,v.p),axes);
    let sky = hh2_studio().ambient_top;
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

fn hh2_oral(v: HH2_Surface, n: vec3f, view: vec3f, fp: f32, key: HH2_Emitter,
            fill: HH2_Emitter, vis: f32, recipe: HH2_Recipe) -> vec3f {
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

    let kl = ORAL_Lamp(normalize(key.rect.center),LTC_PI*key.facing);
    let fl = ORAL_Lamp(normalize(fill.rect.center),LTC_PI*fill.facing);
    let rest = v.rest_crease.xyz;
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

fn hh2_cavity(rgb: vec3f, depth: f32, crease: f32) -> vec3f {
    let u = (1024.5+saturate(rgb)*63.)/1536.;
    let y = (896.5+crease)/1024.;
    let response = vec3f(textureSampleLevel(Tier2Relief,Linear,vec2f(u.r,y),0.).x,
                         textureSampleLevel(Tier2Relief,Linear,vec2f(u.g,y),0.).x,
                         textureSampleLevel(Tier2Relief,Linear,vec2f(u.b,y),0.).x);
    return mix(rgb,response,saturate(depth));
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
    return sm_ines_rational_clip(front,clip_k)
        + vis.y*rim.radiance*lobe.compensation*ltc_rim_quadrature_2x5(rim.rect,n,view,lobe.alpha,f0);
}

fn hh2_ambient(n: vec3f) -> vec3f {
    let rig = hh2_studio();
    return mix(rig.ambient_bot,rig.ambient_top,.5+.5*n.y);
}

fn hh2_lip_wetness(lip: f32, weights: vec2f) -> SM_Wetness {
    let lower_pillow = smoothstep(.08,.92,weights.y);
    let saliva = lip*(.45+.55*lower_pillow);
    return SM_Wetness(lip,.18*saliva,.55*saliva,1.);
}

fn hh2_pigment(v: HH2_Surface, r: HH2_Recipe, pigment: vec4f, variation: vec2f,
                oxy: f32, lip: f32, ear: f32, crease: f32) -> vec4f {
    let rest = v.rest_crease.xyz;
    let nose = (1.-smoothstep(9.,25.,abs(rest.x)))*smoothstep(247.,270.,rest.y)
             * (1.-smoothstep(293.,315.,rest.y))*smoothstep(102.,129.,rest.z);
    let fractions = exp(pigment.xy+variation);
    let blood = fractions.y*(1.+.28*nose+.12*crease)*(.30+oxy);
    var rho = skm_sample_albedo(fractions.x,blood,pigment.z,1.-.13*ear);
    if hh2_has_tusks() {
        let scar = shpm_scar_mm(rest,vec2f(20,336),vec2f(48,258));
        let olive = rho*vec3f(.84,.97,.74);
        rho = mix(olive,vec3f(.14,.085,.058),.72*saturate(-scar.x/2.2));
        rho = mix(rho,vec3f(.24,.185,.135),.28*saturate(scar.x/2.2));
    }
    let lip_rgb = mix(r.upper,r.lower,v.weights.y/max(.001,v.weights.x+v.weights.y));
    rho = mix(rho,lip_rgb*(1.+.55*variation.y),lip);
    return vec4f(sm_wet_albedo(rho,hh2_lip_wetness(lip,v.weights.xy)),blood);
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
    let key = hh2_emitter(0u,p);
    let fill = hh2_emitter(1u,p);
    let rim = hh2_emitter(2u,p);
    let a = hh2_level(Tier2Albedo,v.uv,vec2f(0),1.);
    let slope = hh2_level(Tier2Relief,v.uv,vec2f(0),1.);
    let lip = smoothstep(.18,.86,saturate(v.weights.x+v.weights.y+.04*(slope.w-.5)));
    let r = HH2_RECIPES[hh2_subject()];
    let c = hh2_pigment(v,r,a,vec2f(0),slope.w,lip,v.weights.z,v.rest_crease.w);
    let roots = dg_anatomical_roots(v.uv,v.rest_crease.xyz,v.weights.xyz,dot(n,normalize(key.rect.center)),hh2_groom());
    let rho = saturate(c.rgb*roots.albedo_mul);
    let diffuse = ltc_lambert(n);
    let e = roots.direct_vis*(hh2_visibility(KeyZ,p,n,0u)*hh2_diffuse_box(key,diffuse)
          + hh2_diffuse_box(fill,diffuse)+hh2_visibility(RimZ,p,n,2u)*hh2_diffuse_box(rim,diffuse))
          + roots.ambient_vis*v.p_ao.w*hh2_ambient(n);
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

fn hh2_skin(v: HH2_Surface, n: vec3f, view: vec3f, dp: mat2x3f, fp: f32,
            key: HH2_Emitter, fill: HH2_Emitter, vis: f32, r: HH2_Recipe) -> HH2_Plates {
    let s = hh2_subject();
    let rest = v.rest_crease.xyz;
    let seed = 19331u+71u*s;
    let chart = sm_chart_footprint(v.pu,v.pv,dp[0],dp[1],1024.,3.);
    let pigment = hh2_filtered(Tier2Albedo,v.uv,chart.taps);
    let slope = hh2_filtered(Tier2Relief,v.uv,chart.taps);
    let moments = hh2_filtered(Tier2Moments,v.uv,chart.taps);
    let relief = sm_chart_relief(chart,slope.xy,moments.xyz*HH2_MOMENT_SCALE);
    var detail = sm_kb_portre(rest,dp[0],dp[1],seed);
    let detail_gain = 1.-.85*hh2_style();
    detail.gradient *= detail_gain;
    detail.variance_trace *= detail_gain*detail_gain;
    let nose = (1.-smoothstep(9.,25.,abs(rest.x)))*smoothstep(247.,270.,rest.y)
             * (1.-smoothstep(293.,315.,rest.y))*smoothstep(102.,129.,rest.z);
    let forehead = smoothstep(313.,339.,rest.y);
    let ear = saturate(v.weights.z);
    let lip = smoothstep(.18,.86,saturate(v.weights.x+v.weights.y+.04*(slope.w-.5)));
    let age = shpm_eval_aging(hh2_age());
    var furrow_h = 0.;
    if lip>.01 {
        // Pleats run vertically in rest mm. Carry rejected slope power
        // into the wet lobe as the narrow furrows become subpixel.
        let strength = .22*lip*detail_gain*(1.+.35*smoothstep(38.,80.,age.years));
        let warp = bcc_noise(rest/3.5,seed+97u);
        let x = rest.x+.26*warp.x;
        let axis = vec3f(1,0,0)+(.26/3.5)*warp.yzw;
        let sp = plens_fp_box_var_mm2(dp);
        for (var i=0u; i<2u; i++) {
            let pitch = select(.85,.36,i==1u);
            let amp = strength*select(1.,.48,i==1u);
            let keep = plens_band_resolve(.18*pitch,sp);
            let scale = vec3f(1.,.13,.37);
            let field = bcc_noise(vec3f(x,rest.yz)*scale/pitch,seed+101u+i);
            detail.gradient += amp*keep*(axis*field.y+vec3f(0.,scale.yz*field.zw));
            detail.variance_trace += .65*amp*amp*(1.-keep*keep);
            furrow_h += keep*select(1.,.48,i==1u)*field.x;
        }
    }
    let ear_coord = (vec3f(abs(rest.x),rest.yz)-vec3f(75,289,24))/vec3f(18,36,22);
    let border = shpm_eval_metric_borders(v.uv,ear_coord,v.normal_rate.w,age.crease_gain,
                                          hh2_expr(),SHPM_CREASES[s],shpm_uv_metric(v.pu,v.pv));
    let crease = saturate(v.rest_crease.w+.38*lip*max(0.,-furrow_h)
                      +.31*max(border.upper_tarsal,border.alar_base)
                      +.24*abs(border.nasolabial)+.22*abs(border.scar_bevel)+.18*abs(border.ear_rim));
    let c = hh2_pigment(v,r,pigment,detail_gain*detail.log_mel_blood,slope.w,lip,ear,crease);
    let k = normalize(key.rect.center);
    let groom = hh2_groom();
    let roots = dg_anatomical_roots(v.uv,rest,v.weights.xyz,dot(n,k),groom);
    let rho = saturate(c.rgb*roots.albedo_mul);
    let blend = vec3f(forehead,nose,max(0.,1.-forehead-nose));
    let neck = 1.-smoothstep(163.,211.,rest.y);
    let chin = smoothstep(170.,200.,rest.y)*(1.-smoothstep(211.,229.,rest.y));
    let oil = saturate(slope.z+.17*chin-.22*neck);
    let zone = vec2f(dot(blend,r.narrow),dot(blend,r.broad))
             + vec2f(.05,.07)*neck+vec2f(.02,.035)*ear-vec2f(.025,.02)*chin;
    let width = mix(.115,.158,saturate(v.weights.x));
    let alpha = mix(zone*vec2f(.92-.27*oil,1.),vec2f(width,.38),lip);
    let rate = v.normal_rate.w;
    let groove = sm_groove_occlusion(1.-.21*crease-.12*pigment.w,1.);
    let f0 = mix(1.,array<f32,5>(1.15,1.22,1.,.76,1.12)[s],saturate(forehead+nose));
    let dry = sm_prepare_film(n,view,relief,detail,rate*dp[0],rate*dp[1],alpha,oil,groove,
                              DfgLut,f0,mix(.21,.46,smoothstep(24.,80.,age.years)));
    let wet = hh2_lip_wetness(lip,v.weights.xy);
    let skin = sm_wet_skin(dry,wet,vec4f(0),view,k,relief.w+detail.variance_trace,rate*rate*fp*fp,width,
                           vec2f(lip,v.weights.x),groove,DfgLut);
    let rim = hh2_emitter(2u,v.p_ao.xyz);
    let rim_vis = hh2_visibility(RimZ,v.p_ao.xyz,n,2u);
    let local = (hh2_local(key,skin,vis)+hh2_local(fill,skin,1.)+hh2_local(rim,skin,rim_vis))*roots.direct_vis;
    let coord = clamp(v.uv,vec2f(.5/512.),vec2f(511.5/512.))*vec2f(.5,1);
    let wide = textureSampleLevel(Transport,Linear,coord,0.);
    let bounce = textureSampleLevel(Transport,Linear,coord+vec2f(.5,0),0.);
    // Irradiance is still unpigmented. Obliquity belongs to each patch,
    // independent of the camera's horizontal component in head space.
    let grazing = sqrt(max(0.,1.-pow(saturate(dot(n,view)),2.)));
    let tint = rho/max(.02,dot(rho,vec3f(.299,.587,.114)));
    let ambient = sm_ines_sidelight_sh(tint,hh2_ambient(n),grazing,r.film.y);
    let indirect = roots.ambient_vis*(ambient*v.p_ao.w+bounce.rgb);
    let d = sm_burley_d_mm(r.pigment.y)*r.sss;
    let wr = sm_burley_weights(d.x);
    let wg = sm_burley_weights(d.y);
    let wb = sm_burley_weights(d.z);
    var fine = vec3f(0);
    for (var i=0u;i<3u;i++) {
        fine += vec3f(wr[i],wg[i],wb[i])*(local[i]+indirect);
    }
    let root = sqrt(rho);
    let style_mix = hh2_style();
    var body = mix(rho*(local[0]+indirect),root*(root*fine+wide.rgb/max(wide.a,1e-5)),
                   wide.a*(1.-style_mix));
    let y = dot(body,vec3f(.2126,.7152,.0722));
    let bands = .18+.43*smoothstep(.27,.34,y)+.52*smoothstep(.69,.77,y);
    body = mix(body,body*(bands/max(.12,y)),style_mix);
    // The unit-irradiance cavity table is indexed by reflectance.
    // Apply its attenuation at exit, after diffusion and before gloss.
    let exit_albedo = hh2_cavity(rho,.68*crease+.42*pigment.w,crease);
    body *= skin.diffuse_pass*exit_albedo/max(rho,vec3f(.0001));
    body = dg_coils_skin_undercoat(body,rest,n,view,roots.undercoat_mask,groom);
    let h = skin.narrow.to_local*weye_unit(k+view);
    let rough = vec2f(sqrt(skin.narrow.alpha));
    let base = krg_lobe(h,fp,rough,12.);
    var glint = 1.;
    if base.weight>0. {
        let field = krg_eval_aniso_field(h,fp,rough,rest.xy+vec2f(.37,-.29)*rest.z,seed,12.);
        let omega = length(cross(key.rect.u,key.rect.v))/dot(key.rect.center,key.rect.center);
        glint = mix(1.,clamp(field/max(base.ggx,1e-8),.25,3.20),(1.-style_mix)/(1.+2.2*omega));
    }
    glint *= 1.+.25*lip*saturate(furrow_h);
    let shadow = vec2f(vis,rim_vis)*roots.direct_vis;
    let clip_k = mix(SM_INES_CLIP_K*.48*r.film.y,1.15,lip);
    let sharp = hh2_reflection(skin.narrow,skin.f0,view,key,fill,rim,shadow,glint,clip_k);
    let broad = hh2_reflection(skin.broad,skin.f0,view,key,fill,rim,shadow,1.,0.);
    let spec_tint = mix(vec3f(1.),vec3f(1.045,.985,.920),.55*r.film.y);
    let gloss = spec_tint*mix(broad,sharp,skin.narrow_share);
    let veil = smoothstep(.18,.68,broad.g/(broad.g+body.g+1e-6));
    body = mix(body,SM_GRENK*dot(body,vec3f(.2126,.7152,.0722)),veil*.16*(1.-.80*r.film.y));
    var through = vec3f(0);
    if ear>0. {
        let gain = array<f32,5>(2.2,1.8,2.6,1.4,2.)[s];
        through = gain*ear*(hh2_ear_beam(RimZ,v.p_ao.xyz,n,2u,rim,r.ear_sigma)
                + .35*hh2_ear_beam(KeyZ,v.p_ao.xyz,n,0u,key,r.ear_sigma));
        through += .045*ear*vis*key.facing*pow(saturate(dot(n,weye_unit(k+view))),49.);
    }
    return HH2_Plates(vec4f(body,1),vec4f(gloss+through,c.a),vec4f(1,1,1,lip));
}

@fragment fn hh2_head_fs(v: HH2_Surface) -> HH2_Plates {
    let camera = hh2_camera();
    let p = v.p_ao.xyz;
    let view = plens_view_dir(camera,p);
    let n = faceForward(normalize(v.normal_rate.xyz),-view,v.normal_rate.xyz);
    let key = hh2_emitter(0u,p);
    let vis = hh2_visibility(KeyZ,p,n,0u);
    if hh2_clay() { return hh2_matte(v,n,view,key,vis); }
    let fill = hh2_emitter(1u,p);
    let r = HH2_RECIPES[hh2_subject()];
    let dp = plens_world_fp_mm(camera,p,n);
    let fp = max(.001,sqrt(length(cross(dp[0],dp[1]))));
    switch v.tissue {
        case 0u: { return hh2_skin(v,n,view,dp,fp,key,fill,vis,r); }
        case 1u, 2u: { return hh2_solid(hh2_eye(v,view,fp,key,fill,vis,r)); }
        case 3u, 4u, 5u, 6u, 7u: { return hh2_solid(hh2_oral(v,n,view,fp,key,fill,vis,r)); }
        case 8u: {
            let wet = WEYE_Vertex(p,n,vec3f(.24,.115,.095),1.,.09);
            let light = weye_shade_wet_vertex(wet,view,hh2_eye_lamp(key,vec3f(1),vis,vec2f(.18,.22)),
                hh2_eye_fill(fill,vec3f(1)),hh2_ambient(n));
            return hh2_solid(light.rgb);
        }
        default: { return hh2_solid(vec3f(1,0,1)); }
    }
}
