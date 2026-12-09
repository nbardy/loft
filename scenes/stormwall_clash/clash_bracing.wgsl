// SPDX-License-Identifier: Apache-2.0
// The soldiers round the pocket as the ragdolls' capsule colliders, so a body
// falls against the press instead of through it. Rows 0..11 of each side are
// ranks 0..2 of the files either side of the pocket and rank 3 behind it, read
// from AgentsB after clash_physics has published the melee. A fallen soldier
// is no longer a pillar: his row is left empty.
{{ROWS}}
{{FIELD}}

const COLLIDERS: u32 = 24u;
struct Collider { a: vec4f, b: vec4f }
@group(1) @binding(0) var<storage, read> AgentsB: array<AgentRow>;
@group(1) @binding(1) var<storage, read_write> RagdollColliders: array<Collider>;

@compute @workgroup_size(32) fn clash_bracing(@builtin(global_invocation_id) gid: vec3u) {
    let c = gid.x;
    if c >= COLLIDERS { return; }
    let k = c % 12u;
    var file = CS_POCKET_FILE + k - 6u;
    var rank = 3u;
    if k < 6u {
        file = select(CS_POCKET_FILE - 1u, CS_POCKET_FILE + CS_POCKET_W, k >= 3u);
        rank = k % 3u;
    }
    let a = AgentsB[(c / 12u) * CS_SIDE + rank * CS_FILES + file];
    let r = select(0.26, 0.0, a.sm.y == CROWD_FALLEN);
    RagdollColliders[c] = Collider(vec4f(a.pos_yaw.xyz + vec3f(0, 0.3, 0), r), vec4f(a.pos_yaw.xyz + vec3f(0, 1.55, 0), r));
}
