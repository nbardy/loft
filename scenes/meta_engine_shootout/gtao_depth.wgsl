// SPDX-License-Identifier: MIT
// Copyright (C) 2016-2021, Intel Corporation. See stdlib/ref/xegtao_ref.wgsl
// for the upstream revision, complete MIT notice and reference kernels.
{{SCENE}}
{{XE}}

// Layout adapter for XeGTAO_PrefilterDepths16x16. Store four levels in the
// RGBA channels of a half-resolution image. Replicate each coarse texel
// across its child footprint so one point load can address any mip.
@group(2) @binding(0) var ShootGeom: texture_2d<f32>;
@group(2) @binding(1) var ShootMips: texture_storage_2d<rgba16float,write>;
var<workgroup> xeLevel1: array<f32,64>;
var<workgroup> xeLevel2: array<f32,16>;
var<workgroup> xeLevel3: array<f32,4>;
var<workgroup> xeLevel4: f32;

@compute @workgroup_size(8,8)
fn prefilterDepth(@builtin(global_invocation_id) global: vec3u, @builtin(local_invocation_id) lane: vec3u) {
    let p = vec2i(global.xy) * 2;
    let size = vec2f(textureDimensions(ShootGeom));
    let proj = xeProjection(viewVector(cameraRay(vec2f(0),size)), viewVector(cameraRay(size,size)), size);
    let z = vec4f(xeLinearDepth(ShootGeom,proj,p), xeLinearDepth(ShootGeom,proj,p+vec2i(1,0)),
                  xeLinearDepth(ShootGeom,proj,p+vec2i(0,1)), xeLinearDepth(ShootGeom,proj,p+vec2i(1,1)));
    let radius = 0.5;
    let i = lane.y * 8u + lane.x;
    let i2 = lane.y / 2u * 4u + lane.x / 2u;
    let i3 = lane.y / 4u * 2u + lane.x / 4u;
    xeLevel1[i] = xeHalf(xeDepthMip(z,radius));
    workgroupBarrier();
    if all((lane.xy & vec2u(1u)) == vec2u(0u)) {
        xeLevel2[i2] = xeHalf(xeDepthMip(vec4f(xeLevel1[i], xeLevel1[i+1u],
                                                       xeLevel1[i+8u], xeLevel1[i+9u]),radius));
    }
    workgroupBarrier();
    if all((lane.xy & vec2u(3u)) == vec2u(0u)) {
        xeLevel3[i3] = xeHalf(xeDepthMip(vec4f(xeLevel2[i2],xeLevel2[i2+1u],
                                                       xeLevel2[i2+4u],xeLevel2[i2+5u]),radius));
    }
    workgroupBarrier();
    if i == 0u {
        xeLevel4 = xeHalf(xeDepthMip(vec4f(xeLevel3[0],xeLevel3[1],xeLevel3[2],xeLevel3[3]),radius));
    }
    workgroupBarrier();
    if all(global.xy < textureDimensions(ShootMips)) {
        textureStore(ShootMips,global.xy,vec4f(xeLevel1[i],xeLevel2[i2],xeLevel3[i3],xeLevel4));
    }
}
