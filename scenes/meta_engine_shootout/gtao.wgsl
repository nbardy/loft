// SPDX-License-Identifier: MIT
// Copyright (C) 2016-2021, Intel Corporation. See stdlib/ref/xegtao_ref.wgsl
// for the upstream revision, complete MIT notice and reference kernels.
{{SCENE}}
{{XE}}

@group(1) @binding(0) var ShootGeom: texture_2d<f32>;
@group(1) @binding(1) var ShootMips: texture_2d<f32>;

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}

fn xeSample(proj: XeProjection, pixel: vec2i, level: i32) -> vec3f {
    var z: f32;
    if level == 0 {
        z = xeLinearDepth(ShootGeom,proj,pixel);
    } else {
        let q = clamp(pixel/2,vec2i(0),vec2i(textureDimensions(ShootMips))-1);
        z = textureLoad(ShootMips,q,0)[level-1];
    }
    // Like a clamped depth sampler, evaluate the original sample ray even
    // when the depth came from the image border.
    return xeSlope(proj,pixel)*z;
}

@fragment fn gtao(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let p = vec2i(pos.xy);
    let geom = textureLoad(ShootGeom,p,0);
    if geom.w <= 0.0 { return vec4f(0,1,0,1); }
    let size = vec2f(textureDimensions(ShootGeom));
    let proj = xeProjection(viewVector(cameraRay(vec2f(0),size)), viewVector(cameraRay(size,size)), size);
    let center = xeSample(proj,p,0) * 0.99920;
    let view = normalize(-center);
    let normal = normalize(viewVector(geom.xyz));
    let radius = 0.5 * XE_RADIUS_MULTIPLIER;
    let pixelRadius = radius / (center.z * proj.pixelStep.x);
    let noise = xeNoise(vec2u(p),0u);
    let slices = 3u;
    let steps = 3u;
    var sum = vec4f(0,0,0,saturate((10.0-pixelRadius)/100.0)*0.5);
    for (var i=0u; i<slices; i++) {
        let s = xeSlice(normal,view, (f32(i)+noise.x)/f32(slices)*XE_PI);
        var horizons = s.lowCos;
        for (var j=0u; j<steps; j++) {
            let offset = xeOffset(i,j,steps,noise.y,pixelRadius,s.direction);
            let level = i32(clamp(round(log2(offset.z) - 3.30),0.0,4.0));
            let positive = xeSample(proj,p+vec2i(offset.xy),level) - center;
            let negative = xeSample(proj,p-vec2i(offset.xy),level) - center;
            horizons = max(horizons, vec2f(xeHorizon(positive,view,s.lowCos.x,radius),
                                            xeHorizon(negative,view,s.lowCos.y,radius)));
        }
        sum += xeIntegrateSlice(s,view,horizons);
    }
    let ao = xeWorkingTerm(sum,slices);
    return vec4f(worldVector(ao.xyz),ao.w);
}
