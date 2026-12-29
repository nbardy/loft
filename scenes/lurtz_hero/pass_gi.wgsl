// SPDX-License-Identifier: Apache-2.0
//@import "common_abi.wgsl"
//@import "../../stdlib/noise/value3.wgsl"
//@import "../../stdlib/groom/curve.wgsl"
@group(3) @binding(0) var Direct: texture_2d<f32>;
@group(3) @binding(1) var Substrate: texture_2d<f32>;
@group(3) @binding(2) var Guide: texture_2d<f32>;
@group(3) @binding(3) var Frizz: texture_2d<f32>;

fn ur_backdrop(uv: vec2f) -> vec3f {
    if ur_clay() { return vec3f(.107+.074*(1.-uv.y)); }
    // Defocused tree trunks and openings in the canopy, behind the shoulder.
    let axis = vec3f(uv,1.);
    let trunk = grain3(axis*vec3f(11.,1.4,1.));
    let leaf = grain3(axis*vec3f(6.,9.,1.)+trunk)+.38*grain3(axis*vec3f(18.,23.,1.));
    let gap = smoothstep(.47,1.19,leaf+.46*trunk-.42*uv.y);
    switch ur_light() {
        case 1u: {
            let ember = smoothstep(.54,1.,trunk*leaf)*smoothstep(.18,.68,uv.y);
            return vec3f(.009,.006,.005)+vec3f(.53,.19,.036)*ember;
        }
        case 2u: { return mix(vec3f(.012,.031,.035),vec3f(.185,.289,.366),gap); }
        default: { return mix(vec3f(.041,.065,.053),vec3f(.539,.487,.312),gap); }
    }
}

// Screen-space first diffuse return in world millimetres. Guide.w is
// signed distance from focus. A zero normal identifies the clear color.
@fragment fn ur_gi_fs(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let size = vec2f(textureDimensions(Guide));
    let q = vec2i(px.xy);
    let g = textureLoad(Guide,q,0);
    // Resolve optical depth over both the silhouette and the shaded
    // surface. A subpixel wisp must not become an opaque GI blocker.
    let escape = textureLoad(Frizz,q,0);
    if dot(g.xyz,g.xyz)<.5 { return vec4f(over(ur_backdrop(px.xy/size),escape),1); }
    let cam = ur_camera(size);
    let focus = distance(cam.target_mm,cam.eye_mm);
    let pitch = cam.pixel_scale_at_1mm;
    let ray = cam.forward+pitch*((px.x-.5*size.x)*cam.right-(px.y-.5*size.y)*cam.up);
    let rho = textureLoad(Substrate,q,0).rgb;
    let radiance = textureLoad(Direct,q,0).rgb;
    let angle = 6.2831853*rnd(u32(q.x)+u32(q.y)*4711u);
    var bounce = vec3f(0);
    var occlusion = 0.;
    for (var j=0u;j<16u;j++) {
        let theta = angle+2.3999632*f32(j);
        let t = (f32(j)+.5)/16.;
        let radius = (.76+23.*t*t)/(pitch*(focus+g.w));
        let delta = vec2i(round(radius*vec2f(cos(theta),sin(theta))));
        let at = q+delta;
        if any(at<vec2i(0)) || any(at>=vec2i(size)) { continue; }
        let other = textureLoad(Guide,at,0);
        if dot(other.xyz,other.xyz)<.5 { continue; }
        let axis = f32(delta.x)*cam.right-f32(delta.y)*cam.up;
        let d = ray*(other.w-g.w)+axis*((focus+other.w)*pitch);
        let dist = length(d);
        let w = d/max(.51,dist);
        let block = max(0.,dot(w,g.xyz)-.105)*(1.-smoothstep(9.,36.,dist));
        let cosine = max(0.,-dot(w,other.xyz));
        occlusion += block;
        bounce += block*cosine*min(vec3f(1.),textureLoad(Direct,at,0).rgb);
    }
    let ao = 1.-.67*saturate(occlusion/8.);
    return vec4f(over(ao*radiance+rho*bounce/8.,escape),1);
}
