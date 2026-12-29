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
@group(3) @binding(0) var DfgLut: texture_2d<f32>;
@group(3) @binding(1) var KeyZ: texture_depth_2d;
@group(3) @binding(2) var RimZ: texture_depth_2d;
@group(3) @binding(3) var Z: texture_depth_2d;

const UR_CAGE = 18044u*24u;
const UR_COAT = UR_CAGE+GORGET_COUNT+GORGET_PLATES_COUNT;
const_assert UR_COAT == 459168u;
const_assert UR_COAT+DREAD_COUNT == 763296u;
const_assert DREAD_FRIZZ_COUNT+16u*6u == 147552u;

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
    return UR_Vertex(vec4f(0),p,n,rest,masks,u32(pa.w),
        .5*(HeadPosed[a+4u]+HeadPosed[b+4u]),
        .5*(HeadPosed[a+5u]+HeadPosed[b+5u]),
        .5*(HeadPosed[a+6u]+HeadPosed[b+6u]));
}

fn ur_vertex(i: u32) -> UR_Vertex {
    if i<UR_CAGE { return ur_face(i); }
    if i<UR_CAGE+GORGET_COUNT {
        let g = gorget_vertex(i-UR_CAGE);
        return UR_Vertex(vec4f(0),g.p,vec4f(g.n,1),g.p,vec4f(g.chart,0),6u,
                         vec4f(0),vec4f(0),vec4f(0));
    }
    if i<UR_COAT {
        let g = gorget_plate_vertex(i-UR_CAGE-GORGET_COUNT);
        return UR_Vertex(vec4f(0),g.p,vec4f(g.n,1),g.p,vec4f(g.chart,0),8u,
                         vec4f(0),vec4f(0),vec4f(0));
    }
    let h = dread_vertex(i-UR_COAT);
    return UR_Vertex(vec4f(0),h.p,vec4f(h.n,1),h.tangent,h.fiber,7u,
                     vec4f(0),vec4f(0),vec4f(0));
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
        case 1u: { // Isengard. A low fire clears the underside of the brow.
            return UR_Rig(plens_direction(vec2f(67,-18)),plens_direction(vec2f(-42,61)),
                vec3f(1.83,.72,.226),vec3f(.83,.89,.94),
                vec3f(.135,.161,.187),vec3f(.132,.049,.018),.235);
        }
        case 2u: { // Blue skylight and a warmer break between the trees.
            return UR_Rig(plens_direction(vec2f(-48,53)),plens_direction(vec2f(128,24)),
                vec3f(.28,.45,.62),vec3f(.44,.55,.60),
                vec3f(.165,.245,.345),vec3f(.085,.118,.138),.42);
        }
        default: { // Amon Hen. Split the warm sun from the cool canopy.
            let low = smoothstep(6.,15.,-ur_pitch());
            return UR_Rig(plens_direction(vec2f(-73,31)),plens_direction(vec2f(-132,29)),
                vec3f(1.08,.99,.93),vec3f(4.3,3.48,2.75)*(1.+.23*low),
                vec3f(.58,.74,.96),vec3f(.255,.222,.212),.145);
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

fn ur_visibility(map: texture_depth_2d, p: vec3f, n: vec3f, l: vec3f, radius: f32) -> f32 {
    let q = ur_shadow(p+.65*n,l);
    let size = vec2i(textureDimensions(map));
    let xy = (q.xy*vec2f(.5,-.5)+.5)*vec2f(size);
    let center = textureLoad(map,clamp(vec2i(xy),vec2i(0),size-1),0);
    let d = clamp(692.*(q.z-center),0.,22.);
    let max_pen = mix(3.6,9.,smoothstep(.16,.42,radius));
    let pen = clamp(radius*d,.72,max_pen);
    // Keep the contact kernel small. Interleave a second disk only when
    // the canopy penumbra spans more than the original eight-tap footprint.
    let offsets = array<vec2f,16>(vec2f(.18,.01),vec2f(-.32,.29),vec2f(.06,-.51),vec2f(.39,.51),
        vec2f(-.75,-.17),vec2f(.71,-.47),vec2f(-.23,.84),vec2f(-.48,-.84),
        vec2f(-.12,-.14),vec2f(.39,-.19),vec2f(-.14,.47),vec2f(-.53,-.36),
        vec2f(.71,.18),vec2f(-.73,.49),vec2f(.14,-.89),vec2f(.63,.73));
    let count = select(8u,16u,pen>3.6);
    var light = 0.;
    for (var j=0u;j<count;j++) {
        let sample_px = xy+offsets[j]*pen*(f32(size.x)/516.);
        let z = textureLoad(map,clamp(vec2i(sample_px),vec2i(0),size-1),0);
        let diff = (z-q.z)*692.+.36+.25*pen;
        light += smoothstep(-.64*pen,.18*pen,diff);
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
    // The low fire clears the brow from below but falls off above the
    // sockets. The cool overhead source can then model the chalk itself.
    let upper = smoothstep(288.,344.,p.y);
    let key = ur_visibility(KeyZ,p,n,rig.key,rig.radius)*select(1.,1.-.83*upper,fire);
    let rim = ur_visibility(RimZ,p,n,rig.rim,select(.14,.085,day));
    let bounce = select(0.,saturate(-.62*n.x-.78*n.y),day);
    let hemi = mix(rig.earth,rig.sky,.5+.5*n.y)+.48*bounce*rig.earth;
    let cool = select(1.,1.+.42*upper,fire);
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

// Conjunctival inflammation concentrated at the two canthi. Three
// engorged feeders join the smaller branches in weye_sclera. The iris
// and the portion of the cornea reflecting the sky stay clear.
fn ur_conjunctiva(p: vec2f, fp: f32, seed: u32) -> vec3f {
    let x = abs(p.x);
    let temple = p.x>0.;
    let reach = smoothstep(5.3,10.2,x);
    var veins = 0.;
    for (var i=0u; i<3u; i++) {
        let phase = 6.2831853*rnd(seed+19u*i+select(0u,79u,temple));
        let u = x-8.1-.78*sin(phase);
        let path = .21*p.x-1.3+(f32(i)-1.)*1.73+.42*sin(phase+x)+.13*sin(3.7*x-phase);
        let d = p.y-path;
        let branch = max(0.,-u);
        veins += weye_vessel(d,.096,fp)+smoothstep(0.,.55,branch)
            *weye_vessel(d+.61*branch*cos(phase),.058,fp);
    }
    let red = reach*(.32+veins*1.8)*(1.+.22*select(1.,0.,temple));
    return vec3f(.76,.625,.445)*exp(-vec3f(.145,1.13,.92)*red);
}

fn ur_eye(v: UR_Vertex, view: vec3f, light: UR_Light, fp: f32) -> vec3f {
    let left = v.kind==1u;
    let i = select(0u,4u,left);
    let center = LidCurves[i];
    let eye = WEYE_Eye(center.xyz-vec3f(0,0,UR_SHAPE.socket_mm),center.w,
                       LidCurves[i+1u].xy,LidCurves[i+2u],LidCurves[i+3u]);
    let axes = weye_gnm_axes(left);
    let optics = WEYE_Iris(vec3f(.25,1.26,.76),1.59,45.,291u+v.kind);
    var h = weye_trace_eye(eye,eye.center_mm+axes*(v.p-eye.center_mm),axes*view,optics,fp);
    let rig = light.rig;
    let sunlit = left && ur_light()==0u;
    let aperture = select(.53,.25,ur_light()==1u);
    let k = WEYE_Light(axes*rig.key,LTC_PI*rig.direct,light.vis.x*aperture,vec2f(rig.radius,rig.radius*1.45));
    // Put the broad fill in the sky term. Only a small gap in the canopy
    // reflects as a distinct catchlight. Feather it in reflection space.
    let gap = axes*plens_direction(vec2f(-21,6));
    let glint = smoothstep(.985,1.,dot(gap,h.surface.reflected));
    let f = WEYE_Light(gap,LTC_PI*rig.sky*select(.079,.56,sunlit),glint,vec2f(.135,.087));
    let r = WEYE_Light(axes*rig.rim,LTC_PI*rig.edge,light.vis.y,vec2f(.12,.31));
    var caustic: WEYE_Caustic;
    if h.iris_weight>0. {
        caustic = weye_caustic(h.iris_mm,k.direction);
        // Break up the radial pattern in refracted iris coordinates.
        // Corneal reflections stay neutral over the darker pigment.
        let fleck = bcc_noise(h.iris_mm/1.45,optics.seed+17u).x;
        let stain = smoothstep(.04,.62,fleck)*sm_band_keep(h.fp,.39,1.67);
        let amber = vec3f(1.16,1.15,.91);
        h.iris_color *= amber*mix(vec3f(1),vec3f(.68,.51,.34),stain);
    }
    let sky = select(.33*light.ambient+.15*rig.sky,.91*light.ambient+.88*rig.sky,sunlit);
    let hdr = weye_shade_eye_with_rim(eye,h,k,f,r,sky,caustic);
    let xy = h.surface.p.xy*weye_scale(eye);
    let lids = weye_lids(eye,(xy.x-eye.span_mm.x)/(eye.span_mm.y-eye.span_mm.x));
    let shade = mix(.44,1.,smoothstep(.09,3.64,lids.y-xy.y));
    var tint = vec3f(1);
    if h.iris_weight<1. {
        tint = mix(ur_conjunctiva(xy,h.fp,optics.seed),tint,max(h.iris_weight,glint));
    }
    let meniscus = weye_vessel(xy.y-lids.x-.29,.112,fp);
    let bead = smoothstep(.04,.78,dot(h.surface.n,gap))*(.6+.4*sin(1.47*xy.x));
    let film = .19*rig.sky*meniscus*bead*weye_flag_at(eye,h.surface.p,h.view,.5*fp);
    return select(.58,1.,left)*shade*(hdr*tint+film);
}

fn ur_oral(s: UralSurface, n: vec3f, view: vec3f, light: UR_Light) -> vec3f {
    // The aperture admits a diffuse sky return even when the lip blocks
    // the direct beam. Both wet lobes still obey their own shadow maps.
    let fill = (.32*light.ambient+.095*light.rig.sky)*s.rho;
    let key = light.key*ural_response(s,n,view,light.rig.key);
    let rim = light.rim*ural_response(s,n,view,light.rig.rim);
    return s.access*(fill+key+rim);
}

fn ur_armor(g: GorgetFinish, p: vec3f, n: vec3f, view: vec3f, light: UR_Light) -> vec3f {
    let l = light.rig.key;
    let u = normalize(cross(vec3f(0,1,0),l));
    let r = light.rig.radius;
    let rect = LTC_Rect(l,r*u,r*cross(l,u));
    // Soot on the recessed plate kills the bright pit highlights.
    // Retain bright metal only where the rolled edge rubs through it.
    let rub = smoothstep(.117,.204,g.albedo.g);
    let dent = bcc_noise(p/19.,857u);
    let normal = normalize(mix(n,g.normal,.38+.47*rub)+.069*dent.yzw);
    let alpha = clamp(g.alpha+.12-.04*rub,.22,.72);
    let lobe = ltc_ggx(normal,view,alpha,mix(.031,.083+.08*rub,g.metal));
    let gloss = ltc_eval_rect(rect,lobe)*LTC_PI/(4.*r*r);
    let edge = pow(saturate(dot(normal,normalize(view+light.rig.rim))),29.);
    let reflection = light.key*gloss+light.rim*edge*(.054+.115*g.metal);
    let soot = mix(vec3f(.38,.44,.5),vec3f(.65),rub);
    return ur_lambert(normal,light)*g.albedo*soot*(1.-.57*g.metal)+reflection;
}

fn ur_hair(v: UR_Vertex, n: vec3f, view: vec3f, light: UR_Light, fp: f32) -> vec3f {
    let t = safely(v.rest,vec3f(0,-1,0));
    let finish = dread_finish(v.attrib,n,t,fp);
    let key = dread_light(finish,n,view,light.rig.key);
    let rim = dread_light(finish,n,view,light.rig.rim);
    let cavity = finish.visibility*(.26+.74*max(light.vis.x,light.vis.y));
    return light.ambient*finish.color*cavity+light.key*key+light.rim*rim;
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
    var tuft: DreadTuft;
    let liquid = i>=DREAD_FRIZZ_COUNT;
    if liquid { tuft = ur_thread(i-DREAD_FRIZZ_COUNT); }
    else { tuft = dread_tuft(i); }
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
    return UR_Frizz(clip+vec4f(offset,0,0),tuft.p,tuft.t,vec2f(across,radius),u32(liquid));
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
    if v.liquid!=0u {
        let key = light.key*ur_wet_glint(t,view,light.rig.key);
        let rim = light.rim*ur_wet_glint(t,view,light.rig.rim);
        let sky = light.rig.sky*ur_wet_glint(t,view,plens_direction(vec2f(-21,6)));
        let shine = .73*(key+rim)+.41*sky;
        return layer(.043*light.ambient+shine,.46*cover);
    }
    let key = light.key*dread_scatter(t,view,light.rig.key);
    let rim = light.rim*dread_scatter(t,view,light.rig.rim);
    return layer(.055*light.ambient+key+rim,.72*cover);
}

// Fan two stress lines out of the glabella into the compressed brow.
// The valley drives both buried tissue and the split in the overlying clay.
fn ur_frown(p: vec3f, dp: mat2x3f, snarl: f32) -> vec4f {
    let x = sqrt(p.x*p.x+.4);
    let side = p.x/x;
    let y = p.y-311.;
    let root = x-3.2-.19*y-.7*side;
    let fork = x-11.-.46*y+.015*y*y+1.6*side;
    let a = hide_crease(vec4f(root,side,-.19,0),dp,.82,.73);
    let b = hide_crease(vec4f(fork,side,.03*y-.46,0),dp,.52,.40);
    let end = uruk_bell((y-8.)/13.)*smoothstep(-8.,1.,y);
    let d = uruk_forehead(p);
    let furrows = hide_crease(d,dp,.69,.58)
                + hide_crease(d-vec4f(10.7,0,0,0),dp,.54,.42);
    return (.67+.33*snarl)*(end*(a+b)+uruk_bell((p.x-4.)/38.)*furrows);
}

fn ur_paint(p: vec3f, dp: mat2x3f, contact: f32, wear: f32, flex: f32) -> ClayPaint {
    if contact<=0. || p.y<218. { return ClayPaint(); }
    let stencil = clay_hand_mm(p.xy);
    if stencil.x < -9. { return ClayPaint(); }
    let x = abs(p.x);
    let tip = uruk_bell(x/17.)*uruk_bell((p.y-268.)/13.);
    // The outside pad is already lifting away at the temple.
    let skip = smoothstep(40.,52.,p.x)*(1.-smoothstep(299.,345.,p.y));
    let rub = saturate(wear+.61*tip+.31*skip);
    return war_paint_clay(p,dp,stencil,contact*(1.-.47*skip),rub,flex,431u);
}

fn ur_skin(v: UR_Vertex, n: vec3f, view: vec3f, light: UR_Light,
           pixel: mat2x3f, depth: f32) -> UR_Plate {
    let p = v.rest;
    let x = abs(p.x);
    let front = smoothstep(68.,105.,p.z);
    let lid = (1.-smoothstep(6.,21.,length(vec2f(x-31.,p.y-302.))))*front;
    let nose = (1.-smoothstep(14.,29.,x))*smoothstep(246.,265.,p.y)*(1.-smoothstep(290.,309.,p.y))*front;
    let zygoma = uruk_bell((x-51.)/16.)*uruk_bell((p.y-279.)/18.)*front;
    // Between ring 5 and the bag the lip flags fade. Keep the wet
    // response through that span until it blends into the lining.
    let lip = smoothstep(.05,.9,v.attrib.w);
    let lower = saturate(v.attrib.y/max(.001,v.attrib.x+v.attrib.y));
    let pocket = max(0.,v.attrib.z);
    let crest = saturate(-13.*v.attrib.z);
    let hollow = 1.-.992*smoothstep(0.,.39,pocket);
    let tension = (.53+.39*zygoma+.28*nose)*(1.-lip)*(1.-lid);

    let basis = mat3x3f(v.grad_x.xyz,v.grad_y.xyz,v.grad_z.xyz);
    let dp = transpose(basis)*pixel;
    let fp_major = max(.005,sm_fp_major(dp));
    // One runoff field both strips the clay and wets the exposed skin.
    let runoff = bcc_noise(p*vec3f(.68,.083,.36),617u);
    let trail = smoothstep(.21,.68,runoff.x)*smoothstep(7.,20.,x)
              *front*sm_band_keep(fp_major,.49,1.96);
    let tear = uruk_bell((x-32.)/14.)*uruk_bell((p.y-294.)/4.)*front;
    let oil_zone = saturate(.73*nose+.53*zygoma+.067*front+.34*crest+.79*trail+.62*tear);
    let snarl = ur_snarl();
    let expr = SHPM_Expression(0,.67,0,.91,snarl,.18);
    let form = SHPM_Archetype(vec3f(0,1.14,3.94),vec3f(.19,-.01,.03),.8,1,1,.15,0,1);
    var folds: SHPM_Mesoscale;
    var frown = vec4f(0);
    if front>0. && p.y>179. {
        let rest_n = safely(cross(dp[1],dp[0]),n);
        folds = shpm_eval_micro_folds(p,rest_n,form,45.,expr,fp_major);
        frown = front*ur_frown(p,dp,snarl);
    }
    let scar = shpm_scar_mm(p,vec2f(57,305),vec2f(45,252));
    let hide = hide_4k_micro(p,dp,basis,oil_zone,tension,scar,frown,7023u);
    var detail = hide.detail;
    let mel = .251*exp(detail.log_mel_blood.x);
    let hb = .041*exp(detail.log_mel_blood.y+.26*zygoma+.43*lid);
    let base = skm_sample_albedo(mel,hb,.16,1.);
    let jaw = (1.-smoothstep(214.,256.,p.y))*smoothstep(13.,43.,x);
    let tone = mix(vec3f(1),vec3f(.65,.54,.79),lid)*mix(vec3f(1),vec3f(.71,.87,1.09),jaw);
    let forehead = smoothstep(304.,351.,p.y)*front;
    let cold = mix(vec3f(1),vec3f(.69,.85,1.03),forehead);
    let damaged = zygoma*(.31+.69*hide.abrasion)*smoothstep(-44.,28.,p.x);
    let malar = mix(vec3f(1),vec3f(1.54,.77,.92),damaged);
    var rho = hide_4k_albedo(hide,base)*tone*cold*malar;
    rho = mix(rho,vec3f(.026,.003,.005),smoothstep(.02,.28,pocket));
    var oil = hide.wet;
    var alpha = hide.alpha;
    detail.gradient = basis*detail.gradient;
    var saliva = 0.;
    if lip>0. {
        let roll = URAL_RING_MM*vec3f(v.grad_x.w,v.grad_y.w,v.grad_z.w);
        let chart = mat2x3f(v.grad_x.xyz,roll);
        let uv = vec2f(p.x,(v.attrib.w-1.)*URAL_RING_MM);
        let mouth = ural_lip(uv,lower,transpose(chart)*pixel,991u);
        rho = mix(rho,mouth.rho,lip);
        detail.gradient = mix(detail.gradient,chart*mouth.slope,lip);
        detail.variance_trace = mix(detail.variance_trace,mouth.variance,lip);
        detail.spec_mul = mix(detail.spec_mul,mouth.spec,lip);
        oil = mix(oil,mouth.wet,lip);
        alpha = mix(alpha,mouth.alpha,lip);
        saliva = mouth.wet*lip;
    }
    if p.y>199. && p.y<232. && x>8. && x<28. && p.z>112. {
        let drip = ural_dribble(p,dp);
        rho = mix(rho,vec3f(.071,.004,.007),.84*drip.x);
        detail.gradient = (1.-.89*drip.x)*detail.gradient+basis*drip.yzw;
        detail.variance_trace *= (1.-drip.x)*(1.-drip.x);
        detail.spec_mul = mix(detail.spec_mul,2.1,drip.x);
        alpha = mix(alpha,vec2f(.081,.28),drip.x);
        oil = max(oil,drip.x);
        saliva = max(saliva,drip.x);
    }
    let relief = .53*(1.-lip)*front;
    let deep = normalize(n+relief*(basis*folds.d_normal));
    let flex = saturate(folds.crease_sharpness-1.27*frown.x-.21*scar.x);
    let groove = 1.-.29*flex*(1.-lip);
    let film = sm_prepare_film(deep,view,vec4f(0),detail,vec3f(0),vec3f(0),alpha,
                                oil,groove,DfgLut,1.05,.78);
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
        // The same narrow canopy opening reflected by the cornea traces
        // the wet inner lip even when both directional lamps rake behind it.
        let gap = plens_direction(vec2f(-21,9));
        let access = smoothstep(116.,136.,v.p.z)*v.n_ao.w;
        reflection += LTC_PI*.27*access*saliva*light.rig.sky*dot(sm_eval_specular(film,gap),vec2f(1));
    }
    var radiance = diffuse+sm_ines_rational_clip(reflection,mix(3.1,1.85,lip));

    let socket = length(vec2f((x-31.)*.69,p.y-302.-.145*(x-31.)));
    let pressure = smoothstep(63.,92.,p.z)*smoothstep(7.,14.,socket)
                 *(1.-lip)*(1.-smoothstep(.0,.22,pocket));
    let brow = uruk_bell((x-35.)/13.)*uruk_bell((p.y-328.+.067*p.x)/12.);
    let wear = .15*hide.ridge+.33*zygoma*hide.ridge+.14*hide.wet+.54*trail+.44*brow;
    let paint = ur_paint(p,dp,pressure,wear,flex);
    if paint.coverage>0. {
        // sm_prepare_film clamps the narrow skin lobe at .54. Clay needs
        // its own matte lobe and energy debit. A broken flake uncovers
        // the original wet highlight at full strength in the gap.
        let through = mix(.87,.17,smoothstep(.025,.19,paint.thickness_mm));
        let slope = basis*paint.gradient+through*detail.gradient;
        let tangent = slope-deep*dot(slope,deep);
        let clay_n = normalize(deep-tangent);
        let variance = paint.variance_trace+through*through*detail.variance_trace;
        let clay = sm_lobe(clay_n,view,paint.alpha,variance,.032,DfgLut);
        let matte = ur_lambert(clay_n,light)*paint.color*(1.-clay.albedo);
        let sheen = LTC_PI*(light.key*sm_projected_ggx(clay,key,.032)
                           +light.rim*sm_projected_ggx(clay,rim,.032));
        radiance = mix(radiance,matte+sheen,paint.coverage);
        rho = mix(rho,paint.color,paint.coverage);
    }
    let occlusion = hollow*groove*(1.-.23*lid)*mix(.65,1.,v.n_ao.w);
    return ur_plate(occlusion*radiance,rho*occlusion,n,depth);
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
                rgb = ur_oral(ural_lining(v.rest,v.p,false),n,view,light);
                let inner = smoothstep(5.,5.8,v.attrib.w);
                return ur_plate(mix(plate.radiance.rgb,rgb,inner),plate.substrate.rgb*(1.-inner),n,depth);
            }
            rgb = ur_oral(ural_lining(v.rest,v.p,false),n,view,light);
        }
        case 1u,2u: { rgb = ur_eye(v,view,light,fp); }
        case 3u,4u: {
            let dental = ural_dental(v.rest,v.p,v.attrib.z,v.attrib.w,fp);
            rgb = ur_oral(dental,n,view,light);
        }
        case 5u: { rgb = ur_oral(ural_lining(v.rest,v.p,true),n,view,light); }
        case 6u: { rgb = ur_armor(gorget_finish(v.p,n,v.attrib.xyz,fp),v.p,n,view,light); }
        case 8u: { rgb = ur_armor(gorget_plate_finish(v.p,n,v.attrib.xyz,fp),v.p,n,view,light); }
        default: { rgb = ur_hair(v,n,view,light,fp); }
    }
    return ur_plate(rgb,vec3f(0),n,depth);
}
