// SPDX-License-Identifier: Apache-2.0
// One work item per vertex gathers incident quads in stable source order.
@group(1) @binding(0) var<storage,read> Sculpt: array<vec4f>;
@group(1) @binding(1) var<storage,read> HeadTopo: array<vec2u>;
@group(1) @binding(2) var<storage,read> HeadRing: array<u32>;
@group(2) @binding(0) var<storage,read_write> PosedOut: array<vec4f>;

@compute @workgroup_size(64)
fn ur_normals_cs(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    if 3u*i>=arrayLength(&Sculpt) { return; }
    let p = Sculpt[3u*i];
    let rest = Sculpt[3u*i+1u];
    let info = bitcast<u32>(rest.w);
    let start = info&0xffffffu;
    let degree = info>>24u;
    var area = vec3f(0);
    var curvature = vec3f(0);
    var ux = vec3f(0);
    var uy = vec3f(0);
    var uz = vec3f(0);
    var roll = vec3f(0);
    for (var j=start;j<start+degree;j++) {
        let face = (HeadRing[j>>1u]>>((j&1u)*16u))&65535u;
        let pair = HeadTopo[face];
        let q = vec4u(pair.x,pair.x>>16u,pair.y,pair.y>>16u)&vec4u(65535u);
        let k = dot(vec4u(q==vec4u(i)),vec4u(0,1,2,3));
        let ia = 3u*q[(k+1u)&3u];
        let ib = 3u*q[(k+3u)&3u];
        let a = Sculpt[ia].xyz-p.xyz;
        let b = Sculpt[ib].xyz-p.xyz;
        let ra = Sculpt[ia+1u].xyz-rest.xyz;
        let rb = Sculpt[ib+1u].xyz-rest.xyz;
        ux += a*rb.x-b*ra.x;
        uy += a*rb.y-b*ra.y;
        uz += a*rb.z-b*ra.z;
        // Treat the vermilion ring number as a fourth rest coordinate.
        // It follows the lip over the crest even where rest Y turns back.
        let ring = Sculpt[3u*i+2u].w;
        roll += a*(Sculpt[ib+2u].w-ring)-b*(Sculpt[ia+2u].w-ring);
        area += cross(a,b);
        curvature += a*inverseSqrt(max(.000001,dot(a,a)))+b*inverseSqrt(max(.000001,dot(b,b)));
    }
    let n = area*inverseSqrt(max(1e-16,dot(area,area)));
    let cavity = dot(n,curvature)/max(1.,2.*f32(degree));
    let j = 7u*i;
    PosedOut[j] = p;
    PosedOut[j+1u] = vec4f(n,clamp(1.-1.55*cavity,.26,1.));
    PosedOut[j+2u] = vec4f(rest.xyz,0);
    PosedOut[j+3u] = Sculpt[3u*i+2u];
    // Area-weighted gradients of rest XYZ on the posed tangent plane.
    // Applying the transpose to a camera pixel gives its footprint on
    // stretched skin, without fragment derivatives or a second atlas.
    let dual = area/max(1e-12,dot(area,area));
    let dr = cross(dual,roll);
    PosedOut[j+4u] = vec4f(cross(dual,ux),dr.x);
    PosedOut[j+5u] = vec4f(cross(dual,uy),dr.y);
    PosedOut[j+6u] = vec4f(cross(dual,uz),dr.z);
}
