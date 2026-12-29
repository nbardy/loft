// SPDX-License-Identifier: Apache-2.0
//@import "../skin/micro_breakup.wgsl"

// Nobody UV transport and Inés two-beam cartilage lighting.
// All positions, distances and metric derivatives use mm. All light is
// linear. Advance update once per trace/gather pair, even if alternating
// GI and diffusion. Reset to zero on an atlas change or a camera cut.
//
// One update, with disjoint input and output views in each dispatch:
//   sekme -> topla (previous exit and indirect) -> isinim (new indirect)
//   -> yay05 x,y -> yay1 x,y -> yay2 x,y -> yay4 x,y
//   -> cikis (yay1 and through-light) -> exit for the next update.
// Use 64 x 64 groups for the 512² passes. The yay passes dispatch over
// their destinations and may downsample on the first axis. In the final
// shader use ugi_burley_diffuse with the four Y results and local light.
//
// Alias the same 4,194,304-word table as ugi_hits on write, ugi_hits_rd
// on read. Each invocation replaces just one slot. No initial clear.
// Active storage buffers: sekme 4, topla 2, refit 3, optical bake 1,
// diffusion and exit 0. No implicit parameter table or clock reads.
const UGI_SIZE = 512u;
const UGI_SLOTS = 16u;
const UGI_HIT_MISS: u32 = 0xFFFFFFFFu;
const UGI_HIT_EYE: u32 = 0xFFFFFFFEu;
const UGI_RANGE_MM = 400.0;

struct UGI_Uniforms {
    update: u32,   // zero-based GI update, independent of display frame
    seed: u32,
    env_gain: f32,
    blend: f32,    // 0 for progressive, 0.125 for animation
}

@group(1) @binding(0) var<storage, read> ugi_bvh_nodes: array<vec4f>;
@group(1) @binding(1) var<storage, read> ugi_bvh_tris: array<vec4u>;
@group(1) @binding(4) var<storage, read> ugi_hits_rd: array<u32>;
@group(1) @binding(5) var<storage, read> ugi_control: array<UGI_Uniforms>;
@group(1) @binding(6) var<storage, read> ugi_optical: array<vec4f>;
@group(2) @binding(0) var<storage, read_write> ugi_hits: array<u32>;
@group(2) @binding(1) var<storage, read_write> ugi_nodes_out: array<vec4f>;

@group(3) @binding(0) var ugi_uv_pos: texture_2d<f32>; // XYZ, positive on mapped texels in W
@group(3) @binding(1) var ugi_uv_nrm: texture_2d<f32>;
@group(3) @binding(2) var ugi_padding: texture_2d<f32>; // unfiltered dikis map
@group(3) @binding(3) var ugi_exit_uv: texture_2d<f32>;
@group(3) @binding(4) var ugi_irrad_prev: texture_2d<f32>;
@group(3) @binding(5) var ugi_albedo_uv: texture_2d<f32>; // wet A * hair root, validity
// Pass-local aliases (source, aux):
//   isinim = (direct E and ambient hair transmission, gathered E)
//   yay    = (preceding padded plate, metric columns)
//   cikis  = (yay1, transmitted radiance)
@group(3) @binding(6) var ugi_source: texture_2d<f32>;
@group(3) @binding(7) var ugi_aux: texture_2d<f32>;
@group(3) @binding(8) var ugi_linear: sampler; // linear clamp
@group(3) @binding(9) var ugi_irrad_out: texture_storage_2d<rgba16float, write>;
@group(3) @binding(10) var ugi_yay_out: texture_storage_2d<rgba16float, write>;
@group(3) @binding(11) var ugi_exit_out: texture_storage_2d<rgba16float, write>;

fn ugi_finite4(v: vec4f) -> bool {
    let exponent = vec4u(0x7f800000u);
    return all((bitcast<vec4u>(v) & exponent) != exponent);
}

// Clamp *before* half conversion. A finite f32 can still poison feedback
// when stored into a half-float target.
fn ugi_plate(v: vec4f) -> vec4f {
    if !ugi_finite4(v) { return vec4f(0); }
    return vec4f(clamp(v.rgb,vec3f(0),vec3f(65504)),saturate(v.a));
}

fn ugi_unpremul(v: vec4f) -> vec3f {
    return v.rgb/max(v.a,1e-5);
}

// Manual round-to-nearest avoids the Metal normalized-pair packing path.
// Saturate the combined word: (1,1) and its left neighbour are valid skin.
fn ugi_pack_hit_uv(uv: vec2f) -> u32 {
    let q = vec2u(floor(saturate(uv)*65535.0 + 0.5));
    return min(q.x | (q.y << 16u), 0xFFFFFFFDu);
}

fn ugi_unpack_hit_uv(word: u32) -> vec2f {
    return vec2f(vec2u(word & 65535u,word >> 16u)) / 65535.0;
}

fn ugi_hash3(a: u32, b: u32, c: u32) -> u32 {
    var h = (a*0x9e3779b1u) ^ (b*0x85ebca77u + 0x27d4eb2fu);
    h = ((h ^ (h >> 15u))*0x2c1b3c6du) ^ (c*0xc2b2ae3du);
    return (h ^ (h >> 13u))*0x297a2d39u;
}

fn ugi_pcg_next(state: ptr<function,u32>) -> f32 {
    let s = *state;
    *state = s*747796405u + 2891336453u;
    let w = ((s >> ((s >> 28u)+4u)) ^ s)*277803737u;
    // Leave two bits for the stratum. Even 3 + jitter is exactly
    // representable, with neither endpoint of the interval included.
    return (f32(((w >> 22u) ^ w) >> 11u)+0.5)/2097152.0;
}

fn ugi_cosine_ray(p: vec2u, n: vec3f, u: UGI_Uniforms) -> vec3f {
    let slot = u.update % UGI_SLOTS;
    let bin = (5u*slot + ugi_hash3(p.x,p.y,77u) + u.update/UGI_SLOTS) % UGI_SLOTS;
    var state = ugi_hash3(p.x,p.y,u.update ^ u.seed);
    let r2 = (f32(bin % 4u) + ugi_pcg_next(&state))*0.25;
    let phi = (f32(bin / 4u) + ugi_pcg_next(&state))*(0.5*OP_PI);
    // Duff et al. Orthonormal on both hemispheres, including the -Z pole.
    let s = select(-1.0,1.0,n.z >= 0.0);
    let a = -1.0/(s+n.z);
    let b = n.x*n.y*a;
    let t = vec3f(1.0+s*n.x*n.x*a,s*b,-s*n.x);
    let v = vec3f(b,s+n.y*n.y*a,-n.y);
    return sqrt(r2)*(cos(phi)*t + sin(phi)*v) + sqrt(max(0.0,1.0-r2))*n;
}

// Supply a 16-bin SAH proxy in parent-first, depth-contiguous order,
// root 0, with at most 32 internal levels.
// Node i uses rows 2i = (min.xyz, left), 2i+1 = (max.xyz, right).
// Leaf W fields are (first triangle, -count), count in 1..4. Indices
// in node W are numerical floats. Each triangle is three 16-byte rows
// (bits of posed XYZ, packed UV), CCW outside. An eye or aperture uses
// UGI_HIT_EYE at corner 0. Keep UV words as integers even in transit:
// some legitimate UV pairs have the bit pattern of a floating NaN.
fn ugi_vertex(row: u32) -> vec3f {
    return bitcast<vec3f>(ugi_bvh_tris[row].xyz);
}

// Refit after posing, one dispatch per depth, deepest first. Bind the
// nodes as ugi_nodes_out and a range row (first, count, 0, 0) in place
// of the GI control row. Children always belong to a completed dispatch.
@compute @workgroup_size(64)
fn ugi_refit_cs(@builtin(global_invocation_id) id: vec3u) {
    let first = ugi_control[0].update;
    let count = ugi_control[0].seed;
    let nodes = arrayLength(&ugi_nodes_out)/2u;
    if id.x >= count || first >= nodes || count > nodes-first { return; }
    let i = 2u*(first+id.x);
    let left = ugi_nodes_out[i].w;
    let right = ugi_nodes_out[i+1u].w;
    var lo = vec3f(1e30);
    var hi = vec3f(-1e30);
    if right < 0.0 {
        let start = u32(left);
        let size = u32(-right);
        let triangles = arrayLength(&ugi_bvh_tris)/3u;
        if size == 0u || size > 4u || start >= triangles || size > triangles-start { return; }
        for (var j = 0u; j < 3u*size; j++) {
            let v = ugi_vertex(3u*start+j);
            lo = min(lo,v);
            hi = max(hi,v);
        }
        // Sub-ULP grazing intersections of planar leaves must survive the slabs.
        lo -= vec3f(0.0001);
        hi += vec3f(0.0001);
    } else {
        let l = u32(left);
        let r = u32(right);
        if min(l,r) < first+count || max(l,r) >= nodes { return; }
        lo = min(ugi_nodes_out[2u*l].xyz,ugi_nodes_out[2u*r].xyz);
        hi = max(ugi_nodes_out[2u*l+1u].xyz,ugi_nodes_out[2u*r+1u].xyz);
    }
    ugi_nodes_out[i] = vec4f(lo,left);
    ugi_nodes_out[i+1u] = vec4f(hi,right);
}

struct UGI_Ray {
    origin: vec3f,
    dir: vec3f,
    inv: vec3f,
}

fn ugi_box(ray: UGI_Ray, node: u32, near_mm: f32, far_mm: f32) -> f32 {
    let lo = ugi_bvh_nodes[2u*node].xyz-ray.origin;
    let hi = ugi_bvh_nodes[2u*node+1u].xyz-ray.origin;
    // A parallel ray on a slab boundary is inside that slab. Avoid 0*inf.
    let parallel = abs(ray.dir) < vec3f(1e-12);
    if any(select(vec3f(0),max(lo,-hi),parallel) > vec3f(0)) { return -1.0; }
    let a = lo*ray.inv;
    let b = hi*ray.inv;
    let entry = select(min(a,b),vec3f(near_mm),parallel);
    let leave = select(max(a,b),vec3f(far_mm),parallel);
    let t0 = max(near_mm,max(entry.x,max(entry.y,entry.z)));
    let t1 = min(far_mm,min(leave.x,min(leave.y,leave.z)));
    return select(-1.0,t0,t1 >= t0);
}

struct UGI_Hit {
    t: f32,
    triangle: u32,
    bary: vec2f,
    back: bool,
}

fn ugi_intersect(ray: UGI_Ray, tri: u32, near_mm: f32, best: UGI_Hit) -> UGI_Hit {
    let a = ugi_vertex(3u*tri);
    let ab = ugi_vertex(3u*tri+1u)-a;
    let ac = ugi_vertex(3u*tri+2u)-a;
    let h = cross(ray.dir,ac);
    let det = dot(ab,h);
    if abs(det) <= 1e-9 { return best; }
    let d = ray.origin-a;
    let k = cross(d,ab);
    let uv = vec2f(dot(d,h),dot(ray.dir,k))/det;
    if any(uv < vec2f(0)) || uv.x+uv.y > 1.0 { return best; }
    let t = dot(ac,k)/det;
    if t < near_mm || t > best.t || (t == best.t && tri >= best.triangle) { return best; }
    return UGI_Hit(t,tri,uv,det < 0.0);
}

fn ugi_nearest(ray: UGI_Ray, near_mm: f32) -> UGI_Hit {
    let nodes = arrayLength(&ugi_bvh_nodes)/2u;
    let triangles = arrayLength(&ugi_bvh_tris)/3u;
    let miss = UGI_Hit(UGI_RANGE_MM,UGI_HIT_MISS,vec2f(0),false);
    if nodes == 0u || ugi_box(ray,0u,near_mm,miss.t) < 0.0 { return miss; }
    var best = miss;
    var stack: array<u32,32>;
    var depth = 0u;
    var node = 0u;
    // Only deferred siblings use stack slots. Bound visits even for a
    // malformed tree, and break equal-distance ties by primitive index.
    for (var visited = 0u; visited < nodes; visited++) {
        let left = u32(ugi_bvh_nodes[2u*node].w);
        let right = ugi_bvh_nodes[2u*node+1u].w;
        if right < 0.0 {
            let size = u32(-right);
            if size == 0u || size > 4u || left >= triangles || size > triangles-left { return miss; }
            for (var i = 0u; i < size; i++) {
                best = ugi_intersect(ray,left+i,near_mm,best);
            }
        } else {
            let r = u32(right);
            if min(left,r) <= node || max(left,r) >= nodes { return miss; }
            let a = ugi_box(ray,left,near_mm,best.t);
            let b = ugi_box(ray,r,near_mm,best.t);
            if a >= 0.0 || b >= 0.0 {
                let left_first = b < 0.0 || (a >= 0.0 && a <= b);
                if min(a,b) >= 0.0 {
                    if depth == 32u { return miss; }
                    stack[depth] = select(left,r,left_first);
                    depth++;
                }
                node = select(r,left,left_first);
                continue;
            }
        }
        if depth == 0u { break; }
        depth--;
        node = stack[depth];
    }
    return best;
}

fn ugi_trace_bvh_ray(origin_mm: vec3f, dir: vec3f) -> u32 {
    let safe = select(dir,vec3f(1),abs(dir) < vec3f(1e-12));
    let ray = UGI_Ray(origin_mm,dir,vec3f(1)/safe);
    var near_mm = 0.0;
    // A smooth surface may be just inside the proxy. Step past at most
    // four outward crossings without extending the original ray range.
    for (var skip = 0u; skip <= 4u; skip++) {
        let hit = ugi_nearest(ray,near_mm);
        if hit.triangle == UGI_HIT_MISS { break; }
        if hit.back {
            near_mm = hit.t+0.01;
            continue;
        }
        let i = 3u*hit.triangle;
        let a = ugi_bvh_tris[i].w;
        if a == UGI_HIT_EYE { return UGI_HIT_EYE; }
        let uv0 = ugi_unpack_hit_uv(a);
        let uv1 = ugi_unpack_hit_uv(ugi_bvh_tris[i+1u].w);
        let uv2 = ugi_unpack_hit_uv(ugi_bvh_tris[i+2u].w);
        return ugi_pack_hit_uv(uv0 + hit.bary.x*(uv1-uv0) + hit.bary.y*(uv2-uv0));
    }
    return UGI_HIT_MISS;
}

fn ugi_pixel(uv: vec2f, size: vec2u) -> vec2u {
    return min(vec2u(saturate(uv)*vec2f(size)),size-1u);
}

// Resolve the destination before reading any unpadded field. A dikis
// texel contains -1 for interior, -2 for empty, or the opposite chart's
// continuous UV. Bind the corresponding pay map at each output resolution.
// Every written plate thus includes a fresh halo for the next linear pass.
fn ugi_dikis(p: vec2u, size: vec2u) -> vec2f {
    let center = (vec2f(p)+0.5)/vec2f(size);
    let q = textureLoad(ugi_padding,ugi_pixel(center,textureDimensions(ugi_padding)),0).rg;
    if q.x < -1.5 { return vec2f(-2); }
    if q.x < -0.5 { return center; }
    return q;
}

struct UGI_Surface {
    uv: vec2f,
    p: vec3f,
    n: vec3f,
}

fn ugi_surface(p: vec2u) -> UGI_Surface {
    let uv = ugi_dikis(p,vec2u(UGI_SIZE));
    let empty = UGI_Surface(vec2f(-2),vec3f(0),vec3f(0));
    if uv.x < 0.0 { return empty; }
    let pos = textureLoad(ugi_uv_pos,ugi_pixel(uv,textureDimensions(ugi_uv_pos)),0);
    let normal = textureLoad(ugi_uv_nrm,ugi_pixel(uv,textureDimensions(ugi_uv_nrm)),0);
    if !ugi_finite4(pos) || !ugi_finite4(normal) || pos.w <= 0.0 ||
       dot(normal.xyz,normal.xyz) < 1e-8 { return empty; }
    return UGI_Surface(uv,pos.xyz,normalize(normal.xyz));
}

fn ugi_offset(p: vec2u) -> u32 {
    return (p.y*UGI_SIZE+p.x)*UGI_SLOTS;
}

@compute @workgroup_size(8,8)
fn ugi_sekme_cs(@builtin(global_invocation_id) id: vec3u) {
    if any(id.xy >= vec2u(UGI_SIZE)) { return; }
    let u = ugi_control[0];
    let slot = ugi_offset(id.xy) + u.update % UGI_SLOTS;
    if slot >= arrayLength(&ugi_hits) { return; }
    let surface = ugi_surface(id.xy);
    var word = UGI_HIT_MISS;
    if surface.uv.x >= 0.0 {
        let dir = ugi_cosine_ray(id.xy,surface.n,u);
        word = ugi_trace_bvh_ray(surface.p + 0.2*surface.n,dir);
    }
    ugi_hits[slot] = word;
}

fn ugi_exit_at(uv: vec2f) -> vec3f {
    let v = textureSampleLevel(ugi_exit_uv,ugi_linear,uv,0.0);
    return ugi_unpremul(ugi_plate(v));
}

fn ugi_gather(p: vec2u) -> vec4f {
    let surface = ugi_surface(p);
    if surface.uv.x < 0.0 { return vec4f(0); }
    let u = ugi_control[0];
    let first = ugi_offset(p);
    let filled = min(u.update,UGI_SLOTS-1u)+1u;
    if first+filled > arrayLength(&ugi_hits_rd) { return vec4f(0); }
    let room = OP_PI*6.3*u.env_gain*mix(vec3f(0.0204,0.0199,0.0192),
        vec3f(0.0329,0.0345,0.0378),smoothstep(0.0,1.0,-surface.n.z));
    // Update zero only sees the room. Do not blend a stale face out
    // with a weight of zero: even a zero-weight NaN can poison the sum.
    var eye = vec3f(0);
    if u.update > 0u { eye = 0.45*ugi_exit_at(surface.uv); }
    var e = vec4f(0);
    for (var i = 0u; i < filled; i++) {
        let word = ugi_hits_rd[first+i];
        switch word {
            case UGI_HIT_MISS: { e += vec4f(room,1); }
            case UGI_HIT_EYE: { e += vec4f(eye,0); }
            default: {
                if u.update > 0u {
                    e += vec4f(ugi_exit_at(ugi_unpack_hit_uv(word)),0);
                }
            }
        }
    }
    let sample_e = e/f32(filled);
    // A growing prefix already includes every ray once. Blending prefixes
    // again would give the first stratum a disproportionate weight.
    if u.update == 0u || (u.blend<=0. && u.update<UGI_SLOTS) { return sample_e; }
    let old = textureLoad(ugi_irrad_prev,p,0);
    if !ugi_finite4(old) { return sample_e; }
    let w = select(1./(2.+f32(max(u.update,UGI_SLOTS)-UGI_SLOTS)),saturate(u.blend),u.blend > 0.0);
    return mix(old,sample_e,w);
}

// Alpha is openness, independent of irradiance and of chart validity.
@compute @workgroup_size(8,8)
fn ugi_topla_cs(@builtin(global_invocation_id) id: vec3u) {
    if any(id.xy >= vec2u(UGI_SIZE)) { return; }
    textureStore(ugi_irrad_out,id.xy,ugi_plate(ugi_gather(id.xy)));
}

// Populate the metric texture at UV rasterization. The two columns of
// J^+ [T B] transport orthogonal physical axes into a sheared UV chart.
// M M^T = (J^T J)^-1. A collapsed chart returns zero step on both axes.
fn ugi_metric(pu_mm: vec3f, pv_mm: vec3f) -> vec4f {
    let chart = sm_chart_footprint(pu_mm,pv_mm,vec3f(0),vec3f(0),1.0,0.0);
    return vec4f(chart.uv_per_mm[0],chart.uv_per_mm[1]);
}

fn ugi_albedo_at(uv: vec2f) -> vec4f {
    return saturate(textureLoad(ugi_albedo_uv,ugi_pixel(uv,textureDimensions(ugi_albedo_uv)),0));
}

@compute @workgroup_size(8,8)
fn ugi_isinim_cs(@builtin(global_invocation_id) id: vec3u) {
    let size = textureDimensions(ugi_yay_out);
    if any(id.xy >= size) { return; }
    let uv = ugi_dikis(id.xy,size);
    var source = vec4f(0);
    if uv.x >= 0.0 {
        let a = ugi_albedo_at(uv);
        let direct = textureLoad(ugi_source,ugi_pixel(uv,textureDimensions(ugi_source)),0);
        let bounce = textureSampleLevel(ugi_aux,ugi_linear,uv,0.0).rgb;
        let irradiance = direct.rgb + saturate(direct.a)*bounce;
        source = sm_burley_source(a.rgb,irradiance,a.a);
    }
    textureStore(ugi_yay_out,id.xy,ugi_plate(source));
}

// Seven samples per axis. The incremental sigmas have squared lengths
// 0.25, 0.75, 3 and 12 mm², giving cumulative widths 0.5, 1, 2 and 4 mm.
// The source includes the opposite seam out through the kernel support
// (three steps plus a bilinear footprint). Empty texels carry zero mass.
const UGI_G7 = vec4f(0.39894,0.24197,0.05399,0.00443);
const UGI_SIGMA_MM = vec4f(0.5,0.866025404,1.732050808,3.464101615);

fn ugi_yay_value(uv: vec2f, band: u32, vertical: bool) -> vec4f {
    let metric = textureLoad(ugi_aux,ugi_pixel(uv,textureDimensions(ugi_aux)),0);
    let step_uv = UGI_SIGMA_MM[band]*select(metric.xy,metric.zw,vertical);
    var sum = UGI_G7[0]*textureSampleLevel(ugi_source,ugi_linear,uv,0.0);
    for (var i = 1u; i <= 3u; i++) {
        let delta = f32(i)*step_uv;
        let lo = textureSampleLevel(ugi_source,ugi_linear,uv-delta,0.0);
        let hi = textureSampleLevel(ugi_source,ugi_linear,uv+delta,0.0);
        sum += UGI_G7[i]*(lo+hi);
    }
    if sum.a <= 0.02 { return vec4f(0); }
    return vec4f(sum.rgb/sum.a,1);
}

fn ugi_yay(p: vec2u, band: u32, vertical: bool) {
    let size = textureDimensions(ugi_yay_out);
    if any(p >= size) { return; }
    let uv = ugi_dikis(p,size);
    var value = vec4f(0);
    if uv.x >= 0.0 { value = ugi_yay_value(uv,band,vertical); }
    textureStore(ugi_yay_out,p,ugi_plate(value));
}

@compute @workgroup_size(8,8)
fn ugi_yay05_x_cs(@builtin(global_invocation_id) id: vec3u) { ugi_yay(id.xy,0u,false); }
@compute @workgroup_size(8,8)
fn ugi_yay05_y_cs(@builtin(global_invocation_id) id: vec3u) { ugi_yay(id.xy,0u,true); }
@compute @workgroup_size(8,8)
fn ugi_yay1_x_cs(@builtin(global_invocation_id) id: vec3u) { ugi_yay(id.xy,1u,false); }
@compute @workgroup_size(8,8)
fn ugi_yay1_y_cs(@builtin(global_invocation_id) id: vec3u) { ugi_yay(id.xy,1u,true); }
@compute @workgroup_size(8,8)
fn ugi_yay2_x_cs(@builtin(global_invocation_id) id: vec3u) { ugi_yay(id.xy,2u,false); }
@compute @workgroup_size(8,8)
fn ugi_yay2_y_cs(@builtin(global_invocation_id) id: vec3u) { ugi_yay(id.xy,2u,true); }
@compute @workgroup_size(8,8)
fn ugi_yay4_x_cs(@builtin(global_invocation_id) id: vec3u) { ugi_yay(id.xy,3u,false); }
@compute @workgroup_size(8,8)
fn ugi_yay4_y_cs(@builtin(global_invocation_id) id: vec3u) { ugi_yay(id.xy,3u,true); }

// Store pi times outgoing radiance, premultiplied by chart validity.
// Transmission bypasses diffusion but still lights opposing skin.
@compute @workgroup_size(8,8)
fn ugi_cikis_cs(@builtin(global_invocation_id) id: vec3u) {
    if any(id.xy >= vec2u(UGI_SIZE)) { return; }
    let uv = ugi_dikis(id.xy,vec2u(UGI_SIZE));
    var radiance = vec4f(0);
    if uv.x >= 0.0 {
        let a = ugi_albedo_at(uv);
        let h = textureSampleLevel(ugi_source,ugi_linear,uv,0.0);
        let through = textureLoad(ugi_aux,ugi_pixel(uv,textureDimensions(ugi_aux)),0).rgb;
        let outgoing = sqrt(a.rgb)*ugi_unpremul(h) + OP_PI*through;
        radiance = a.a*vec4f(outgoing,1);
    }
    textureStore(ugi_exit_out,id.xy,ugi_plate(radiance));
}

// Sigg & Hadwiger cubic B-spline. Interpolate all four channels together
// so a bilinear footprint straddling an empty gutter stays normalized.
fn ugi_bicubic(tex: texture_2d<f32>, lin: sampler, uv: vec2f) -> vec4f {
    let size = vec2f(textureDimensions(tex));
    let x = uv*size-0.5;
    let f = fract(x);
    let g = 1.0-f;
    let w0 = g*g*g/6.0;
    let w1 = (4.0-6.0*f*f+3.0*f*f*f)/6.0;
    let w3 = f*f*f/6.0;
    let p = w0+w1;
    let q = 1.0-p;
    let a = (floor(x)-0.5+w1/p)/size;
    let b = (floor(x)+1.5+w3/q)/size;
    let lo = p.x*textureSampleLevel(tex,lin,a,0.0)
           + q.x*textureSampleLevel(tex,lin,vec2f(b.x,a.y),0.0);
    let hi = p.x*textureSampleLevel(tex,lin,vec2f(a.x,b.y),0.0)
           + q.x*textureSampleLevel(tex,lin,b,0.0);
    return p.y*lo + q.y*hi;
}

// Use for each directional light. For area lights integrate the same
// three normals separately. Add indirect E to each local band once.
fn ugi_local_light(skin: SM_Skin, light: vec3f, energy: vec3f) -> array<vec3f,3> {
    let cosines = sm_burley_cosines(skin,light);
    return array<vec3f,3>(energy*cosines.x,energy*cosines.y,energy*cosines.z);
}

// Both local and UV paths have DC response A*E/pi before the single
// exit-only cavity and directional Fresnel debit. Add specular separately.
fn ugi_burley_diffuse(skin: SM_Skin, albedo: vec3f, blood: f32, local: array<vec3f,3>,
                       yay05: texture_2d<f32>, yay1: texture_2d<f32>,
                       yay2: texture_2d<f32>, yay4: texture_2d<f32>,
                       lin: sampler, uv: vec2f, cavity_ao: f32, through: vec3f) -> vec3f {
    let broad = array<vec3f,4>(
        ugi_unpremul(ugi_bicubic(yay05,lin,uv)),
        ugi_unpremul(textureSampleLevel(yay1,lin,uv,0.0)),
        ugi_unpremul(textureSampleLevel(yay2,lin,uv,0.0)),
        ugi_unpremul(textureSampleLevel(yay4,lin,uv,0.0)));
    let body = sm_burley_diffuse(skin,albedo,blood,local,broad);
    return saturate(cavity_ao)*(body + skin.diffuse_pass*through);
}

// Alias SceneOpticalBuf as ugi_optical in the pigment bake. Its optional
// second directory entry (row 2, raw u32) is (first row, subject stride,
// 384, 1). Rows are rest XYZ mm and a *numeric* 24-bit integer, low byte
// first: log melanin UNORM8 over [.002,.35], log blood over [.0005,.15],
// oxygenation UNORM8. All four fields remain finite f32. 6,144 B/subject.
const UGI_EAR_NODES = 384u;
const UGI_EAR_SIGMA_MM = 2.6;

// Input and output (ln melanin, ln Hb, O2). Old tables have no ear block.
// A missing or distant cloud leaves the underlying complexion untouched.
fn ugi_ear_rbf(rest_mm: vec3f, subject: u32, base: vec3f, ear: f32) -> vec3f {
    let rows = arrayLength(&ugi_optical);
    if ear <= 0.0 || rows < 4u { return base; }
    let header = bitcast<vec4u>(ugi_optical[0]);
    let info = bitcast<vec4u>(ugi_optical[2]);
    if header.w != rows || subject >= header.z || info.x < 4u || info.x >= rows ||
       info.y < UGI_EAR_NODES || info.z != UGI_EAR_NODES || info.w != 1u { return base; }
    let available = rows-info.x;
    if available < UGI_EAR_NODES || subject > (available-UGI_EAR_NODES)/info.y { return base; }
    let first = info.x + subject*info.y;
    var sum = vec4f(0);
    for (var i = 0u; i < UGI_EAR_NODES; i++) {
        let node = ugi_optical[first+i];
        let d = (rest_mm-node.xyz)/UGI_EAR_SIGMA_MM;
        let r2 = dot(d,d);
        if r2 > 25.0 { continue; }
        let q = (vec3u(u32(node.w)) >> vec3u(0,8,16)) & vec3u(255);
        sum += exp(-0.5*r2)*vec4f(vec3f(q)/255.0,1);
    }
    if sum.w <= 1e-5 { return base; }
    let mean = sum.xyz/sum.w;
    let logs = mix(log(vec2f(.002,.0005)),log(vec2f(.35,.15)),mean.xy);
    return mix(base,vec3f(logs,mean.z),saturate(ear)*smoothstep(0.0,0.05,sum.w));
}

// Bake before spectral conversion. Preserve O2 separately from bilirubin.
// Run only the RBF on high-stretch regions, with the same 3D fields across
// both sides of the cut. Return physical fractions for the skin model.
fn ugi_chromophores(rest_mm: vec3f, subject: u32, log_mel_hb_oxy: vec3f,
                     ear: f32, age_w: vec4f, seed: u32) -> vec3f {
    let pigment = ugi_ear_rbf(rest_mm,subject,log_mel_hb_oxy,ear);
    let meso = sm_kizarik(rest_mm,age_w,seed);
    return saturate(vec3f(exp(pigment.xy+meso),pigment.z));
}

const UGI_EAR_KEY = vec3f(-0.36,0.56,0.86);
const UGI_EAR_FILL = vec3f(0.57,0.69,-0.51);
const UGI_EAR_SIGMA_T = vec3f(0.205,0.394,0.599);

// Project in the same orthographic beam frame as the thickness raster.
// UVZ is local to a single viewport, Z increases away from the light.
// For the reference rig rotate UGI_EAR_KEY and UGI_EAR_FILL into head
// space. Each beam carries its own depth scale and unshadowed light.
struct UGI_Beam {
    uvz: vec3f,
    depth_mm: f32,
    receive: vec3f,
}

fn ugi_beam(p_mm: vec3f, n: vec3f, center_mm: vec3f, span_mm: vec3f,
            to_light: vec3f, radiance: vec3f) -> UGI_Beam {
    let dir = normalize(to_light);
    let axes = openpbr_frame(dir,vec3f(1,0,0));
    let q = transpose(axes)*(p_mm-center_mm);
    let uvz = 0.5 + vec3f(q.x,-q.y,-q.z)/span_mm;
    return UGI_Beam(uvz,span_mm.z,radiance*saturate(-dot(n,dir)));
}

// 512² or larger, key above fill. Clamp to the half-viewport at the
// *coarser* mip as well. Adjacent beams may see opposite sides of an ear.
fn ugi_beam_tap(tex: texture_2d<f32>, lin: sampler, uv: vec2f, beam: u32,
                delta: vec2f, lod: f32) -> vec2f {
    let size = vec2f(textureDimensions(tex));
    let start = vec2f(0,0.5*f32(beam));
    let extent = vec2f(1,0.5);
    let margin = 0.5*exp2(ceil(lod))/size;
    let local = clamp(uv*extent + delta/size,margin,max(margin,extent-margin));
    return textureSampleLevel(tex,lin,start+local,lod).rg;
}

// layer RG = (coverage*(1-Z), coverage), fibre RG = (alpha, alpha*(1-Z)).
// Filter the premultiplied pair before division. Averaging clear depth into
// thin rim pixels would manufacture centimetres of opaque cartilage.
fn ugi_beam_depth(layer: texture_2d<f32>, fibre: texture_2d<f32>, lin: sampler,
                  beam: UGI_Beam, index: u32) -> vec2f {
    let lod = min(2.53,f32(textureNumLevels(layer)-1u));
    var front = vec2f(0);
    var shadow = 0.0;
    for (var i = 0u; i < 9u; i++) {
        let d = vec2f(f32(i%3u),f32(i/3u))-1.0;
        front += ugi_beam_tap(layer,lin,beam.uvz.xy,index,d*exp2(lod),lod);
        let hair = ugi_beam_tap(fibre,lin,beam.uvz.xy,index,1.5*d,0.0);
        if hair.x > 1e-4 {
            let dz = beam.uvz.z - (1.0-hair.y/hair.x);
            shadow += hair.x*smoothstep(-0.02,0.04,dz);
        }
    }
    if front.y <= 1e-4 { return vec2f(-1,0); }
    let z = 1.0-front.x/front.y;
    return vec2f(max(0.0,beam.uvz.z-z)*beam.depth_mm,saturate(shadow/9.0));
}

// Masks in order: pinna, alar wing, deep opening, lip parting. The
// cartilage fraction exchanges the thin-wall fit for Beer-Lambert at the
// same point. Both fits describe the same incident photons.
fn ugi_thin_wall(s: f32, masks: vec4f, cartilage: f32, sigma_t: vec3f) -> vec3f {
    let beer = vec3f(.369,.215,.130)*exp(-max(sigma_t,vec3f(0))*max(1.75,s));
    let pinna = vec3f(.22,.085,.060)*exp(-vec3f(.32,.95,1.05)*max(s,1.5))
               *(1.0-smoothstep(5.0,7.0,s));
    let concha = vec3f(.055,.013,.009)*exp(-.10*s)*smoothstep(2.0,5.0,s);
    let alar = vec3f(.47,.74,.40)*exp(-vec3f(.89,2.27,3.0)*max(s,1.0))
              *(1.0-smoothstep(7.0,9.0,s));
    let deep = vec3f(.072,.0149,.0086)*exp(-.045*s)*smoothstep(4.0,10.0,s);
    let lip = vec3f(.085,.017,.015)*exp(-.96*(1.0-exp(-s/8.0)))
             *smoothstep(.3,2.0,s)*(1.0-smoothstep(15.0,40.0,s));
    let m = saturate(masks);
    return m.x*mix(pinna+concha,beer,saturate(cartilage)) + m.y*alar + m.z*deep + m.w*lip;
}

// Feed this separate radiance plate to both cikis and the final exit.
// Pass UGI_EAR_SIGMA_T for the reference absorption, or a tissue recipe.
fn ugi_transmission(layer: texture_2d<f32>, fibre: texture_2d<f32>, lin: sampler,
                    beams: array<UGI_Beam,2>, masks: vec4f, cartilage: f32,
                    sigma_t: vec3f) -> vec3f {
    if all(masks <= vec4f(0)) { return vec3f(0); }
    var through = vec3f(0);
    for (var i = 0u; i < 2u; i++) {
        let beam = beams[i];
        if all(beam.receive <= vec3f(0)) || any(beam.uvz < vec3f(0)) ||
           any(beam.uvz > vec3f(1)) { continue; }
        let d = ugi_beam_depth(layer,fibre,lin,beam,i);
        if d.x < 0.0 { continue; }
        through += beam.receive*(1.0-0.88*d.y)*ugi_thin_wall(d.x,masks,cartilage,sigma_t);
    }
    return through;
}
