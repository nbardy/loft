// SPDX-License-Identifier: Apache-2.0
// A 12-node XPBD ragdoll, one compute thread per body. A posed body wakes
// at its scheduled cue, on a blade strike, or on an approaching surface in
// swept mode. The animated velocity carries through to the eleven bones,
// thirteen joint limits and frictional contacts. See stdlib/physics/xpbd.loft.
//
// Nodes: 0 pelvis, 1 chest, 2 head, 3 left elbow, 4 left hand, 5 right elbow,
// 6 right (sword) hand, 7 left knee, 8 left foot, 9 right knee, 10 right foot,
// 11 sword tip. Bone 10 is the sword, so a blade is nodes 6..11 of any body.
//
// Joint limits are distance ranges between nodes two bones apart: an elbow
// that may bend from 30 to 175 degrees keeps hand and chest between the two
// distances the law of cosines gives. Twist about a bone is not constrained.
//
// This is state: bodies persist between frames. The first frame, or a frame
// more than 0.25 s from the last or before it, restarts each body from its
// pose, and a body whose wake time has already passed falls from there.
{{SHARED_A}}
{{SHARED_B}}

const RAG_NODES: u32 = 12u;
const RAG_BONES: u32 = 11u;
const RAG_LIMITS: u32 = 13u;
const RAG_BONE_A = array<u32, 11>(0u, 1u, 1u, 3u, 1u, 5u, 0u, 7u, 0u, 9u, 6u);
const RAG_BONE_B = array<u32, 11>(1u, 2u, 3u, 4u, 5u, 6u, 7u, 8u, 9u, 10u, 11u);
const RAG_BONE_R = array<f32, 11>(0.14, 0.09, 0.06, 0.05, 0.06, 0.05, 0.08, 0.06, 0.08, 0.06, 0.02);
// The standing pose in body space: feet at the origin, +Y up, +Z ahead.
const RAG_STAND = array<vec3f, 12>(
    vec3f(0.0, 0.95, 0.0), vec3f(0.0, 1.45, 0.0), vec3f(0.0, 1.74, 0.02),
    vec3f(-0.30, 1.18, 0.05), vec3f(-0.34, 0.92, 0.20), vec3f(0.30, 1.18, 0.05), vec3f(0.34, 0.95, 0.22),
    vec3f(-0.12, 0.50, 0.04), vec3f(-0.13, 0.06, 0.0), vec3f(0.12, 0.50, 0.04), vec3f(0.13, 0.06, 0.0),
    vec3f(0.40, 1.78, 0.62));
// Kilograms: pelvis, chest, head, elbows and hands, knees and feet, sword tip.
const RAG_MASS = array<f32, 12>(12.0, 16.0, 5.0, 3.0, 1.5, 3.0, 1.5, 5.0, 2.5, 5.0, 2.5, 1.2);
const RAG_RADIUS = array<f32, 12>(0.14, 0.15, 0.11, 0.06, 0.05, 0.06, 0.05, 0.08, 0.07, 0.08, 0.07, 0.02);
// Joint ranges in metres between nodes a and b.
const RAG_LIMIT_A = array<u32, 13>(2u, 4u, 6u, 8u, 10u, 7u, 3u, 7u, 9u, 11u, 8u, 3u, 5u);
const RAG_LIMIT_B = array<u32, 13>(0u, 1u, 1u, 0u, 0u, 9u, 5u, 1u, 1u, 5u, 10u, 0u, 0u);
const RAG_LIMIT_LO = array<f32, 13>(0.66, 0.0, 0.0, 0.0, 0.0, 0.14, 0.30, 0.45, 0.45, 0.80, 0.12, 0.25, 0.25);
const RAG_LIMIT_HI = array<f32, 13>(0.80, 9.0, 9.0, 9.0, 9.0, 0.60, 0.80, 0.96, 0.96, 1.25, 1.10, 0.90, 0.90);

// What the scene scripts for body r: where it stands, when it goes limp, and
// the velocity change (m/s) given to node `struck` at that moment.
struct RagdollSpawn { root: vec3f, yaw: f32, wake: f32, impulse: vec3f, struck: u32, tint: vec3f }
// World position of a node of the standing pose.
fn ragdoll_stand(spawn: RagdollSpawn, node: u32) -> vec3f {
    var stand = RAG_STAND;
    let p = stand[node];
    let s = sin(spawn.yaw);
    let c = cos(spawn.yaw);
    return spawn.root + vec3f(c * p.x + s * p.z, p.y, c * p.z - s * p.x);
}

{{BODY}}

const BODIES: u32 = {{BODIES}}u;
const COLLIDERS: u32 = {{COLLIDERS}}u;
const RAG_SWEPT = {{SWEPT}}u == 1u;
const RAG_STRIDE = select(1u, 2u, RAG_SWEPT);
const_assert COLLIDERS % RAG_STRIDE == 0u;
// Position and inverse mass, velocity and radius.
struct RagdollNode { pos_w: vec4f, vel_r: vec4f }
struct RagdollCollider { a: vec4f, b: vec4f }
struct RagdollContact { pos_time: vec4f, vel_imp: vec4f, aux: vec4f, tag: vec4f }
@group(1) @binding(0) var<storage, read_write> RagdollNodes: array<RagdollNode>;
@group(1) @binding(1) var<storage, read_write> RagdollNext: array<RagdollNode>;
// x: time stamp + 1, y: 1 once awake.
@group(1) @binding(2) var<storage, read_write> RagdollState: array<vec4f>;
@group(1) @binding(3) var<storage, read> RagdollColliders: array<RagdollCollider>;
// Additive per-body audio contact capture (2 slots/body: [0]=blade blow, [1]=hardest bone impact).
@group(1) @binding(4) var<storage, read_write> RagdollContacts: array<RagdollContact>;

// At the start of the substep the limb is still moving. Projecting
// against the end-of-frame pose eight times would turn a frame's motion
// into one substep's velocity. Sample the same path for waking and solving.
fn ragdoll_collider(c: u32, u: f32) -> RagdollCollider {
    let a = RagdollColliders[c];
    if !RAG_SWEPT { return a; }
    let b = RagdollColliders[c + 1u];
    return RagdollCollider(mix(a.a, b.a, u), mix(a.b, b.b, u));
}

fn ragdoll_surface_velocity(c: u32, pose: RagdollCollider, point: vec3f, normal: vec3f, dt: f32) -> vec3f {
    if !RAG_SWEPT { return vec3f(0); }
    let ab = pose.b.xyz - pose.a.xyz;
    let along = saturate(dot(point - pose.a.xyz, ab) / max(dot(ab, ab), 1e-12));
    let a = RagdollColliders[c];
    let b = RagdollColliders[c + 1u];
    let travel = mix(b.a - a.a, b.b - a.b, along);
    return (travel.xyz + normal * travel.w) / dt;
}

@compute @workgroup_size(1) fn ragdoll_step(@builtin(global_invocation_id) gid: vec3u) {
    let r = gid.x;
    if r >= BODIES { return; }
    let t = ragdoll_time();
    let spawn = ragdoll_spawn(r, t);
    let stamp = RagdollState[r];
    let last = stamp.x - 1.0;
    let restart = stamp.x <= 0.0 || abs(t - last) > 0.25 || t < last - 1e-4;
    var awake = stamp.y > 0.5 && !restart;
    let frame_dt = select(clamp(t - last, 0.0, 0.05), 0.0, restart);

    var bone_a = RAG_BONE_A; var bone_b = RAG_BONE_B;
    var limit_a = RAG_LIMIT_A; var limit_b = RAG_LIMIT_B; var limit_lo = RAG_LIMIT_LO; var limit_hi = RAG_LIMIT_HI;
    var stand = RAG_STAND; var mass = RAG_MASS; var radius = RAG_RADIUS;
    // Elbows bend from 30 to 175 degrees and knees from 40 to 178: the ranges of
    // hand to chest and foot to pelvis follow from the two bone lengths.
    let arm = {{BEND}}(distance(stand[1], stand[3]), distance(stand[3], stand[4]), 0.52, 3.05);
    let leg = {{BEND}}(distance(stand[0], stand[7]), distance(stand[7], stand[8]), 0.70, 3.11);
    limit_lo[1] = arm.x; limit_hi[1] = arm.y; limit_lo[2] = arm.x; limit_hi[2] = arm.y;
    limit_lo[3] = leg.x; limit_hi[3] = leg.y; limit_lo[4] = leg.x; limit_hi[4] = leg.y;

    var x: array<vec3f, 12>;
    var v: array<vec3f, 12>;
    var w: array<f32, 12>;
    for (var n = 0u; n < RAG_NODES; n++) {
        w[n] = 1.0 / mass[n];
        if awake {
            x[n] = RagdollNodes[r * RAG_NODES + n].pos_w.xyz;
            v[n] = RagdollNodes[r * RAG_NODES + n].vel_r.xyz;
        } else {
            x[n] = ragdoll_pose(r, n, t);
            v[n] = (x[n] - ragdoll_pose(r, n, t - 0.0166667)) * 60.0;
        }
    }
    var blade_best = RagdollContact(vec4f(0.0), vec4f(0.0), vec4f(0.0), vec4f(0.0));
    var bone_best = RagdollContact(vec4f(0.0), vec4f(0.0), vec4f(0.0), vec4f(0.0));
    if !awake && t >= spawn.wake {
        awake = true;
        v[spawn.struck] += spawn.impulse;
        let wake_imp = length(spawn.impulse);
        if wake_imp > 0.5 && frame_dt > 0.0 {
            blade_best = RagdollContact(vec4f(x[spawn.struck], t), vec4f(spawn.impulse, wake_imp),
                vec4f(0.7, 1.0, 1.0, mass[spawn.struck]), vec4f(5.0, 5.0, f32(r), f32(spawn.struck)));
        }
    }

    // Blades. Every body's sword is its nodes 6..11 as they stood at the start
    // of the frame. A blade that meets one of my nodes knocks it, and can wake
    // me. My own blade recoils from whatever it meets.
    if frame_dt > 0.0 {
        for (var o = 0u; o < BODIES; o++) {
            if o == r { continue; }
            let hilt = RagdollNodes[o * RAG_NODES + 6u];
            let point = RagdollNodes[o * RAG_NODES + 11u];
            // A fast tip crosses a chest in under a frame, so the blade is tested at
            // eight instants across the frame and the hardest contact counts.
            for (var n = 0u; n < RAG_NODES - 1u; n++) {
                var hardest = vec3f(0);
                var hardest_q = 0;
                for (var q = 0; q < 8; q++) {
                    let back = frame_dt * f32(q) / 8.0;
                    let hit = {{BLADE}}(x[n], v[n], radius[n], hilt.pos_w.xyz - hilt.vel_r.xyz * back,
                                        point.pos_w.xyz - point.vel_r.xyz * back, hilt.vel_r.xyz, point.vel_r.xyz, 0.3);
                    if hit.w > 0.0 && dot(hit.xyz, hit.xyz) > dot(hardest, hardest) { hardest = hit.xyz; hardest_q = q; }
                }
                if dot(hardest, hardest) > 0.0 && (awake || length(hardest) > 2.0) {
                    let was_awake = awake;
                    awake = true;
                    v[n] += hardest;
                    let hit_mps = length(hardest);
                    if hit_mps > blade_best.vel_imp.w {
                        let hit_t = max(t - frame_dt * f32(hardest_q) / 8.0, 0.0);
                        blade_best = RagdollContact(vec4f(x[n], hit_t), vec4f(hardest, hit_mps),
                            vec4f(0.7, 0.85, select(0.0, 1.0, !was_awake), mass[n]), vec4f(5.0, 5.0, f32(r), f32(n)));
                    }
                }
            }
            for (var n = 0u; n < RAG_NODES - 1u; n++) {
                let theirs = RagdollNodes[o * RAG_NODES + n];
                var hardest = vec3f(0);
                for (var q = 0; q < 8; q++) {
                    let back = frame_dt * f32(q) / 8.0;
                    let hit = {{BLADE}}(theirs.pos_w.xyz, theirs.vel_r.xyz, theirs.vel_r.w, x[6] - v[6] * back, x[11] - v[11] * back, v[6], v[11], 0.3);
                    if hit.w > 0.0 && dot(hit.xyz, hit.xyz) > dot(hardest, hardest) { hardest = hit.xyz; }
                }
                if awake { v[6] -= 0.5 * hardest; v[11] -= 0.5 * hardest; }
            }
        }
    }

    if (awake || RAG_SWEPT) && frame_dt > 0.0 {
        // A moving surface needs the same contact cadence across film rates.
        // 24, 30 and 60 Hz use 10, 8 and 4 steps of 1/240 s respectively.
        let steps = select(8, max(1, i32(round(frame_dt * 240.0))), RAG_SWEPT);
        let h = frame_dt / f32(steps);
        for (var sub = 0; sub < steps; sub++) {
            let u = (f32(sub) + 1.0) / f32(steps);
            let sub_t = max(t - frame_dt + (f32(sub) + 1.0) * h, 0.0);
            if !awake {
                // Until first contact x is the posed end of the frame.
                // Rewind only the part of the frame physics will replace.
                let back = (1.0 - u) * frame_dt;
                var strike = vec4f(0);
                var node = 0u;
                for (var c = 0u; c < COLLIDERS; c += RAG_STRIDE) {
                    let k = ragdoll_collider(c, u);
                    if k.a.w <= 0.0 && k.b.w <= 0.0 { continue; }
                    // Include the held weapon. If it enters before its owner
                    // wakes, the first projection launches the tip by depth/h.
                    for (var n = 0u; n < RAG_NODES; n++) {
                        let p = x[n] - back * v[n];
                        let hit = {{CAPSULE_HIT}}(p, k.a.xyz, k.a.w, k.b.xyz, k.b.w);
                        if hit.w >= radius[n] { continue; }
                        let speed = ragdoll_surface_velocity(c, k, p, hit.xyz, frame_dt);
                        let closing = dot(speed - v[n], hit.xyz);
                        if closing > strike.w { strike = vec4f(hit.xyz, closing); node = n; }
                    }
                }
                if strike.w <= 0.0 { continue; }
                awake = true;
                let contact = x[node] - back * v[node];
                for (var n = 0u; n < RAG_NODES; n++) { x[n] -= (back + h) * v[n]; }
                let change = strike.xyz * strike.w;
                v[node] += change;
                bone_best = RagdollContact(vec4f(contact, sub_t), vec4f(change, mass[node] * strike.w),
                    vec4f(radius[node], 0.0, mass[node], f32(node)), vec4f(6.0, select(5.0, 4.0, node == 11u), f32(r), f32(node)));
            }
            var before: array<vec3f, 12>;
            for (var n = 0u; n < RAG_NODES; n++) {
                before[n] = x[n];
                v[n].y -= 9.81 * h;
                x[n] += v[n] * h;
            }
            // Opposing contacts in a sweep have to propagate back along
            // the bones before the next substep. Keep posed falls unchanged.
            let iterations = select(4, 8, RAG_SWEPT);
            for (var pass_i = 0; pass_i < iterations; pass_i++) {
                for (var b = 0u; b < RAG_BONES; b++) {
                    let i = bone_a[b]; let j = bone_b[b];
                    let d = {{DISTANCE}}(x[i], x[j], w[i], w[j], distance(stand[i], stand[j]), 0.0);
                    x[i] += d * w[i]; x[j] -= d * w[j];
                }
                for (var l = 0u; l < RAG_LIMITS; l++) {
                    let i = limit_a[l]; let j = limit_b[l];
                    let span = distance(x[i], x[j]);
                    let allowed = clamp(span, limit_lo[l], limit_hi[l]);
                    if allowed != span {
                        let d = {{DISTANCE}}(x[i], x[j], w[i], w[j], allowed, 0.0);
                        x[i] += d * w[i]; x[j] -= d * w[j];
                    }
                }
                for (var n = 0u; n < RAG_NODES; n++) {
                    if x[n].y < radius[n] {
                        if pass_i == 0 && -v[n].y > 0.8 {
                            let imp_ns = mass[n] * (-v[n].y);
                            if imp_ns > bone_best.vel_imp.w {
                                let slip = length(vec2f(v[n].x, v[n].z));
                                let mat_f = select(9.0, 4.0, n == 11u);
                                bone_best = RagdollContact(vec4f(x[n], sub_t), vec4f(v[n], imp_ns),
                                    vec4f(radius[n], slip, mass[n], f32(n)), vec4f(6.0, mat_f, f32(r), f32(n)));
                            }
                        }
                        x[n].y = radius[n];
                        before[n] = {{FRICTION}}(x[n], before[n], vec3f(0, 1, 0), 0.6);
                    }
                    for (var c = 0u; c < COLLIDERS; c += RAG_STRIDE) {
                        let collider = ragdoll_collider(c, u);
                        if collider.a.w <= 0.0 && collider.b.w <= 0.0 { continue; }
                        let hit = {{CAPSULE_HIT}}(x[n], collider.a.xyz, collider.a.w, collider.b.xyz, collider.b.w);
                        if hit.w < radius[n] {
                            let velocity = ragdoll_surface_velocity(c, collider, x[n], hit.xyz, frame_dt);
                            if pass_i == 0 {
                                let vn = -dot(v[n] - velocity, hit.xyz);
                                if vn > 0.8 {
                                    let imp_ns = mass[n] * vn;
                                    if imp_ns > bone_best.vel_imp.w {
                                        let slip = length(v[n] - velocity + hit.xyz * vn);
                                        let mat_f = select(5.0, 4.0, n == 11u);
                                        bone_best = RagdollContact(vec4f(x[n], sub_t), vec4f(v[n], imp_ns),
                                            vec4f(radius[n], slip, mass[n], f32(n)), vec4f(6.0, mat_f, f32(r), f32(n)));
                                    }
                                }
                            }
                            var pushed = {{PUSH_OUT}}(x[n], hit, radius[n]);
                            if RAG_SWEPT && pushed.y < radius[n] && hit.y < 0.0 {
                                // Restore floor height along the capsule tangent.
                                // For horizontal normal t, slide * dot(t,t) + dy * normal.y = 0.
                                // Bound the correction when the two planes are nearly parallel.
                                let lateral = hit.xz;
                                let slide = (radius[n] - pushed.y) * (-hit.y) / max(dot(lateral, lateral), 0.25);
                                pushed = vec3f(pushed.x + slide * lateral.x, radius[n], pushed.z + slide * lateral.y);
                            }
                            x[n] = pushed;
                            // Friction acts on slip relative to the translating surface.
                            let shift = h * velocity;
                            before[n] = {{FRICTION}}(x[n], before[n] + shift, hit.xyz, 0.5) - shift;
                        }
                    }
                }
            }
            for (var n = 0u; n < RAG_NODES; n++) { v[n] = (x[n] - before[n]) / h * 0.998; }
            if RAG_SWEPT {
                // Damp relative motion across the joints before
                // projecting out the remaining motion along each bone.
                for (var l = 0u; l < RAG_LIMITS; l++) {
                    let i = limit_a[l]; let j = limit_b[l];
                    let change = {{RESISTANCE}}(x[j] - x[i], v[j] - v[i], w[i] + w[j], h, 0.5 * (radius[i] + radius[j]));
                    v[i] += change * w[i]; v[j] -= change * w[j];
                }
                // Post-contact displacement can leave a knee moving along a
                // rigid bone. Cancel that relative velocity with equal and
                // opposite axial impulses. The second sweep couples neighbours.
                for (var it = 0; it < 2; it++) {
                    for (var b = 0u; b < RAG_BONES; b++) {
                        let i = bone_a[b]; let j = bone_b[b];
                        let axis = x[j] - x[i];
                        let denom = max(1e-12, dot(axis, axis) * (w[i] + w[j]));
                        let impulse = axis * (dot(v[j] - v[i], axis) / denom);
                        v[i] += impulse * w[i]; v[j] -= impulse * w[j];
                    }
                }
            }
        }
    }
    for (var n = 0u; n < RAG_NODES; n++) {
        RagdollNext[r * RAG_NODES + n] = RagdollNode(vec4f(x[n], w[n]), vec4f(v[n], radius[n]));
    }
    RagdollState[r] = vec4f(t + 1.0, f32(awake), spawn.wake, 0.0);
    if r * 2u + 1u < arrayLength(&RagdollContacts) {
        RagdollContacts[r * 2u] = blade_best;
        RagdollContacts[r * 2u + 1u] = bone_best;
    }
}

@compute @workgroup_size(64) fn ragdoll_commit(@builtin(global_invocation_id) gid: vec3u) {
    if gid.x < BODIES * RAG_NODES { RagdollNodes[gid.x] = RagdollNext[gid.x]; }
}
