// SPDX-License-Identifier: Apache-2.0
//@import "common_abi.wgsl"
//@import "../../stdlib/core/frame_uniform.wgsl"
//@import "../../stdlib/character/portrait_lens.wgsl"
//@import "../../stdlib/post/portrait_camera.wgsl"
//@import "../../stdlib/post/stylized_portrait.wgsl"

@group(1) @binding(0) var<storage,read> BinStats: array<u32>;
@group(1) @binding(1) var<storage,read> HairVolume: array<u32>;
@group(1) @binding(2) var<storage,read> HeadPosed: array<vec4f>;
@group(1) @binding(3) var<storage,read> HeadTopo: array<vec4f>;
@group(1) @binding(4) var<storage,read> GroomCfg: array<vec4f>;
@group(3) @binding(0) var Plate: texture_2d<f32>;
@group(3) @binding(1) var SpecPlate: texture_2d<f32>;
@group(3) @binding(2) var WetPlate: texture_2d<f32>;
@group(3) @binding(3) var Z: texture_depth_2d;
@group(3) @binding(4) var Fibers: texture_2d<f32>;
@group(3) @binding(5) var Coils: texture_2d<f32>;
// CelPlate for composite, LitPlate for bloom_x/finish, BloomX for bloom_y.
@group(3) @binding(6) var ColorInput: texture_2d<f32>;
@group(3) @binding(7) var WetZ: texture_depth_2d;
@group(3) @binding(8) var Linear: sampler;

fn hh2_build_camera(angle_id: u32, closeup_id: u32, yaw_offset_deg: f32, viewport_px: vec2f) -> PLENS_Camera {
    if angle_id <= 3u {
        return plens_build_camera(angle_id, closeup_id, yaw_offset_deg, viewport_px);
    }
    let shot = plens_framing_mm(closeup_id);
    let angles = hh2_turntable_deg(angle_id) + vec2f(yaw_offset_deg, 0.0);
    return plens_camera_at(shot.xyz, shot.w, PLENS_FOCAL_MM, angles, viewport_px);
}

fn hh2_over(base: vec3f, layer: vec4f) -> vec3f {
    return layer.rgb+(1.-saturate(layer.a))*base;
}

fn hh2_guide(q: vec2i, camera: PLENS_Camera) -> vec4f {
    let z = plens_linear_depth_mm(camera,textureLoad(Z,q,0));
    let oct = vec2f(textureLoad(Plate,q,0).a,textureLoad(SpecPlate,q,0).a);
    return vec4f(styl_normal(oct),z);
}

// Use the same ellipsoid as dg_local. Beyond its silhouette the closest
// point on the ray continues the crown direction along overhanging locks.
fn hh2_crown(eye: vec3f, ray: vec3f) -> vec3f {
    let inv = GroomCfg[14].xyz;
    let o = (eye-GroomCfg[13].xyz)*inv;
    let d = normalize(ray*inv);
    let q = o-d*dot(o,d);
    return normalize((q-d*sqrt(max(0.,1.-dot(q,q))))*inv);
}

fn hh2_illustrate(base: vec3f, backdrop: vec3f, bg: bool, pixel: vec2i,
                  wet: vec4f, coils: vec4f, fibers: vec4f, front_fibers: f32, amount: f32) -> vec3f {
    var p = styl_preset(1u);
    p.style_mix = amount;
    let size = vec2i(textureDimensions(Z));
    let cam = hh2_build_camera(hh2_angle(),hh2_closeup(),hh2_yaw(),vec2f(size));
    var s: STYL_Inputs;
    s.key = GroomCfg[1].xyz;
    s.cel = backdrop;
    s.wet = wet;
    // Match depth-ordered front-to-back hair order and apply coverage once.
    let coils_first = coils+(1.-saturate(coils.a))*fibers;
    let fibers_first = fibers+(1.-saturate(fibers.a))*coils;
    s.hair = mix(coils_first,fibers_first,front_fibers);
    if !bg {
        let cel = textureLoad(ColorInput,pixel,0);
        s.cel = cel.rgb;
        s.tissue = u32(cel.a);
        s.ink_guide = 2.*fract(cel.a);
        s.guide = hh2_guide(pixel,cam);
        let offsets = array<vec2i,4>(vec2i(-1,0),vec2i(1,0),vec2i(0,-1),vec2i(0,1));
        for (var i=0u;i<4u;i++) {
            let q = clamp(pixel+offsets[i],vec2i(0),size-1);
            let different = s.tissue!=u32(textureLoad(ColorInput,q,0).a);
            s.edge = max(s.edge,styl_ink_edge(s.guide,hh2_guide(q,cam),different,p));
        }
    }
    if s.hair.w>.28 {
        let ray = plens_pixel_ray(cam,vec2f(pixel)+.5,vec2f(size));
        s.view = -ray;
        s.screen = mat3x3f(cam.right,-cam.up,cam.forward);
        s.crown = hh2_crown(cam.eye_mm,ray);
        s.tangent = styl_hair_tangent(vec4f(0),pixel,size-1,Fibers,Coils);
    }
    return styl_apply_portrait(base,s,p);
}

// A pixel per active triangle, including backfaces and hidden surfaces.
// Red flags inversion, green counts coverage, blue flags a bad vertex.
fn hh2_triangle_audit(i: u32) -> vec4f {
    let tier = bitcast<vec4u>(HeadTopo[1u+hh2_tier()]);
    if 3u*i>=tier.z { return vec4f(0); }
    let first = tier.x+3u*i;
    if HeadTopo[first].w==6. && !hh2_has_tusks() { return vec4f(0); }
    var live: array<vec3f,3>;
    var rest: array<vec3f,3>;
    var bad_vertex = 0.;
    for (var j=0u; j<3u; j++) {
        let base = 4u*u32(HeadTopo[first+j].x);
        live[j] = HeadPosed[base].xyz;
        let r = HeadPosed[base+2u];
        rest[j] = r.xyz;
        bad_vertex = max(bad_vertex,r.w);
    }
    let a = cross(rest[1]-rest[0],rest[2]-rest[0]);
    let b = cross(live[1]-live[0],live[2]-live[0]);
    return vec4f(select(1.,0.,dot(a,b)>0.),1.,bad_vertex,1.);
}

@fragment fn hh2_composite_fs(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let p = vec2i(px.xy);
    let i = u32(p.y)*textureDimensions(Z).x+u32(p.x);
    if hh2_audit()==5u { return hh2_triangle_audit(i); }
    if hh2_audit()==3u {
        // Keep swept and coiled coverage separate from tiled fibers. The first blue
        // sample reports bin failure and the remainder tests the volume.
        var blue = 0.;
        if i==0u {
            // A skipped bake also leaves both error counters at zero.
            // Every style needs both bound roots and a populated medium.
            let empty = BinStats[8]==0u || BinStats[9]==0u || (hh2_subject()!=1u && (BinStats[7]==0u || BinStats[1]==0u));
            let expected = array<u32,5>(24,0,0,36,0)[hh2_subject()];
            let failed = BinStats[11]!=expected || BinStats[12]!=0u || BinStats[13]!=0u || BinStats[14]>12000u;
            blue = select(0.,1.,empty || failed || BinStats[3]!=0u || BinStats[5]!=0u || BinStats[10]!=0u);
        }
        else if i<=arrayLength(&HairVolume) { blue = select(0.,1.,(HairVolume[i-1u]>>24u)!=0u); }
        // One bit per red pixel survives half floats and sRGB without
        // truncating the integer CDFs. This corner is outside the bust.
        var coverage = textureLoad(Fibers,p,0).a;
        if p.x<32 && p.y<48 { coverage=f32((BinStats[u32(p.y)]>>u32(p.x))&1u); }
        return vec4f(coverage,textureLoad(Coils,p,0).a,blue,1);
    }
    let z_face = textureLoad(Z,p,0);
    let bg = z_face>=1.;
    let diffuse = textureLoad(Plate,p,0).rgb;
    if hh2_audit()!=0u { return vec4f(select(diffuse,vec3f(0),bg),1); }
    if hh2_clay() { return vec4f(vec3f(select(diffuse.x,.14,bg)),1); }
    let backdrop = array<vec3f,5>(vec3f(.032,.034,.038),vec3f(.024,.026,.030),
        vec3f(.028,.034,.036),vec3f(.020,.022,.020),vec3f(.036,.036,.040))[hh2_subject()];
    let body = select(diffuse+textureLoad(SpecPlate,p,0).rgb,backdrop,bg);
    // WetPlate already applies the single smooth depth fade in hh2_wet_fs;
    // keep only hard occlusion rejection against WetZ here (no double fade).
    let z_wet = textureLoad(WetZ,p,0);
    var film = vec4f(0);
    if z_wet<1. {
        let cam = hh2_build_camera(hh2_angle(),hh2_closeup(),hh2_yaw(),vec2f(textureDimensions(Z)));
        let dz_mm = plens_linear_depth_mm(cam,z_wet)-plens_linear_depth_mm(cam,z_face);
        if bg || dz_mm<=.65 { film = textureLoad(WetPlate,p,0); }
    }
    let wet = hh2_over(body,film);
    // True bald mode (style == 3): omit all hair/coils/fibers cleanly.
    if hh2_bald() { return vec4f(wet,1); }
    let coils = textureLoad(Coils,p,0);
    let fibers = textureLoad(Fibers,p,0);
    // Opaque locks (coils.a -> 1) own DG_LockZ, so any surviving Fibers pixel
    // was hardware depth-tested in front of them; translucent Coils (lashes,
    // 3D coils, overhanging fringes) sit in front of skin-hugging vellus/fibers.
    let front_fibers = smoothstep(.86,.98,coils.a);
    let coils_over_fibers = hh2_over(hh2_over(wet,fibers),coils);
    let fibers_over_coils = hh2_over(hh2_over(wet,coils),fibers);
    let base = mix(coils_over_fibers,fibers_over_coils,front_fibers);
    let style = hh2_style();
    if style<=0. { return vec4f(base,1); }
    return vec4f(hh2_illustrate(base,backdrop,bg,p,film,coils,fibers,front_fibers,style),1);
}

// Half resolution at the 1024² evaluation size. Bilinear samples at
// even pixel boundaries prefilter both axes before the Gaussian.
fn hh2_bloom(uv: vec2f, axis: vec2f) -> vec4f {
    if hh2_style()>=1. { return vec4f(0); }
    var sum = vec3f(0);
    var mass = 0.;
    for (var i=-6;i<=6;i++) {
        let w = exp(-.125*f32(i*i));
        sum += w*textureSampleLevel(ColorInput,Linear,uv+axis*f32(i),0.).rgb;
        mass += w;
    }
    return vec4f(sum/mass,1);
}
@fragment fn hh2_bloom_x(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return hh2_bloom(px.xy/512.,vec2f(1./512.,0));
}
@fragment fn hh2_bloom_y(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return hh2_bloom(px.xy/512.,vec2f(0,1./512.));
}

fn hh2_luma(p: vec2i, last: vec2i) -> f32 {
    return dot(textureLoad(ColorInput,clamp(p,vec2i(0),last),0).rgb,PCAM_LUMA);
}

@fragment fn hh2_finish_fs(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let p = vec2i(px.xy);
    let color = textureLoad(ColorInput,p,0).rgb;
    if hh2_clay() || hh2_audit()!=0u { return vec4f(color,1); }
    let size = vec2f(frame.size.xy);
    let uv = px.xy/size;
    let sensor = (uv-.5)*vec2f(24./36.,1)+.5;
    let ev = array<f32,5>(0,0,-.04,.04,-.04)[hh2_subject()];
    let exposure = exp2(ev)*plens_vignette(sensor,2.8);
    // Fade photographic effects out of ink. At zero use the original
    // bloom input unchanged, with no second interpolation on the plate.
    let style = hh2_style();
    var scene = color;
    if style<1. {
        let bloom = textureSampleLevel(Plate,Linear,uv,0.).rgb;
        scene = pcam_mix_bloom(color,bloom);
        if style>0. { scene = mix(scene,color,style); }
    }
    var developed = pcam_tonemap_srgb(exposure*scene);
    // Bypass the eight-neighbor kernel entirely on the raw comparison plates.
    let strength = hh2_unsharp()*(1.-style);
    if strength>0. {
        let last = vec2i(size)-1;
        let ring = array<vec2i,8>(vec2i(1,0),vec2i(0,1),vec2i(-1,0),vec2i(0,-1),
                                  vec2i(1,1),vec2i(-1,1),vec2i(1,-1),vec2i(-1,-1));
        var axial: vec4f;
        var diagonal: vec4f;
        for (var i=0u;i<4u;i++) {
            axial[i] = hh2_luma(p+ring[i],last);
            diagonal[i] = hh2_luma(p+ring[i+4u],last);
        }
        developed = pcam_unsharp_luma(developed,exposure*dot(color,PCAM_LUMA),exposure*axial,exposure*diagonal,strength);
    }
    let c = saturate(pcam_film_grain(developed,vec2u(p),frame.size.y,271u,hh2_grain()*(1.-style)));
    // The sRGB attachment encodes again. Preserve the exact linear toe.
    return vec4f(select(pow((c+.055)/1.055,vec3f(2.4)),c/12.92,c<=vec3f(.04045)),1);
}
