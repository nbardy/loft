// SPDX-License-Identifier: Apache-2.0
//@import "common_abi.wgsl"
//@import "../../stdlib/core/frame_uniform.wgsl"
//@import "../../stdlib/character/uruk_oral_lips.wgsl"
//@import "../../stdlib/character/wet_eye_optics.wgsl"
//@import "../../stdlib/skin/km_lut.wgsl"
//@import "../../stdlib/skin/hide_4k_micro.wgsl"
//@import "../../stdlib/materials/war_paint_clay.wgsl"
//@import "../../stdlib/materials/gorget_plates.wgsl"
//@import "../../stdlib/groom/matted_dreadlocks.wgsl"
//@import "../../stdlib/lighting/ltc_rect.wgsl"

@group(1) @binding(0) var<storage,read> HeadPosed: array<vec4f>;
@group(1) @binding(1) var<storage,read> HeadTopo: array<vec2u>;
// Slot 2 is the shared KM spectral table.
@group(1) @binding(3) var<storage,read> LidCurves: array<vec4f>;
// Slot 4 is DreadMesh; Slot 5 is packed 256x256 Lurtz PhotoSkin++ field (262,144 B).
@group(1) @binding(5) var<storage,read> LurtzSkinField: array<u32>;
@group(3) @binding(0) var DfgLut: texture_2d<f32>;
@group(3) @binding(1) var KeyZ: texture_depth_2d;
@group(3) @binding(2) var RimZ: texture_depth_2d;
@group(3) @binding(3) var Z: texture_depth_2d;

const UR_CAGE = 18044u*24u;
const UR_COAT = UR_CAGE+GORGET_COUNT+GORGET_PLATES_COUNT;
const_assert UR_COAT == 460704u;
const_assert UR_COAT+DREAD_COUNT == 764832u;
const_assert DREAD_FRIZZ_COUNT+16u*6u == 221280u;

struct UR_Vertex {
    @builtin(position) clip: vec4f,
    @location(0) p: vec3f,
    @location(1) n_ao: vec4f,
    @location(2) rest: vec3f,
    @location(3) attrib: vec4f,
    @location(4) @interpolate(flat) kind: u32,
    @location(5) grad_x: vec4f,
    @location(6) grad_y: vec4f,
    @location(7) grad_z: vec4f,
    @location(8) wrinkle: f32,
}

// Four children of each triangle. Evaluate the shared Phong midpoint
// from its two endpoints, including across the original quad diagonal.
fn ur_face(i: u32) -> UR_Vertex {
    let pair = HeadTopo[i/24u];
    let q = vec4u(pair.x,pair.x>>16u,pair.y,pair.y>>16u)&vec4u(65535u);
    let tri = select(q.xyz,q.zwx,i%24u>=12u);
    let k = array<u32,12>(0,3,5, 3,1,4, 5,4,2, 3,4,5)[i%12u];
    let a = 7u*tri[k%3u];
    let b = 7u*tri[select(k%3u,(k+1u)%3u,k>=3u)];
    let pa = HeadPosed[a];
    let pb = HeadPosed[b];
    let na = HeadPosed[a+1u];
    let nb = HeadPosed[b+1u];
    let edge = pb.xyz-pa.xyz;
    let lift = dot(edge,nb.xyz)*nb.xyz-dot(edge,na.xyz)*na.xyz;
    let p = .5*(pa.xyz+pb.xyz)+.095*lift;
    let n = .5*(na+nb);
    let rest = .5*(HeadPosed[a+2u].xyz+HeadPosed[b+2u].xyz);
    let masks = .5*(HeadPosed[a+3u]+HeadPosed[b+3u]);
    let wa = select(0.0, pa.w, u32(pa.w) == 0u);
    let wb = select(0.0, pb.w, u32(pb.w) == 0u);
    return UR_Vertex(vec4f(0),p,n,rest,masks,u32(pa.w),
        .5*(HeadPosed[a+4u]+HeadPosed[b+4u]),
        .5*(HeadPosed[a+5u]+HeadPosed[b+5u]),
        .5*(HeadPosed[a+6u]+HeadPosed[b+6u]),
        .5*(wa+wb));
}

fn ur_vertex(i: u32) -> UR_Vertex {
    if i<UR_CAGE { return ur_face(i); }
    if i<UR_CAGE+GORGET_COUNT {
        let g = gorget_vertex(i-UR_CAGE);
        return UR_Vertex(vec4f(0),g.p,vec4f(g.n,1),g.p,vec4f(g.chart,0),6u,
                         vec4f(0),vec4f(0),vec4f(0),0.0);
    }
    if i<UR_COAT {
        let g = gorget_plate_vertex(i-UR_CAGE-GORGET_COUNT);
        return UR_Vertex(vec4f(0),g.p,vec4f(g.n,1),g.p,vec4f(g.chart,0),8u,
                         vec4f(0),vec4f(0),vec4f(0),0.0);
    }
    let h = dread_vertex(i-UR_COAT);
    return UR_Vertex(vec4f(0),h.p,vec4f(h.n,1),h.tangent,h.fiber,7u,
                     vec4f(0),vec4f(0),vec4f(0),0.0);
}

struct UR_Rig {
    key: vec3f,
    rim: vec3f,
    direct: vec3f, // E/pi on a facing patch
    edge: vec3f,
    sky: vec3f,
    earth: vec3f,
    radius: f32,
}

fn ur_rig() -> UR_Rig {
    if ur_clay() {
        return UR_Rig(plens_direction(vec2f(-38,29)),plens_direction(vec2f(129,23)),
            vec3f(.98),vec3f(.41),vec3f(.29),vec3f(.12),.24);
    }
    switch ur_light() {
        case 1u: { // Isengard. Vivid low fire carves glossy burnt-umber +X cheek; cool overhead models chalk.
            return UR_Rig(plens_direction(vec2f(54,-16)),plens_direction(vec2f(-38,62)),
                vec3f(2.75,1.15,.34),vec3f(.84,.87,.90),
                vec3f(.078,.084,.090),vec3f(.16,.062,.022),.26);
        }
        case 2u: { // Amon Hen forest shade. Desaturated charcoal-slate mood with crisp cool specular streaks.
            return UR_Rig(plens_direction(vec2f(-45,52)),plens_direction(vec2f(126,26)),
                vec3f(.62,.72,.80),vec3f(.70,.76,.80),
                vec3f(.24,.31,.38),vec3f(.11,.13,.15),.36);
        }
        default: { // Amon Hen daylight. Crisp NZ sunlit side-key + readable open sky shadow fill.
            let low = smoothstep(6.,15.,-ur_pitch());
            return UR_Rig(plens_direction(vec2f(-64,30)),plens_direction(vec2f(-128,26)),
                vec3f(2.58,2.34,2.06),vec3f(4.05,3.45,2.75)*(1.+.22*low),
                vec3f(.52,.60,.70),vec3f(.23,.205,.190),.14);
        }
    }
}

fn ur_shadow(p: vec3f, l: vec3f) -> vec4f {
    let side = normalize(cross(vec3f(0,1,0),l));
    let q = p-vec3f(0,252,28);
    return vec4f(dot(q,side)/258.,dot(q,cross(l,side))/258.,.5-dot(q,l)/692.,1);
}

@vertex fn ur_key_vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return ur_shadow(ur_vertex(i).p,ur_rig().key);
}
@vertex fn ur_rim_vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return ur_shadow(ur_vertex(i).p,ur_rig().rim);
}
@fragment fn ur_depth_fs() {}

// Deterministic 2x2 bilinear PCF tap using textureLoad so grazing strap
// shadows remain silky-smooth with zero nearest-neighbor sawtooth teeth.
fn ur_shadow_tap(map: texture_depth_2d, size: vec2i, sp: vec2f, qz: f32, pen: f32) -> f32 {
    let p0 = sp-.5;
    let base = vec2i(floor(p0));
    let f = fract(p0);
    let hi = size-1;
    let z00 = textureLoad(map,clamp(base,vec2i(0),hi),0);
    let z10 = textureLoad(map,clamp(base+vec2i(1,0),vec2i(0),hi),0);
    let z01 = textureLoad(map,clamp(base+vec2i(0,1),vec2i(0),hi),0);
    let z11 = textureLoad(map,clamp(base+vec2i(1,1),vec2i(0),hi),0);
    let bias = .38+.25*pen;
    let l00 = smoothstep(-.64*pen,.18*pen,(z00-qz)*692.+bias);
    let l10 = smoothstep(-.64*pen,.18*pen,(z10-qz)*692.+bias);
    let l01 = smoothstep(-.64*pen,.18*pen,(z01-qz)*692.+bias);
    let l11 = smoothstep(-.64*pen,.18*pen,(z11-qz)*692.+bias);
    return mix(mix(l00,l10,f.x),mix(l01,l11,f.x),f.y);
}

fn ur_visibility(map: texture_depth_2d, p: vec3f, n: vec3f, l: vec3f, radius: f32) -> f32 {
    let q = ur_shadow(p+.65*n,l);
    let size = vec2i(textureDimensions(map));
    let xy = (q.xy*vec2f(.5,-.5)+.5)*vec2f(size);
    let center = textureLoad(map,clamp(vec2i(xy),vec2i(0),size-1),0);
    let d = clamp(692.*(q.z-center),0.,22.);
    let max_pen = mix(3.6,9.,smoothstep(.16,.42,radius));
    let pen = clamp(radius*d,1.35,max_pen);
    let offsets = array<vec2f,6>(vec2f(-.38,-.22),vec2f(.41,-.31),vec2f(-.19,.45),
        vec2f(.34,.42),vec2f(-.82,.16),vec2f(.79,-.08));
    let count = select(4u,6u,pen>3.6);
    let scale = pen*(f32(size.x)/516.);
    var light = 0.;
    for (var j=0u;j<count;j++) {
        light += ur_shadow_tap(map,size,xy+offsets[j]*scale,q.z,pen);
    }
    return light/f32(count);
}

@vertex fn ur_head_vs(@builtin(vertex_index) i: u32) -> UR_Vertex {
    var v = ur_vertex(i);
    v.clip = plens_project_clip(ur_camera(vec2f(frame.size.xy)),v.p);
    return v;
}

struct UR_Light {
    rig: UR_Rig,
    key: vec3f,
    rim: vec3f,
    ambient: vec3f,
    vis: vec2f,
}

fn ur_lighting(p: vec3f, n: vec3f, ao: f32) -> UR_Light {
    let rig = ur_rig();
    let day = !ur_clay() && ur_light()==0u;
    let fire = !ur_clay() && ur_light()==1u;
    // Gentle geometric hearth falloff so firelight wraps smoothly over the
    // forehead convexity with zero artificial horizontal orange brow shelf.
    let upper = smoothstep(308.,405.,p.y)*smoothstep(-.20,.70,n.y);
    let key = ur_visibility(KeyZ,p,n,rig.key,rig.radius)*select(1.,1.-.30*upper,fire);
    let rim = ur_visibility(RimZ,p,n,rig.rim,select(.14,.085,day));
    let bounce = select(0.,saturate(-.62*n.x-.78*n.y),day);
    let hemi = mix(rig.earth,rig.sky,.5+.5*n.y)+.42*bounce*rig.earth;
    let cool = select(1.,1.+.22*upper,fire);
    return UR_Light(rig,key*rig.direct,rim*cool*rig.edge,ao*hemi,vec2f(key,rim));
}

fn ur_lambert(n: vec3f, light: UR_Light) -> vec3f {
    return light.ambient+light.key*saturate(dot(n,light.rig.key))+light.rim*saturate(dot(n,light.rig.rim));
}

// Direct, deep diffuse reflectance and view-space reconstruction data.
struct UR_Plate {
    @location(0) radiance: vec4f,
    @location(1) substrate: vec4f,
    @location(2) guide: vec4f,
}

fn ur_plate(rgb: vec3f, rho: vec3f, n: vec3f, depth: f32) -> UR_Plate {
    return UR_Plate(vec4f(max(vec3f(0),rgb),1),vec4f(rho,1),vec4f(n,depth));
}

// Dirty jaundiced bloodshot Uruk sclera with noise-warped organic capillary
// webs concentrating at both canthi (replacing clean symmetrical red squiggles).
fn ur_conjunctiva(p: vec2f, fp: f32, seed: u32) -> vec3f {
    let x = abs(p.x);
    let temple = p.x>0.;
    let reach = smoothstep(4.6,9.8,x);
    let warp_n = bcc_noise(vec3f(p*.85,1.7),seed+131u);
    let fine_n = bcc_noise(vec3f(p*2.15,3.1),seed+173u);
    let blotch = smoothstep(-.15,.65,warp_n.x+.42*fine_n.x);
    var veins = 0.;
    for (var i=0u; i<4u; i++) {
        let phase = 6.2831853*rnd(seed+23u*i+select(0u,79u,temple));
        let u = x-7.6-.95*sin(phase);
        let qy = p.y+.85*warp_n.x+.28*fine_n.x;
        let path = .18*p.x-1.25+(f32(i)-1.5)*1.42+.52*sin(phase+.85*x+warp_n.y);
        let d = qy-path;
        let branch = max(0.,-u);
        let fade = .55+.45*smoothstep(-.4,.5,fine_n.x+sin(phase+x));
        veins += fade*(weye_vessel(d,.082,fp)+smoothstep(0.,.65,branch)
            *weye_vessel(d+.58*branch*cos(phase)+.24*warp_n.z,.052,fp));
    }
    let red = reach*(.56+.38*blotch+veins*1.12)*(1.+.26*select(1.,0.,temple));
    let jaundiced = mix(vec3f(.68,.58,.36),vec3f(.56,.44,.26),.45*blotch);
    return jaundiced*exp(-vec3f(.12,1.18,1.06)*red);
}

fn ur_eye(v: UR_Vertex, view: vec3f, light: UR_Light, fp: f32) -> vec3f {
    let left = v.kind==1u;
    let i = select(0u,4u,left);
    let center = LidCurves[i];
    let eye = WEYE_Eye(center.xyz-vec3f(0,0,UR_SHAPE.socket_mm),center.w,
                       LidCurves[i+1u].xy,LidCurves[i+2u],LidCurves[i+3u]);
    // Posed eyelid retraction exposes outer sclera beyond rest LidCurves at
    // oblique yaw; rely on the exact posed lid Z-buffer instead of clipping
    // visible sclera to a pitch-black #000000 canthus triangle.
    let eye_open = WEYE_Eye(eye.center_mm,eye.radius_mm,
                            eye.span_mm+vec2f(-3.2,5.0),
                            eye.upper_mm+vec4f(2.2),eye.lower_mm-vec4f(3.6));
    let axes = weye_gnm_axes(left);
    // Constricted feral predator pupil in daylight; slightly wider in firelight.
    let pupil_r = select(1.32,1.58,ur_light()==1u);
    let optics = WEYE_Iris(vec3f(.24,1.42,.58),pupil_r,62.,291u+v.kind);
    var h = weye_trace_eye(eye,eye.center_mm+axes*(v.p-eye.center_mm),axes*view,optics,fp);
    let rig = light.rig;
    let sunlit = left && ur_light()==0u;
    let aperture = select(.56,.30,ur_light()==1u);
    let k = WEYE_Light(axes*rig.key,LTC_PI*rig.direct,light.vis.x*aperture,vec2f(rig.radius,rig.radius*1.45));
    // Irregular elongated canopy sky break instead of a studio rectangle.
    let gap = axes*plens_direction(vec2f(-21,6));
    let canopy = .35+.65*smoothstep(-.22,.48,bcc_noise(h.surface.reflected*5.2,919u).x);
    let glint = smoothstep(.965,.998,dot(gap,h.surface.reflected))*canopy;
    let f = WEYE_Light(gap,LTC_PI*rig.sky*select(.09,.28,sunlit),glint,vec2f(.28,.125));
    let r = WEYE_Light(axes*rig.rim,LTC_PI*rig.edge,light.vis.y,vec2f(.12,.31));
    var caustic: WEYE_Caustic;
    if h.iris_weight>0. {
        caustic = weye_caustic(h.iris_mm,k.direction);
        // Fierce luminous sickly sulfur-amber predator iris (01_daylight_front_clean_00m06s.png).
        let fleck = bcc_noise(h.iris_mm/1.45,optics.seed+17u).x;
        let grain = bcc_noise(h.iris_mm/.62,optics.seed+43u).x;
        let stain = smoothstep(.02,.62,fleck+.42*grain)*sm_band_keep(h.fp,.35,1.67);
        let cloud = smoothstep(2.6,5.0,length(h.iris_mm.xy))*sm_band_keep(h.fp,.25,1.8);
        let amber = select(vec3f(1.22,1.05,.44),vec3f(1.06,.84,.40),ur_light()==1u);
        let raw_iris = h.iris_color*amber*mix(vec3f(1),vec3f(.60,.44,.24),stain);
        h.iris_color = mix(raw_iris,vec3f(.24,.21,.14),.18*cloud);
    }
    // Scale unshadowed sky fill by socket AO so the shadowed right eye sits
    // naturally dark and predatory instead of glowing neon orange in recess.
    let sky = select(.46*light.ambient+.12*rig.sky*v.n_ao.w,.78*light.ambient+.42*rig.sky*v.n_ao.w,sunlit);
    let hdr = weye_shade_eye_with_rim(eye_open,h,k,f,r,sky,caustic);
    let xy = h.surface.p.xy*weye_scale(eye);
    let lids = weye_lids(eye,(xy.x-eye.span_mm.x)/(eye.span_mm.y-eye.span_mm.x));
    let shade = mix(.26,1.,smoothstep(.12,4.4,lids.y-xy.y));
    // Soft wet crimson-dark canthal pocket shadowing near outer lid corners (never #000000).
    let canthus_gap = weye_gap(eye,xy);
    let canthus_tint = mix(vec3f(.42,.18,.16),vec3f(1),smoothstep(-1.4,1.2,canthus_gap));
    var tint = canthus_tint;
    if h.iris_weight<1. {
        tint = mix(ur_conjunctiva(xy,h.fp,optics.seed)*canthus_tint,vec3f(1),max(h.iris_weight,glint));
    }
    // Gleaming wet tear meniscus lifted onto the visible posed lower lid edge.
    let meniscus = weye_vessel(xy.y-lids.x-.82,.19,fp);
    let bead = smoothstep(.0,.74,dot(h.surface.n,gap))*(.62+.38*sin(1.47*xy.x));
    let film = .78*(rig.sky+.25*light.key)*meniscus*bead*weye_flag_at(eye_open,h.surface.p,h.view,.5*fp);
    return select(.82,1.,left)*shade*(hdr*tint+film);
}

fn ur_oral(s: UralSurface, n: vec3f, view: vec3f, light: UR_Light) -> vec3f {
    // The aperture admits a subdued diffuse sky return even when the lip blocks
    // the direct beam. Both wet lobes still obey their own shadow maps.
    let fill = (.32*light.ambient+.11*light.rig.sky)*s.rho;
    let key = light.key*ural_response(s,n,view,light.rig.key);
    let rim = light.rim*ural_response(s,n,view,light.rig.rim);
    return s.access*(fill+key+rim);
}

fn ur_armor(g: GorgetFinish, p: vec3f, n: vec3f, view: vec3f, light: UR_Light) -> vec3f {
    let l = light.rig.key;
    let u = normalize(cross(vec3f(0,1,0),l));
    let r = light.rig.radius;
    let rect = LTC_Rect(l,r*u,r*cross(l,u));
    // Broad 25-50 mm soot vs rubbed-iron breakup over blackened hammered iron.
    let soot_patch = smoothstep(-.22,.46,bcc_noise(p/34.,863u).x);
    let rub = saturate(smoothstep(.060,.145,g.albedo.g)*(1.-.38*soot_patch));
    let dent = bcc_noise(p/16.,857u);
    let normal = normalize(mix(n,g.normal,.58+.38*rub)+.082*dent.yzw);
    let alpha = clamp(g.alpha+.06+.10*soot_patch-.06*rub,.26,.78);
    let lobe = ltc_ggx(normal,view,alpha,mix(.038,.095+.12*rub,g.metal));
    let gloss = ltc_eval_rect(rect,lobe)*LTC_PI/(4.*r*r);
    let edge = pow(saturate(dot(normal,normalize(view+light.rig.rim))),34.);
    // Restrained forged-iron grazing sheen so the gorget stays heavy & matte-oiled.
    let facing = saturate(dot(normal,view));
    let grazing = 1.-facing;
    let sky_metal = light.rig.sky*g.metal*(.013+.056*grazing*grazing)*(.32+.68*rub);
    let earth_metal = light.rig.earth*g.metal*(.010+.020*grazing)*(.5-.5*normal.y);
    let reflection = light.key*gloss+light.rim*edge*(.065+.11*g.metal)+sky_metal+earth_metal;
    let soot = mix(vec3f(.38,.40,.43),vec3f(.74),rub)*mix(1.,.64,soot_patch);
    return ur_lambert(normal,light)*g.albedo*soot*(1.-.62*g.metal)+reflection;
}

fn ur_hair(v: UR_Vertex, n: vec3f, view: vec3f, light: UR_Light, fp: f32) -> vec3f {
    let t = safely(v.rest,vec3f(0,-1,0));
    let finish = dread_finish(v.attrib,n,t,fp);
    let key = dread_light(finish,n,view,light.rig.key);
    let rim = dread_light(finish,n,view,light.rig.rim);
    let cavity = finish.visibility*(.58+.42*max(light.vis.x,light.vis.y));
    let grazing = 1.-saturate(dot(n,view));
    let sky_h = safely(view+vec3f(0.,1.,0.),n);
    let sky_along = dot(finish.tangent,sky_h);
    // Anisotropic overhead sky sheen keeps shaded back locks fibrous & legible
    // without blowing out sunlit front locks into blonde.
    let sky_spec = light.rig.sky*(.032+.065*finish.grease)*exp(-18.*sky_along*sky_along)*(.35+.65*saturate(n.y+.5));
    let sky_return = light.rig.sky*finish.color*(.30+.38*grazing*grazing)+sky_spec;
    return cavity*(light.ambient*finish.color+sky_return)+light.key*key+light.rim*rim;
}

struct UR_Frizz {
    @builtin(position) clip: vec4f,
    @location(0) p: vec3f,
    @location(1) t: vec3f,
    @location(2) width_px: vec2f,
    @location(3) @interpolate(flat) liquid: u32,
}

@fragment fn ur_clear_fs() -> @location(0) vec4f { return vec4f(0); }

fn ur_thread(i: u32) -> DreadTuft {
    let end = i%6u==2u || i%6u>=4u;
    let edge = select(-1.,1.,i%6u==1u || i%6u==3u || i%6u==4u);
    let t = f32(i/6u+select(0u,1u,end))/16.;
    let last = arrayLength(&HeadPosed)-7u;
    let line = ural_filament(HeadPosed[last-7u].xyz,HeadPosed[last].xyz,t);
    return DreadTuft(line[0].xyz,safely(line[1].xyz,vec3f(0,-1,0)),line[0].w,edge);
}

@vertex fn ur_frizz_vs(@builtin(vertex_index) i: u32) -> UR_Frizz {
    if ur_clay() { return UR_Frizz(vec4f(2,2,1,1),vec3f(0),vec3f(0),vec2f(0),0u); }
    let liquid = i>=DREAD_FRIZZ_COUNT;
    // Retire the ruler-straight mid-mouth saliva stick; organic wetness lives
    // in corner lip pools, inner vermilion seal glints, and wet gumline highlights.
    if liquid { return UR_Frizz(vec4f(2,2,1,1),vec3f(0),vec3f(0),vec2f(0),1u); }
    let tuft = dread_tuft(i);
    let size = vec2f(frame.size.xy);
    let cam = ur_camera(size);
    let clip = plens_project_clip(cam,tuft.p);
    // Differentiate the perspective divide before choosing the ribbon
    // axis, otherwise a strongly foreshortened guide kinks at the rim.
    let delta = plens_project_clip(cam,tuft.p+tuft.t)-clip;
    let flow = size*(delta.xy*clip.w-clip.xy*delta.w);
    let side = vec2f(-flow.y,flow.x)*inverseSqrt(max(1e-8,dot(flow,flow)));
    let radius = tuft.radius/(cam.pixel_scale_at_1mm*max(cam.near_mm,clip.w));
    let across = tuft.edge*(radius+.5);
    let offset = 2.*side*across*clip.w/size;
    return UR_Frizz(clip+vec4f(offset,0,0),tuft.p,tuft.t,vec2f(across,radius),0u);
}

fn ur_wet_glint(t: vec3f, v: vec3f, l: vec3f) -> f32 {
    let axial = dot(t,safely(v+l,v));
    return exp(-198.*axial*axial);
}

@fragment fn ur_frizz_fs(v: UR_Frizz) -> @location(0) vec4f {
    let z = textureLoad(Z,vec2i(v.clip.xy),0);
    if z<v.clip.z { return vec4f(0); }
    let cam = ur_camera(vec2f(frame.size.xy));
    let view = plens_view_dir(cam,v.p);
    let light = ur_lighting(v.p,view,1.);
    let t = safely(v.t,vec3f(0,-1,0));
    let cover = coverage(v.width_px.x,v.width_px.y);
    let key = light.key*dread_scatter(t,view,light.rig.key);
    let rim = light.rim*dread_scatter(t,view,light.rig.rim);
    let glow = min(.068*light.ambient+key+rim,vec3f(1.35));
    return layer(glow,.82*cover);
}

// Fan two vertical-oblique stress lines out of the glabella into the V-brow.
// The valley drives both buried tissue and the split in the overlying clay.
fn ur_frown(p: vec3f, dp: mat2x3f, snarl: f32) -> vec4f {
    let x = sqrt(p.x*p.x+.4);
    let side = p.x/x;
    let y = p.y-310.;
    let root = x-5.2-.24*y-.4*side;
    let fork = x-14.5-.50*y-.6*side;
    let a = hide_crease(vec4f(root,side,-.24,0),dp,.76,.78);
    let b = hide_crease(vec4f(fork,side,-.50,0),dp,.56,.44);
    let end = uruk_bell((y-9.)/14.)*smoothstep(-6.,2.,y);
    let d = uruk_forehead(p);
    let furrows = hide_crease(d,dp,.72,.62)
                + hide_crease(d-vec4f(11.4,0,0,0),dp,.56,.44);
    return (.72+.28*snarl)*(end*(a+b)+uruk_bell((p.x-2.)/36.)*furrows);
}

fn ur_paint(p: vec3f, dp: mat2x3f, contact: f32, wear: f32, flex: f32,
            hide_crack: vec4f, hide_crack_grad: vec3f) -> ClayPaint {
    if contact<=0. || p.y<194. { return ClayPaint(); }
    // Seat the White Hand slightly lower & rightward off the bald crown toward brow/cheek.
    let stencil = clay_hand_mm(p.xy + vec2f(-4.0, 9.5));
    if stencil.x < -10. { return ClayPaint(); }
    let x = abs(p.x);
    let tip = uruk_bell(x/16.)*uruk_bell((p.y-262.)/11.);
    // Keep the outer +X cheek below y=300 bare for raw oxblood hide & scar,
    // allow the crisp +X brow/temple thumb patch above y=300, and keep the two
    // -X diagonal finger bars starkly opaque right through their ragged lower tips.
    let skip = smoothstep(34.,48.,p.x)*(1.-smoothstep(296.,314.,p.y));
    let crown_taper = smoothstep(346.,368.,p.y);
    let shadow_keep = smoothstep(-2.,-24.,p.x)*smoothstep(206.,332.,p.y);
    let rub = saturate(wear*(1.-.68*shadow_keep)+.28*tip+.42*skip+.55*crown_taper);
    return war_paint_clay_coupled(p,dp,stencil,contact*(1.-.62*skip)*(1.-.50*crown_taper),rub,flex,
                                  hide_crack,hide_crack_grad,431u);
}

const UR_SKIN_DIM = 256u;
const UR_SKIN_COUNT = 65536u;
const UR_SKIN_MEL_SCALE = 0.45;
const UR_SKIN_RED_SCALE = 0.55;
const UR_SKIN_RELIEF_SCALE = 0.35;

fn ur_skin_unpack_i8(b: u32) -> f32 {
    let v = b & 255u;
    return select(f32(v), f32(v) - 256.0, v >= 128u);
}

fn ur_lurtz_skin_texel(ix: u32, iy: u32) -> vec4f {
    let w = LurtzSkinField[iy * UR_SKIN_DIM + ix];
    return vec4f(
        f32(w & 255u) / 255.0,
        (ur_skin_unpack_i8(w >> 8u) / 127.0) * UR_SKIN_MEL_SCALE,
        (ur_skin_unpack_i8(w >> 16u) / 127.0) * UR_SKIN_RED_SCALE,
        (ur_skin_unpack_i8(w >> 24u) / 127.0) * UR_SKIN_RELIEF_SCALE
    );
}

fn ur_lurtz_skin_bilerp(fx_raw: f32, fy_raw: f32) -> vec4f {
    let fx = clamp(fx_raw, 0.0, 254.999);
    let fy = clamp(fy_raw, 0.0, 254.999);
    let ix = u32(floor(fx));
    let iy = u32(floor(fy));
    let tx = fx - f32(ix);
    let ty = fy - f32(iy);
    let c00 = ur_lurtz_skin_texel(ix, iy);
    let c10 = ur_lurtz_skin_texel(ix + 1u, iy);
    let c01 = ur_lurtz_skin_texel(ix, iy + 1u);
    let c11 = ur_lurtz_skin_texel(ix + 1u, iy + 1u);
    return mix(mix(c00, c10, tx), mix(c01, c11, tx), ty);
}

fn ur_sample_lurtz_skin(rest_mm: vec3f) -> vec4f {
    if arrayLength(&LurtzSkinField) < UR_SKIN_COUNT { return vec4f(0.0); }
    let u = (rest_mm.x + 92.0) / 184.0;
    let v = (rest_mm.y - 180.0) / 212.0;
    if u < 0.0 || u > 1.0 || v < 0.0 || v > 1.0 { return vec4f(0.0); }
    let edge = min(min(u, 1.0 - u), min(v, 1.0 - v));
    let w = smoothstep(0.0, 0.05, edge) * smoothstep(62.0, 90.0, rest_mm.z);
    return w * ur_lurtz_skin_bilerp(u * 255.0, v * 255.0);
}

// Central finite-difference spatial gradient of LurtzSkin256.a (bald clay high-pass relief)
// in rest mm so sculpted brow furrows, cheek scars, and crow's feet catch raking light.
fn ur_lurtz_relief_grad(rest_mm: vec3f) -> vec3f {
    if arrayLength(&LurtzSkinField) < UR_SKIN_COUNT { return vec3f(0.0); }
    let u = (rest_mm.x + 92.0) / 184.0;
    let v = (rest_mm.y - 180.0) / 212.0;
    if u <= 0.004 || u >= 0.996 || v <= 0.004 || v >= 0.996 { return vec3f(0.0); }
    let fx = u * 255.0;
    let fy = v * 255.0;
    let dx_mm = 184.0 / 255.0;
    let dy_mm = 212.0 / 255.0;
    let a_xm = ur_lurtz_skin_bilerp(fx - 1.0, fy).w;
    let a_xp = ur_lurtz_skin_bilerp(fx + 1.0, fy).w;
    let a_ym = ur_lurtz_skin_bilerp(fx, fy - 1.0).w;
    let a_yp = ur_lurtz_skin_bilerp(fx, fy + 1.0).w;
    let edge = min(min(u, 1.0 - u), min(v, 1.0 - v));
    let w = smoothstep(0.0, 0.05, edge) * smoothstep(62.0, 90.0, rest_mm.z);
    return w * vec3f((a_xp - a_xm) / (2.0 * dx_mm), (a_yp - a_ym) / (2.0 * dy_mm), 0.0);
}

fn ur_expr_frown_gain() -> f32 {
    let ew = ur_expr_weight();
    let em = ur_expr_mode();
    let gains = array<f32, 4>(0.65, 1.25, 1.15, 1.55);
    let s0 = u32(floor(em));
    let s1 = min(s0 + 1u, 3u);
    return mix(1.0, mix(gains[s0], gains[s1], fract(em)), ew);
}

fn ur_expr_exertion() -> f32 {
    let ew = ur_expr_weight();
    let em = ur_expr_mode();
    let vals = array<f32, 4>(0.55, 1.15, 1.35, 1.55);
    let s0 = u32(floor(em));
    let s1 = min(s0 + 1u, 3u);
    return mix(0.0, mix(vals[s0], vals[s1], fract(em)), ew);
}

fn ur_skin(v: UR_Vertex, n: vec3f, view: vec3f, light: UR_Light,
           pixel: mat2x3f, depth: f32) -> UR_Plate {
    let p = v.rest;
    let x = abs(p.x);
    let front = smoothstep(68.,105.,p.z);
    let lid = (1.-smoothstep(8.,28.,length(vec2f(x-31.,p.y-302.))))*front;
    let nose = (1.-smoothstep(14.,29.,x))*smoothstep(246.,265.,p.y)*(1.-smoothstep(290.,309.,p.y))*front;
    let zygoma = uruk_bell((x-51.)/18.)*uruk_bell((p.y-277.)/20.)*front;
    // Preliminary lip mask for skin tension; final irregular hide-blended lip
    // transition is computed after hide evaluation so the vermilion breaks
    // organically into the surrounding gnarled leather (zero lipstick gasket!).
    let lip_base = smoothstep(.16,1.05,v.attrib.w);
    let lower = saturate(v.attrib.y/max(.001,v.attrib.x+v.attrib.y));
    let pocket = max(0.,v.attrib.z);
    let crest = saturate(-13.*v.attrib.z);
    // Soft dark mucosal interior gradient instead of clipped (0,0,0) nostril holes.
    let nostril = smoothstep(.03,.52,pocket);
    let hollow = 1.-.72*nostril;
    let tension = (.54+.38*zygoma+.28*nose)*(1.-lip_base)*(1.-lid);

    let basis = mat3x3f(v.grad_x.xyz,v.grad_y.xyz,v.grad_z.xyz);
    let dp = transpose(basis)*pixel;
    let fp_major = max(.005,sm_fp_major(dp));
    // Isotropic bumpy pore-sweat modulation (zero vertical vaseline smears).
    let sweat_a = bcc_noise(p*.26,617u).x;
    let sweat_b = bcc_noise(p*.72,619u).x;
    let sweat_patch = smoothstep(.08,.66,sweat_a+.35*sweat_b)*front;
    let tear = uruk_bell((x-32.)/14.)*uruk_bell((p.y-294.)/4.)*front;
    // Keep hide crack/paint generation lighting-invariant; apply firelight sweat
    // gleam strictly to specular oil & roughness after crack/paint evaluation.
    let oil_zone = saturate(.72*nose+.62*zygoma+.10*front+.32*crest+.40*sweat_patch+.55*tear);
    let fire_oil = select(0.,.24*smoothstep(-8.,38.,p.x)*front,ur_light()==1u);
    let snarl = ur_snarl();
    let wr = saturate(v.wrinkle);
    let frown_gain = ur_expr_frown_gain();
    let exert = ur_expr_exertion();
    let expr = SHPM_Expression(0,.67,0,.91,snarl,.18);
    let form = SHPM_Archetype(vec3f(0,1.14,3.94),vec3f(.19,-.01,.03),.8,1,1,.15,0,1);
    var folds: SHPM_Mesoscale;
    var frown = vec4f(0);
    if front>0. && p.y>179. {
        let rest_n = safely(cross(dp[1],dp[0]),n);
        folds = shpm_eval_micro_folds(p,rest_n,form,45.,expr,fp_major);
        frown = front*ur_frown(p,dp,snarl)*frown_gain*(1.0+0.65*wr);
        // Dynamic nose-bridge bunny-line scrunches driven by ExprDeltas wrinkle tension & exertion.
        let bridge_zone = uruk_bell(x/16.0)*uruk_bell((p.y-289.0)/14.0)*front;
        let scrunch_w = bridge_zone*(0.45*exert+0.90*wr);
        if scrunch_w>0.005 {
            let b0 = hide_crease(vec4f(p.y-296.0+0.03*p.x*p.x,0.06*p.x,1.0,0.0),dp,1.25,0.68);
            let b1 = hide_crease(vec4f(p.y-287.0+0.02*p.x*p.x,0.04*p.x,1.0,0.0),dp,1.35,0.54);
            frown += scrunch_w*(b0+b1);
        }
    }
    let scar = shpm_scar_mm(p,vec2f(57,305),vec2f(45,252));
    let ps_skin = ur_sample_lurtz_skin(p);
    let hide = hide_4k_micro(p,dp,basis,oil_zone,tension,scar,frown,7023u);
    var detail = hide.detail;
    // Fuse measured PhotoSkin++ hide mottling & oxblood scars cleanly into KM chromophores.
    let ps_guard = (1. - lip_base) * (1. - .80 * lid) * front;
    let ps_relief_mask = ps_guard * (1. - smoothstep(.02, .22, pocket)) * (1. - smoothstep(356., 372., p.y));
    detail.gradient += 0.55 * ps_relief_mask * clamp(ur_lurtz_relief_grad(p), vec3f(-0.30), vec3f(0.30));
    let mel = .272*exp(clamp(detail.log_mel_blood.x + .55*ps_guard*ps_skin.y, -1.6, 1.2));
    let hb = .068*exp(clamp(detail.log_mel_blood.y+.30*zygoma+.45*lid + .55*ps_guard*ps_skin.z, -1.6, 1.4));
    let base = skm_sample_albedo(mel,hb,.16,1.);
    let jaw = (1.-smoothstep(214.,258.,p.y))*smoothstep(13.,44.,x);
    // Warm burnt-umber / mahogany Weta hide calibration (avoids cool ash-slate cast).
    let tone = mix(vec3f(1),vec3f(.72,.54,.50),lid)*mix(vec3f(1),vec3f(1.02,.90,.80),jaw);
    let forehead = smoothstep(306.,352.,p.y)*front;
    let cold = mix(vec3f(1),vec3f(.97,.89,.82),forehead);
    // Localized earthy oxblood cheek patch over warm dark umber hide.
    let damaged = zygoma*(.34+.66*hide.abrasion)*smoothstep(0.,32.,p.x);
    let malar = mix(vec3f(1),vec3f(1.22,.82,.72),damaged);
    var rho = hide_4k_albedo(hide,base)*tone*cold*malar;
    let mucosa = mix(vec3f(.042,.010,.011),vec3f(.018,.006,.007),smoothstep(.25,.92,pocket));
    rho = mix(rho,mucosa,smoothstep(.02,.28,pocket));
    var oil = mix(hide.wet,.88,smoothstep(.02,.22,pocket));
    var alpha = mix(hide.alpha,vec2f(.11,.28),smoothstep(.03,.28,pocket));
    detail.gradient = basis*detail.gradient;
    // Dynamic platysma neck cords deepen on Howl and Angry Yell via ExprDeltas wrinkle tension.
    var platysma = 0.0;
    let neck_band = (1.-smoothstep(190.,218.,p.y))*smoothstep(138.,162.,p.y)
                  * smoothstep(36.,74.,p.z)*(1.-lip_base);
    let cord_w = neck_band*max(0.0,0.65*max(0.0,exert-0.70)+1.15*wr);
    if cord_w>0.005 {
        let band = uruk_bell((x-24.)/19.);
        let wave = cos((x-19.)*0.34);
        let d_wave = -0.34*sin((x-19.)*0.34)*sign(p.x);
        detail.gradient += basis*vec3f(cord_w*band*0.42*d_wave,0.0,0.0);
        platysma = cord_w*band*saturate(0.5-0.5*wave);
    }
    // Gate lip noise strictly by mouth-ring proximity so ring-0 cheek skin never gets corner wetness.
    let lip_prox = smoothstep(.08,.85,v.attrib.w);
    var lip = 0.;
    if lip_prox>0. {
        let lip_warp = bcc_noise(p*.42,997u).x+.58*bcc_noise(p*1.15,1009u).x+.32*bcc_noise(p*2.6,1013u).x;
        lip = lip_prox*smoothstep(.28,1.48,v.attrib.w+.54*lip_warp*lip_prox-.34*hide.crack_trench);
    }
    var saliva = 0.;
    if lip>0. {
        let roll = URAL_RING_MM*vec3f(v.grad_x.w,v.grad_y.w,v.grad_z.w);
        let chart = mat2x3f(v.grad_x.xyz,roll);
        let uv = vec2f(p.x,(v.attrib.w-1.)*URAL_RING_MM);
        let mouth = ural_lip(uv,lower,transpose(chart)*pixel,991u);
        let outer_hide = 1.-smoothstep(1.1,3.2,v.attrib.w);
        rho = mix(rho,mouth.rho,lip*(1.-.38*outer_hide*hide.crack_trench));
        detail.gradient = mix(detail.gradient,chart*mouth.slope+.46*outer_hide*detail.gradient,lip);
        detail.variance_trace = mix(detail.variance_trace,mouth.variance,lip);
        detail.spec_mul = mix(detail.spec_mul,mouth.spec,lip);
        oil = mix(oil,mouth.wet,lip);
        alpha = mix(alpha,mouth.alpha,lip);
        saliva = mouth.wet*lip;
    }
    if p.y>205. && p.y<232. && x>8. && x<28. && p.z>112. {
        let drip = ural_dribble(p,dp);
        rho = mix(rho,vec3f(.036,.003,.004),.62*drip.x);
        detail.gradient = (1.-.85*drip.x)*detail.gradient+basis*drip.yzw;
        detail.variance_trace *= (1.-drip.x)*(1.-drip.x);
        detail.spec_mul = mix(detail.spec_mul,3.2,drip.x);
        alpha = mix(alpha,vec2f(.048,.16),drip.x);
        oil = max(oil,drip.x);
        saliva = max(saliva,drip.x);
    }
    let relief = .53*(1.-lip)*front;
    let deep = normalize(n+relief*(basis*folds.d_normal));
    let flex = saturate(folds.crease_sharpness-1.27*frown.x-.21*scar.x+0.38*platysma+0.22*wr*front);
    let groove = 1.-.29*flex*(1.-lip);
    // Apply lighting-mode sweat gleam solely to specular film after crack/paint inputs are fixed.
    let fire_gleam = fire_oil*(1.-lip)*(1.-smoothstep(.02,.22,pocket));
    let spec_oil = saturate(oil+fire_gleam);
    let spec_alpha = mix(alpha,vec2f(max(.055,alpha.x*.72),alpha.y),fire_gleam);
    let film = sm_prepare_film(deep,view,vec4f(0),detail,vec3f(0),vec3f(0),spec_alpha,
                                spec_oil,groove,DfgLut,1.05,.78);
    let diffuse_n = normalize(mix(deep,film.n_micro,.71));
    let key = light.rig.key;
    let rim = light.rig.rim;
    let soft = vec3f(.132,.061,.037);
    let direct = light.key*saturate((dot(diffuse_n,key)+soft)/(1.+soft))
               + light.rim*saturate((dot(diffuse_n,rim)+soft)/(1.+soft));
    let diffuse = rho*film.diffuse_pass*(light.ambient+direct);
    var reflection = LTC_PI*(light.key*dot(sm_eval_specular(film,key),vec2f(1))
                           +light.rim*dot(sm_eval_specular(film,rim),vec2f(1)));
    if saliva>0. {
        // Organic corner & inner-lip broken wet highlights replacing the straight wire.
        let gap = plens_direction(vec2f(-21,9));
        let side_fill = plens_direction(vec2f(34,16));
        let corner_boost = 1.+1.05*smoothstep(11.0,20.0,x)*lip;
        let access = smoothstep(112.,135.,v.p.z)*v.n_ao.w;
        reflection += LTC_PI*access*saliva*corner_boost*(
            .52*light.rig.sky*dot(sm_eval_specular(film,gap),vec2f(1))
          + .28*(light.rig.sky+.40*light.rig.direct)*dot(sm_eval_specular(film,side_fill),vec2f(1))
        );
    }
    var radiance = diffuse+sm_ines_rational_clip(reflection,mix(3.6,1.85,lip));

    // Balanced environmental sky/ground return on bare hide keeps Amon Hen
    // 6:1 sunlit drama while revealing shadow-cheek cracks, pores & nasal walls.
    let sky_access = saturate(.48+.38*diffuse_n.y+.14*diffuse_n.x);
    let bounce_skin = array<vec3f,3>(
        vec3f(.30,.33,.37),
        vec3f(.048,.022,.011),
        vec3f(.155,.195,.235)
    )[ur_light()];
    radiance += rho*bounce_skin*sky_access*film.diffuse_pass
              *(1.-lip)*(1.-.65*smoothstep(.04,.34,pocket));

    let socket = length(vec2f((x-31.)*.69,p.y-302.-.145*(x-31.)));
    let pressure = smoothstep(63.,92.,p.z)*smoothstep(7.,14.,socket)
                 *(1.-lip)*(1.-smoothstep(.0,.22,pocket));
    let brow = uruk_bell((x-35.)/13.)*uruk_bell((p.y-328.+.067*p.x)/12.);
    let wear = .14*hide.ridge+.32*zygoma*hide.ridge+.13*hide.wet+.26*sweat_patch+.42*brow;
    let hide_crack = vec4f(hide.crack_trench,hide.plate_edge,hide.ridge,hide.plate_id);
    // Fuse measured Weta White Hand warpaint silhouette (ps_skin.x) cleanly with procedural cracked clay.
    let ps_paint_pressure = pressure * mix(1.0, 0.35 + 1.15 * saturate(ps_skin.x * 1.35), smoothstep(0.05, 0.45, ps_skin.x));
    let paint = ur_paint(p,dp,ps_paint_pressure,wear,flex,hide_crack,hide.crack_grad);
    if paint.coverage>0. {
        // Thick bone-dry gypsum impasto fills micro-pores while following deep fissures.
        let through = mix(.78,.12,smoothstep(.020,.11,paint.thickness_mm));
        let slope = basis*paint.gradient+through*detail.gradient;
        let tangent = slope-deep*dot(slope,deep);
        let clay_n = normalize(deep-tangent);
        let variance = paint.variance_trace+through*through*detail.variance_trace;
        let clay = sm_lobe(clay_n,view,paint.alpha,variance,.011,DfgLut);
        let paint_bounce = array<vec3f,3>(
            vec3f(.13,.14,.15),
            vec3f(.065,.068,.070),
            vec3f(.09,.125,.16)
        )[ur_light()];
        let matte = (ur_lambert(clay_n,light)+paint_bounce*sky_access)*paint.color*(1.-clay.albedo);
        let sheen = LTC_PI*(light.key*sm_projected_ggx(clay,key,.011)
                           +light.rim*sm_projected_ggx(clay,rim,.011));
        radiance = mix(radiance,matte+sheen,paint.coverage);
        rho = mix(rho,paint.color,paint.coverage);
    }
    // Subtle ambient/sky mucosal floor prevents clipped (0,0,0) deep nostril pixels.
    let nostril_rim = smoothstep(.04,.55,pocket);
    let nostril_env = .45+.55*dot(light.rig.sky+light.rig.earth,vec3f(.333333));
    let nostril_floor = nostril_rim*mix(vec3f(.018,.008,.009),vec3f(.009,.005,.006),
                                      smoothstep(.35,.95,pocket))*nostril_env;
    let occlusion = hollow*groove*(1.-.21*lid)*mix(.68,1.,v.n_ao.w);
    return ur_plate(occlusion*radiance+nostril_floor,rho*occlusion,n,depth);
}

@fragment fn ur_head_fs(v: UR_Vertex) -> UR_Plate {
    let cam = ur_camera(vec2f(frame.size.xy));
    let view = plens_view_dir(cam,v.p);
    let n = faceForward(safely(v.n_ao.xyz,view),-view,v.n_ao.xyz);
    // Half precision rounds 1260 mm to whole millimetres, wider than
    // the first contact sample. Store distance from the focus plane.
    let depth = dot(v.p-cam.target_mm,cam.forward);
    let pixel = plens_world_fp_mm(cam,v.p,n);
    let fp = max(.005,sm_fp_major(pixel));
    let light = ur_lighting(v.p,n,v.n_ao.w);
    if ur_clay() {
        var occlusion = 1.;
        if v.kind==0u {
            // Leave the nose completely unmasked for silhouette inspection.
            occlusion = 1.-.91*smoothstep(4.8,6.,v.attrib.w);
        }
        let clay = select(.48,.28,v.kind>=6u)*occlusion;
        return ur_plate(vec3f(clay*ur_lambert(n,light).x),vec3f(clay),n,depth);
    }
    var rgb: vec3f;
    switch v.kind {
        case 0u: {
            if v.attrib.w<5.8 {
                let plate = ur_skin(v,n,view,light,pixel,depth);
                if v.attrib.w<=5. { return plate; }
                let bag = ural_lining(v.rest,v.p,false);
                rgb = ur_oral(bag,n,view,light)+bag.access*bag.rho*vec3f(.12,.06,.06)*(light.rig.sky+light.rig.earth)*.35;
                let inner = smoothstep(5.,5.8,v.attrib.w);
                return ur_plate(mix(plate.radiance.rgb,rgb,inner),plate.substrate.rgb*(1.-inner),n,depth);
            }
            let bag = ural_lining(v.rest,v.p,false);
            rgb = ur_oral(bag,n,view,light)+bag.access*bag.rho*vec3f(.12,.06,.06)*(light.rig.sky+light.rig.earth)*.35;
        }
        case 1u,2u: { rgb = ur_eye(v,view,light,fp); }
        case 3u,4u: {
            let dental = ural_dental(v.rest,v.p,v.attrib.z,v.attrib.w,fp);
            let crown = smoothstep(.35,.85,v.attrib.z);
            let opening = smoothstep(86.,119.,v.p.z);
            // Physical inter-tooth embrasure occlusion darkens tight gaps between crowns.
            let arch_out = normalize(vec3f(v.p.x*.95,0.,max(20.,v.p.z-86.)));
            let gap_ao = mix(.38,1.,smoothstep(.15,.82,dot(n,arch_out)));
            let bounce = array<vec3f,3>(
                vec3f(.15,.155,.16),
                vec3f(.16,.105,.052),
                vec3f(.09,.115,.135)
            )[ur_light()];
            // Restrained wet saliva glints over grimy stained bone & dark-oxblood gums.
            let gap = plens_direction(vec2f(-21,9));
            let side_sky = plens_direction(vec2f(32,18));
            let nh_g = saturate(dot(n,safely(view+gap,n)));
            let nh_s = saturate(dot(n,safely(view+side_sky,n)));
            let exp_g = clamp(2./(dental.alpha*dental.alpha),24.,260.);
            let wet_spec = gap_ao*opening*dental.gloss*(
                light.rig.sky*pow(max(nh_g,1e-5),exp_g)*.44
              + (light.rig.sky+.30*light.rig.direct)*pow(max(nh_s,1e-5),exp_g*.65)*.24
            );
            rgb = gap_ao*(ur_oral(dental,n,view,light)+crown*opening*dental.access*dental.rho*bounce)+wet_spec;
        }
        case 5u: {
            let lining = ural_lining(v.rest,v.p,true);
            let gap = plens_direction(vec2f(-18,12));
            let nh = saturate(dot(n,safely(view+gap,n)));
            let wet_glint = lining.access*lining.access*lining.gloss*light.rig.sky*pow(max(nh,1e-5),58.)*.72;
            let mucosal_bounce = lining.access*lining.rho*vec3f(.26,.13,.13)*(light.rig.sky+.24*light.rig.direct);
            rgb = ur_oral(lining,n,view,light)+mucosal_bounce+wet_glint;
        }
        case 6u: { rgb = ur_armor(gorget_finish(v.p,n,v.attrib.xyz,fp),v.p,n,view,light); }
        case 8u: { rgb = ur_armor(gorget_plate_finish(v.p,n,v.attrib.xyz,fp),v.p,n,view,light); }
        default: { rgb = ur_hair(v,n,view,light,fp); }
    }
    return ur_plate(rgb,vec3f(0),n,depth);
}
