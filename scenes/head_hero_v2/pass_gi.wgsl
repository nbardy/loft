// SPDX-License-Identifier: Apache-2.0
//@import "common_abi.wgsl"
//@import "../../stdlib/lighting/uv_gi_sekme.wgsl"

@group(1) @binding(7) var<storage,read> GiOrder: array<u32>;
@group(1) @binding(8) var<storage,read> GiPosed: array<vec4f>;
@group(1) @binding(9) var<storage,read> GiTopo: array<vec4f>;
@group(2) @binding(2) var<storage,read_write> GiTrisOut: array<vec4u>;
@group(2) @binding(3) var<storage,read_write> GiControlOut: array<UGI_Uniforms>;

@compute @workgroup_size(64)
fn hh2_proxy_cs(@builtin(global_invocation_id) id: vec3u) {
    if id.x >= arrayLength(&GiOrder) { return; }
    let first = bitcast<vec4u>(GiTopo[1]).x + 3u*GiOrder[id.x];
    for (var j=0u; j<3u; j++) {
        let c = GiTopo[first+j];
        let pos = GiPosed[4u*u32(c.x)].xyz;
        let uv = select(UGI_HIT_EYE,ugi_pack_hit_uv(c.yz),c.w==0.);
        GiTrisOut[3u*id.x+j] = vec4u(bitcast<vec3u>(pos),uv);
    }
    // A still is a complete stratified estimate. All 16 slots are
    // overwritten before gathering, independent of prior frame history.
    if id.x==0u { GiControlOut[0] = UGI_Uniforms(UGI_SLOTS-1u,7103u,0,1); }
}

// Each heap node independently reduces its exact contiguous triangle
// interval. O(n log n) reads in exchange for one deterministic dispatch,
// no inter-workgroup barriers, atomic bounds, or stale internal nodes.
@compute @workgroup_size(64)
fn hh2_bounds_cs(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    if 2u*i+1u >= arrayLength(&ugi_nodes_out) { return; }
    let width = 1u << firstLeadingBit(i+1u);
    let j = i+1u-width;
    let count = arrayLength(&ugi_bvh_tris)/3u;
    let first = j*count/width;
    let end = (j+1u)*count/width;
    var lo = vec3f(1e20);
    var hi = vec3f(-1e20);
    for (var t=3u*first; t<3u*end; t++) {
        let p = ugi_vertex(t);
        lo = min(lo,p);
        hi = max(hi,p);
    }
    let leaf = width==16384u;
    ugi_nodes_out[2u*i] = vec4f(lo-.0001,f32(select(2u*i+1u,first,leaf)));
    ugi_nodes_out[2u*i+1u] = vec4f(hi+.0001,select(f32(2u*i+2u),-f32(end-first),leaf));
}

@fragment fn hh2_padding_fs(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let p = vec2i(px.xy);
    if textureLoad(ugi_uv_pos,p,0).a>0. { return vec4f(-1); }
    var uv = vec2f(-2);
    var best = 26;
    for (var y=-5; y<=5; y++) {
        for (var x=-5; x<=5; x++) {
            let q = p+vec2i(x,y);
            let r2 = x*x+y*y;
            if r2<best && all(q>=vec2i(0)) && all(q<vec2i(512)) && textureLoad(ugi_uv_pos,q,0).a>0. {
                uv = (vec2f(q)+.5)/512.;
                best = r2;
            }
        }
    }
    return vec4f(uv,0,0);
}

@compute @workgroup_size(8,8)
fn hh2_trace_cs(@builtin(global_invocation_id) id: vec3u) {
    let s = ugi_surface(id.xy);
    var u = ugi_control[0];
    u.update = id.z;
    var word = UGI_HIT_MISS;
    if s.uv.x>=0. {
        word = ugi_trace_bvh_ray(s.p+.2*s.n,ugi_cosine_ray(id.xy,s.n,u));
    }
    ugi_hits[ugi_offset(id.xy)+id.z] = word;
}

@group(3) @binding(12) var Band05mm: texture_2d<f32>;
@group(3) @binding(13) var Band1mm: texture_2d<f32>;
@group(3) @binding(14) var Band2mm: texture_2d<f32>;
@group(3) @binding(15) var Band4mm: texture_2d<f32>;
@group(3) @binding(16) var Tier2Albedo: texture_2d<f32>;
@group(3) @binding(17) var RestMask: texture_2d<f32>;

// Store the weighted wide bands and unpigmented bounce side by side.
// Sample them with the same chart coordinates as the two local lobes.
@fragment fn hh2_transport_fs(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let q = vec2i(px.xy)%vec2i(512);
    if px.x>=512. {
        // Use the same return as ugi_isinim_cs. Amplifying only the fine
        // bands gave green and blue a larger bounce gain than red.
        return textureLoad(ugi_aux,q,0);
    }
    let uv = ugi_dikis(vec2u(q),vec2u(512));
    if uv.x<0. { return vec4f(0); }
    let s = hh2_subject();
    let rec = HH2_RECIPES[s];
    // Evaluate 7-band SSS using the exact canonical spatially varying local blood
    // shared with hh2_skin (Tier2Albedo mip-1 + RestMask + rec.pigment.z).
    let uv_q = clamp(vec2i(uv*512.),vec2i(0),vec2i(511));
    let log_hb = textureLoad(Tier2Albedo,vec2i(1024,0)+uv_q,0).y;
    let rest = textureLoad(RestMask,uv_q,0).xyz+vec3f(0,300,0);
    let local_blood = hh2_sss_blood(log_hb,rest,s,rec.pigment.z);
    let d = sm_burley_d_mm(local_blood)*rec.sss;
    let r = sm_burley_weights(d.x);
    let g = sm_burley_weights(d.y);
    let b = sm_burley_weights(d.z);
    let h = array<vec4f,4>(textureLoad(Band05mm,q,0),textureLoad(Band1mm,q,0),
                           textureLoad(Band2mm,q,0),textureLoad(Band4mm,q,0));
    var sum = vec3f(0);
    for (var i=0u;i<4u;i++) {
        let k = i+3u;
        sum += vec3f(r[k],g[k],b[k])*ugi_unpremul(h[i]);
    }
    // Keep validity premultiplied through the final bilinear footprint.
    return vec4f(sum*h[0].a,h[0].a);
}
