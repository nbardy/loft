// SPDX-License-Identifier: MIT
// Copyright (C) 2016-2021, Intel Corporation. See stdlib/ref/xegtao_ref.wgsl
// for the upstream revision, complete MIT notice and reference kernels.
{{SCENE}}
{{XE}}

@group(1) @binding(0) var ShootGeom: texture_2d<f32>;
@group(1) @binding(1) var ShootAO: texture_2d<f32>;

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}

@fragment fn filterAO(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let p = vec2i(pos.xy);
    if textureLoad(ShootGeom,p,0).w <= 0.0 { return textureLoad(ShootAO,p,0); }
    let size = vec2f(textureDimensions(ShootGeom));
    let proj = xeProjection(viewVector(cameraRay(vec2f(0),size)), viewVector(cameraRay(size,size)), size);
    let weights = xeFilterWeights(xePixelEdges(ShootGeom,proj,p),
        xePixelEdges(ShootGeom,proj,p+vec2i(-1,0)),xePixelEdges(ShootGeom,proj,p+vec2i(1,0)),
        xePixelEdges(ShootGeom,proj,p+vec2i(0,-1)),xePixelEdges(ShootGeom,proj,p+vec2i(0,1)));
    let filtered = xeFilter(ShootAO,p,weights);
    let normal = normalize(viewVector(filtered.xyz));
    let packed = xeQuantize8(vec4f(normal*0.5+0.5, filtered.w));
    return vec4f(normalize(worldVector(packed.xyz * 2.0 - 1.0)), packed.w);
}
