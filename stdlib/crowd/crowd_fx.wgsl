// SPDX-License-Identifier: Apache-2.0
// Additive crowd effects, drawn after the scene's fog: one halo per visible
// torch and one velocity-stretched streak per live spark. Neither attaches
// depth. Both compare against CrowdDepth in the fragment.
{{ROWS}}
{{FIELD}}

const AGENTS: u32 = {{AGENTS}}u;
const SPARKS: u32 = {{SPARKS}}u;

struct CrowdArgs { verts: u32, count: u32, first_vertex: u32, base_vertex: i32, first_slot: u32 }
@group(1) @binding(0) var<storage, read> AgentsB: array<AgentRow>;
@group(1) @binding(1) var<storage, read> CrowdDrawArgs: array<CrowdArgs>;
@group(1) @binding(2) var<storage, read> CrowdVisible: array<u32>;
@group(1) @binding(3) var<storage, read> SparkEmitQueue: array<SparkRow>;
@group(1) @binding(4) var<storage, read> CrowdCounters: array<u32>;
@group(1) @binding(5) var CrowdDepth: texture_depth_2d;

// Forward distance of the opaque surface under a pixel.
fn crowd_scene_z(px: vec2f) -> f32 {
    let d = textureLoad(CrowdDepth, vec2i(px), 0);
    return CROWD_NEAR * CROWD_FAR / (CROWD_FAR - d * (CROWD_FAR - CROWD_NEAR));
}

struct FxVary {
    @builtin(position) clip: vec4f,
    @location(0) uv: vec2f,
    @location(1) @interpolate(flat) color_z: vec4f,
}
fn fx_no_vertex() -> FxVary { return FxVary(vec4f(2, 2, 2, 1), vec2f(0), vec4f(0)); }
const FX_QUAD = array(vec2f(-1, -1), vec2f(1, -1), vec2f(-1, 1), vec2f(-1, 1), vec2f(1, -1), vec2f(1, 1));

@vertex fn glow_vs(@builtin(vertex_index) vi: u32) -> FxVary {
    let args = CrowdDrawArgs[4];
    let k = vi / 6u;
    if k >= min(args.count, CROWD_GLOW_CAP) { return fx_no_vertex(); }
    let a = AgentsB[CrowdVisible[args.first_slot + k]];
    let V = crowd_view();
    let at = a.pos_yaw.xyz + crowd_rot_y(CROWD_TORCH_AT, a.pos_yaw.w);
    let clip = crowd_clip(V, at);
    if clip.w < V.near { return fx_no_vertex(); }
    // Crisp flickering torch ember core + subtle atmospheric mist halo (never giant blurred orbs).
    let radius = max(0.22 + 0.0045 * clip.w, 1.5 * crowd_pixel_m(V, clip.w));
    let seed = crowd_unit(a.sf.x);
    let flicker = 0.72 + 0.28 * sin(17.0 * crowd_time() + 40.0 * seed);
    let spread = 1.0 / sqrt(1.0 + 0.0018 * clip.w * clip.w);
    let corner = FX_QUAD[vi % 6u];
    let ndc = clip.xy / clip.w + corner * radius / (clip.w * V.tan_y * vec2f(V.aspect, 1.0));
    return FxVary(vec4f(ndc, 0.5, 1.0), corner,
        vec4f(vec3f(5.5, 1.9, 0.32) * flicker * spread * crowd_haze(V, at), clip.w));
}

@fragment fn glow_fs(v: FxVary) -> @location(0) vec4f {
    let r2 = dot(v.uv, v.uv);
    if r2 >= 1.0 { discard; }
    let seen = smoothstep(-0.6, 0.6, crowd_scene_z(v.clip.xy) - v.color_z.w + 0.6);
    let core = exp(-18.0 * r2) + 0.22 * exp(-4.8 * r2);
    return vec4f(v.color_z.rgb * core * (1.0 - r2) * seen, 0.0);
}

@vertex fn spark_vs(@builtin(vertex_index) vi: u32) -> FxVary {
    let k = vi / 6u;
    if k >= min(CrowdCounters[0], SPARKS) { return fx_no_vertex(); }
    let s = SparkEmitQueue[k];
    let heat = s.vel_heat.w;
    if heat <= 0.0 { return fx_no_vertex(); }
    let V = crowd_view();
    let head = crowd_clip(V, s.pos_age.xyz);
    let tail = crowd_clip(V, s.pos_age.xyz - s.vel_heat.xyz * 0.028);
    if head.w < V.near || tail.w < V.near { return fx_no_vertex(); }
    let size = vec2f(frame.size.xy);
    let a = head.xy / head.w * size;
    let b = tail.xy / tail.w * size;
    let along = normalize(a - b + vec2f(1e-3, 0));
    let across = vec2f(-along.y, along.x);
    // Half-width in NDC-pixels: 12 mm, at least 0.9 pixel.
    let width = 2.0 * max(0.012 / crowd_pixel_m(V, head.w), 0.9);
    let corner = FX_QUAD[vi % 6u];
    let at = mix(b - along * width, a + along * width, corner.x * 0.5 + 0.5) + across * width * corner.y;
    // White-yellow at birth through orange to dull red.
    let color = mix(vec3f(0.6, 0.10, 0.02), mix(vec3f(1.0, 0.45, 0.10), vec3f(1.0, 0.85, 0.55), saturate(2.0 * heat - 1.0)), saturate(2.0 * heat));
    return FxVary(vec4f(at / size, 0.5, 1.0), corner, vec4f(color * 60.0 * heat * crowd_haze(V, s.pos_age.xyz), head.w));
}

@fragment fn spark_fs(v: FxVary) -> @location(0) vec4f {
    if crowd_scene_z(v.clip.xy) < v.color_z.w - 0.05 { discard; }
    return vec4f(v.color_z.rgb * (1.0 - v.uv.y * v.uv.y) * (1.0 - 0.5 * abs(v.uv.x)), 0.0);
}
