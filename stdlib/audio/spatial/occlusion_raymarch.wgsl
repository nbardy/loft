// 120/60 Hz Fresnel-Zone SDF Terrain Occlusion & 8-Tap SDF-Raycast Canyon
// Early-Reflection Solver (pure WGSL FramePass, 0 LOC in crates/).
// Evaluates the scene's REAL rendered SDF (caldera_scene_air, stormwall_breach_air,
// monolith_head_air) via Loft's structured template hole injection.

{{BUS_ROWS}}
{{SPATIAL_ROWS}}
{{SCENE_DEPS}}
{{SCENE_AIR}}

@group(1) @binding(0) var<storage, read> AudioEvents: array<AudioEvent>;
@group(1) @binding(1) var<storage, read> CameraTrack: array<CameraTrackRow>;
@group(1) @binding(2) var<storage, read> AudioBusMeta: array<u32>;
@group(2) @binding(0) var<storage, read_write> OcclusionOut: array<OcclusionRow>;
@group(2) @binding(1) var<storage, read_write> EarlyReflTaps: array<EarlyReflRow>;

const OCC_TAPS: u32 = 16u;
const OCC_LAMBDA_1KHZ: f32 = 0.343; // 343 m/s / 1000 Hz
const ER_MARCH_STEPS: u32 = 64u;
const ER_MAX_DIST: f32 = 180.0;

fn er_ray_dir(idx: u32) -> vec3f {
    switch idx {
        case 0u: { return normalize(vec3f(-1.0, 0.18, 0.0)); }
        case 1u: { return normalize(vec3f( 1.0, 0.18, 0.0)); }
        case 2u: { return normalize(vec3f( 0.0, 0.22, -1.0)); }
        case 3u: { return normalize(vec3f( 0.0, 0.22,  1.0)); }
        case 4u: { return normalize(vec3f(-0.707, 0.35, -0.707)); }
        case 5u: { return normalize(vec3f( 0.707, 0.35, -0.707)); }
        case 6u: { return normalize(vec3f(-0.707, 0.35,  0.707)); }
        default: { return normalize(vec3f( 0.707, 0.35,  0.707)); }
    }
}

fn solve_fresnel_occlusion(src: vec3f, dst: vec3f, t_sec: f32, flags: u32) -> vec4f {
    let delta = dst - src;
    let dist = length(delta);
    if dist < 0.05 {
        return vec4f(0.0, 18000.0, 1.0, dist);
    }
    var nu_max = -4.0;
    var block_acc = 0.0;
    for (var k = 0u; k < OCC_TAPS; k += 1u) {
        let u = (f32(k) + 0.5) / f32(OCC_TAPS);
        let s = u * dist;
        let p = mix(src, dst, u);
        // scene_solid_sdf > 0 in open air, <= 0 inside solid rock/wall.
        let clearance = scene_solid_sdf(p, t_sec);
        let r_fresnel = max(sqrt(OCC_LAMBDA_1KHZ * s * (dist - s) / dist), 0.12);
        let nu = -clearance / r_fresnel;
        nu_max = max(nu_max, nu);
        block_acc += smoothstep(-0.45, 0.95, nu);
    }
    let block_frac = block_acc / f32(OCC_TAPS);
    var occ = clamp(0.65 * smoothstep(-0.35, 1.35, nu_max) + 0.35 * block_frac, 0.0, 1.0);
    // Optional occluded hint flag (bit 2) nudges submerged/pit sources gently without overriding open LOS.
    if (flags & 4u) != 0u {
        occ = max(occ, 0.25);
    }
    let fc_occ = mix(18000.0, 280.0, pow(occ, 0.75));
    let g_occ = 1.0 / (1.0 + 1.8 * occ);
    return vec4f(occ, fc_occ, g_occ, dist);
}

fn solve_canyon_er_tap(eye: vec3f, rd: vec3f, t_sec: f32, c_mps: f32) -> EarlyReflRow {
    var s = 0.35;
    var hit = false;
    var hit_p = eye;
    for (var step = 0u; step < ER_MARCH_STEPS; step += 1u) {
        let p = eye + rd * s;
        let d = scene_solid_sdf(p, t_sec);
        if d < 0.08 + 0.002 * s {
            hit = true;
            hit_p = p;
            break;
        }
        s += max(d * 0.75, 0.15);
        if s > ER_MAX_DIST {
            break;
        }
    }
    if !hit {
        return EarlyReflRow(vec4f(rd, 0.0), vec4f(0.0, 0.0, ER_MAX_DIST, 0.0));
    }
    let hardness = clamp(scene_air(hit_p, t_sec, 1.0).y, 0.0, 1.0);
    let delay_s = (2.0 * s) / max(c_mps, 100.0);
    let gain = mix(0.28, 0.68, hardness) / (1.0 + 0.12 * s);
    return EarlyReflRow(vec4f(rd, delay_s), vec4f(gain, hardness, s, 1.0));
}

@compute @workgroup_size(64)
fn solve_occlusion_and_er(@builtin(global_invocation_id) gid: vec3u) {
    let slot = gid.x;
    if slot >= SPATIAL_MAX_VOICES {
        return;
    }
    let meta_len = arrayLength(&AudioBusMeta);
    let write_cursor = select(0u, AudioBusMeta[0], meta_len > 0u);
    let frame_start = select(0u, AudioBusMeta[2], meta_len > 2u);
    let cur_tick = select(0u, AudioBusMeta[7], meta_len > 7u);
    let cam_cap = arrayLength(&CameraTrack);
    let cam_idx = min(cur_tick, max(cam_cap, 1u) - 1u);
    let cam = CameraTrack[cam_idx];
    let eye = cam.eye_time.xyz;
    let t_sec = cam.eye_time.w;
    let c_mps = select(343.0, cam.vel_c.w, cam.vel_c.w > 100.0);

    // First 8 lanes also trace the 8 SDF-raycast canyon early-reflection taps.
    if slot < SPATIAL_ER_TAPS && slot < arrayLength(&EarlyReflTaps) {
        EarlyReflTaps[slot] = solve_canyon_er_tap(eye, er_ray_dir(slot), t_sec, c_mps);
    }

    let ev_cap = arrayLength(&AudioEvents);
    let raw_count = select(write_cursor + ev_cap - frame_start, write_cursor - frame_start, write_cursor >= frame_start);
    let frame_count = select(0u, min(raw_count, SPATIAL_MAX_VOICES), ev_cap > 0u);
    if slot >= frame_count || slot >= arrayLength(&OcclusionOut) || ev_cap == 0u {
        if slot < arrayLength(&OcclusionOut) {
            OcclusionOut[slot] = OcclusionRow(vec4f(0.0, 18000.0, 1.0, 0.0), vec4u(0u, 0u, 0u, cur_tick));
        }
        return;
    }

    let ev_idx = (frame_start + slot) % ev_cap;
    let ev = AudioEvents[ev_idx];
    let flags = (ev.meta_u.y >> 16u) & 0xffu;
    let occ_vec = solve_fresnel_occlusion(ev.pos_time.xyz, eye, t_sec, flags);
    OcclusionOut[slot] = OcclusionRow(occ_vec, vec4u(ev.meta_u.x, ev.meta_u.y, 1u, cur_tick));
}
