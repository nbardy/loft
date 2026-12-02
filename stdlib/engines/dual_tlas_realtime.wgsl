// SPDX-License-Identifier: Apache-2.0
{{SCENE}}
{{RAYS}}
{{LIGHT}}
{{MATERIAL}}

@group(2) @binding(0) var DualRasterColor: texture_2d<f32>;
@group(2) @binding(1) var DualRasterDepth: texture_depth_2d;
const DUAL_QUAD = array<u32,6>(0u,1u,2u,0u,2u,3u);
const DUAL_RECT = array<vec2f,4>(vec2f(0),vec2f(1,0),vec2f(1),vec2f(0,1));

struct DualVertex {
    @builtin(position) clip: vec4f,
    @location(0) position: vec3f,
    @location(1) normal: vec3f,
    @location(2) uv: vec2f,
    @location(3) @interpolate(flat) geometric: vec3f,
    @location(4) @interpolate(flat) id: u32,
    @location(5) @interpolate(flat) tag: f32,
}
fn dual_impostor_clip(b: DualNode, corner: u32) -> vec4f {
    if any(b.lo>b.hi) { return vec4f(2,2,0,1); }
    let m = frame.view_proj;
    let center = m*vec4f(.5*(b.lo+b.hi),1);
    let e = .5*(b.hi-b.lo);
    let extent = (abs(m[0])*e.x+abs(m[1])*e.y+abs(m[2])*e.z).xyw;
    let near_w = center.w-extent.z;
    let far_w = center.w+extent.z;
    if far_w<=0. { return vec4f(2,2,0,1); }
    var lo = vec2f(-1);
    var hi = vec2f(1);
    if near_w>0. {
        // The homogeneous intervals bound every projected corner with one
        // matrix multiply. If w crosses zero the full screen is conservative.
        let a = center.xy-extent.xy;
        let z = center.xy+extent.xy;
        lo = min(a/near_w,a/far_w);
        hi = max(z/near_w,z/far_w);
    }
    let pixel = 2./vec2f(frame.size.xy);
    let xy = mix(clamp(lo-pixel,vec2f(-1),vec2f(1)),clamp(hi+pixel,vec2f(-1),vec2f(1)),DUAL_RECT[corner]);
    return vec4f(xy,0,1);
}
@vertex fn raster_vertex(@builtin(vertex_index) index: u32) -> DualVertex {
    let id = index/6u;
    let p = DualPatches[id];
    let j = DUAL_QUAD[index%6u];
    let tag = p.n[0].w;
    if tag<=0. {
        var clip = vec4f(2,2,0,1);
        if tag<0. { clip = dual_impostor_clip(dual_instance_bounds(p,id),j); }
        return DualVertex(clip,vec3f(0),vec3f(0),vec2f(0),vec3f(0),id,tag);
    }
    let pos = p.p[j].xyz;
    let k = 1u+index%6u/3u;
    let g = normalize(cross(p.p[k].xyz-p.p[0].xyz,p.p[k+1u].xyz-p.p[0].xyz));
    return DualVertex(frame.view_proj*vec4f(pos,1),pos,p.n[j].xyz,unpack2x16unorm(p.p[j].uv),g,id,tag);
}
struct DualRasterSample { @location(0) color: vec4f, @builtin(frag_depth) depth: f32 }
@fragment fn raster_surface(v: DualVertex) -> DualRasterSample {
    var depth = v.clip.z;
    var hit: DualHit;
    var view: vec3f;
    if v.tag<0. {
        let ray = dual_camera_ray(v.clip.xy);
        hit = dual_miss(ray);
        if !dual_instance_hit(DualPatches[v.id],v.id,ray,false,&hit) { discard; }
        let projected = frame.view_proj*vec4f(hit.position,1);
        depth = clamp(projected.z/projected.w,0.,1.);
        view = -ray.direction;
    } else {
        let delta = frame.eye.xyz-v.position;
        view = normalize(delta);
        hit = DualHit(length(delta),v.id,u32(v.tag)-1u,v.uv,v.position,dual_normal(v.normal,v.geometric),v.geometric);
    }
    hit = dual_face_camera(hit,view);
    let s = dual_material(hit,view);
    // Cosine convolution of the linear sky and an unshadowed directional key.
    let ambient = DUAL_SKY_MEAN+(2./3.)*hit.normal.y*DUAL_SKY_SLOPE;
    let sun = select(vec3f(0),dual_sun_diffuse(hit.normal),dot(hit.geometric,DUAL_SUN)>0.);
    return DualRasterSample(vec4f(s.emission+clamp(s.albedo,vec3f(0),vec3f(1))*(ambient+sun),1),depth);
}
@fragment fn resolve(@builtin(position) pixel: vec4f) -> @location(0) vec4f {
    let xy = vec2i(pixel.xy);
    // The runner clears the depth attachment on its first writer each frame.
    var linear: vec3f;
    if textureLoad(DualRasterDepth,xy,0)<1. { linear = textureLoad(DualRasterColor,xy,0).rgb; }
    else { linear = dual_sky(loft_ray(pixel.xy)); }
    return vec4f({{FILM}}(linear),1);
}
