// Dispatch ceil(instance_count / 64) once. Reset the indirect rows from the
// prototype ranges before dispatch. Bucket (proto_id * 3 + lod) owns a slice
// starting at first_instance, sized for every instance of that prototype.
// All three slices together need 3 * instance_count IDs across all prototypes.
// Draw with indirect-first-instance and index VisibleInstanceIds[instance_index].
struct CullUniformRow {
    planes: array<vec4f, 6>, // Normalized world planes, inside is dot(plane, [world,1]) >= 0.
    view_proj: mat4x4f,
    eye_focal: vec4f,       // World eye, then vertical focal length in pixels.
    hiz_size_mips: vec3u,   // Base dimensions and available levels. Zero levels disables occlusion.
    instance_count: u32,
    lod_px_thresholds: vec2f, // Descending LOD0, LOD1 pixel diameters (typically 48, 12).
    pad: vec2u,
}

struct MeshProto {
    lod0: vec2u, lod1: vec2u, lod2: vec2u, // first_index, index_count
    // MeshProtoGpu serializes the sphere at byte 24. Two float pairs keep its
    // four lanes contiguous without WGSL's 16-byte vec4 alignment gap.
    local_sphere: array<vec2f, 2>,
    base_vertex: u32, material_id: u32,
}

struct InstanceRow {
    model: mat4x4f, prev_model: mat4x4f,
    proto_id: u32, material_id: u32, flags: u32, pad: u32,
}

struct DrawIndexedIndirectArgs {
    index_count: u32, instance_count: atomic<u32>, first_index: u32,
    base_vertex: i32, first_instance: u32,
}

@group(1) @binding(0) var<storage, read> CullUniform: array<CullUniformRow>;
@group(1) @binding(1) var<storage, read> MeshProtos: array<MeshProto>;
@group(1) @binding(2) var<storage, read> Instances: array<InstanceRow>;
@group(1) @binding(3) var<storage, read_write> IndirectArgs: array<DrawIndexedIndirectArgs>;
@group(1) @binding(4) var<storage, read_write> VisibleInstanceIds: array<u32>;
@group(3) @binding(0) var HiZTex: texture_2d<f32>;

fn world_sphere(model: mat4x4f, sphere: vec4f) -> vec4f {
    let x = model[0].xyz;
    let y = model[1].xyz;
    let z = model[2].xyz;
    // Max column norm for rotation and nonuniform scale. With hierarchy-induced
    // shear, the largest absolute row sum of M^T M bounds its largest eigenvalue.
    let cross_terms = abs(vec3f(dot(x, y), dot(y, z), dot(z, x)));
    let norms = vec3f(dot(x,x), dot(y,y), dot(z,z)) + cross_terms + cross_terms.zxy;
    return vec4f((model * vec4f(sphere.xyz, 1.0)).xyz,
        sphere.w * sqrt(max(norms.x, max(norms.y, norms.z))));
}

// Hi-Z must bound the current occluders in view_proj (including jitter).
// Reuse a previous pyramid only while its depths remain conservative in this view.
fn occluded(c: CullUniformRow, clip: vec4f, radius: f32, min_w: f32, rows: mat4x4f) -> bool {
    let ndc = clip.xyz / clip.w;
    // For q in the sphere, q_i/q_w - c_i/c_w has numerator
    // dot(row_i - ndc_i * row_w, q-center) and denominator >= min_w.
    let span = radius / min_w * vec3f(length(rows[0].xyz - ndc.x * rows[3].xyz),
        length(rows[1].xyz - ndc.y * rows[3].xyz), length(rows[2].xyz - ndc.z * rows[3].xyz));
    let nearest = ndc.z - span.z;
    if nearest <= 0.0 { return false; }
    let uv = ndc.xy * vec2f(0.5, -0.5) + 0.5;
    let size = c.hiz_size_mips.xy;
    let lo = min(vec2u(clamp(uv - 0.5 * span.xy, vec2f(0), vec2f(1)) * vec2f(size)), size - 1u);
    let hi = min(vec2u(clamp(uv + 0.5 * span.xy, vec2f(0), vec2f(1)) * vec2f(size)), size - 1u);
    let extent = hi - lo + 1u;
    let level = min(u32(ceil(log2(f32(max(extent.x, extent.y))))), c.hiz_size_mips.z - 1u);
    // hiz.wgsl folds an odd trailing texel into the last parent. Normalizing
    // UV to the smaller mip instead would select the wrong cell near odd edges.
    let mip_end = textureDimensions(HiZTex, level) - 1u;
    let a = min(lo >> vec2u(level), mip_end);
    let b = min(hi >> vec2u(level), mip_end);
    if any(b - a > vec2u(1u)) { return false; } // A truncated chain could leave interior cells unread.
    let farthest = max(max(textureLoad(HiZTex, a, level).x, textureLoad(HiZTex, b, level).x),
        max(textureLoad(HiZTex, vec2u(a.x, b.y), level).x, textureLoad(HiZTex, vec2u(b.x, a.y), level).x));
    return nearest > farthest + 1e-5;
}

@compute @workgroup_size(64) fn frustum_lod(@builtin(global_invocation_id) id: vec3u) {
    let c = CullUniform[0];
    if id.x >= c.instance_count { return; }
    let inst = Instances[id.x];
    let proto = MeshProtos[inst.proto_id];
    let sphere = world_sphere(inst.model, vec4f(proto.local_sphere[0], proto.local_sphere[1]));
    for (var i = 0u; i < 6u; i++) {
        if dot(c.planes[i], vec4f(sphere.xyz, 1.0)) < -sphere.w { return; }
    }
    let rows = transpose(c.view_proj);
    let clip = c.view_proj * vec4f(sphere.xyz, 1.0);
    let min_w = clip.w - sphere.w * length(rows[3].xyz);
    var lod = 0u;
    if min_w > 1e-5 {
        if c.hiz_size_mips.z > 0u && occluded(c, clip, sphere.w, min_w, rows) { return; }
        let diameter = 2.0 * sphere.w * c.eye_focal.w / clip.w;
        lod = u32(diameter < c.lod_px_thresholds.x) + u32(diameter < c.lod_px_thresholds.y);
    }
    // Sparse prototype chains use the nearest finer available range.
    if lod == 2u && proto.lod2.y == 0u { lod = 1u; }
    if lod == 1u && proto.lod1.y == 0u { lod = 0u; }
    let bucket = 3u * inst.proto_id + lod;
    let slot = atomicAdd(&IndirectArgs[bucket].instance_count, 1u);
    VisibleInstanceIds[IndirectArgs[bucket].first_instance + slot] = id.x;
}

// Optional load-time preparation for packed indirect rows with zero bases.
// On a membership change, dispatch one group, save the result and copy it to
// IndirectArgs before each cull. This also resets all atomic counters per frame.
@compute @workgroup_size(1) fn prepare_indirect() {
    let buckets = arrayLength(&IndirectArgs);
    for (var b = 0u; b < buckets; b++) {
        IndirectArgs[b].first_instance = 0u;
        atomicStore(&IndirectArgs[b].instance_count, 0u);
    }
    for (var i = 0u; i < CullUniform[0].instance_count; i++) {
        IndirectArgs[3u * Instances[i].proto_id].first_instance += 1u;
    }
    var base = 0u;
    for (var b = 0u; b < buckets; b += 3u) {
        let population = IndirectArgs[b].first_instance;
        for (var lod = 0u; lod < 3u; lod++) {
            IndirectArgs[b + lod].first_instance = base;
            base += population;
        }
    }
}
