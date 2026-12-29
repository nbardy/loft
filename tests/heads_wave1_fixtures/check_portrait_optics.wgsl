// SPDX-License-Identifier: Apache-2.0
//@import "triangle.wgsl"
//@import "../../stdlib/post/portrait_camera.wgsl"
//@import "../../stdlib/character/portrait_lens.wgsl"

fn probe_film(p: vec2f, hdr: vec3f) -> vec3f {
    let cam = plens_build_camera(0u,0u,0.0,vec2f(64));
    let point = vec3f((p-.5)*150.0+vec2f(0,278),120);
    let view = plens_view_dir(cam,point);
    let clip = plens_project_clip(cam,point);
    let fp = plens_world_fp_mm(cam,point,vec3f(0,0,1));
    let depth = plens_linear_depth_mm(cam,clip.z/clip.w);
    let width = depth*cam.pixel_scale_at_1mm;
    return pcam_tonemap_linear(hdr*view.z*plens_vignette(p,2.8)*width/max(.001,length(fp[0])));
}

@fragment fn fs_optics(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return vec4f(probe_film(px.xy/64.0,vec3f(.3)),1);
}
