// Packs the live GolemBlocks (65 posed obsidian slabs) + GolemMeta (head, eyes,
// COM, lava signals) into generic stdlib/debug WirePrim + WireCamera tables.
// Zero Python rig mirror — directly visualizes the real WGSL pose!

struct PosedBlock {
  center_radius: vec4f,
  info: vec4f,
  planes: array<vec4f, 11>,
}

struct PosedMeta {
  head_pos_jaw: vec4f,
  head_q_inv: vec4f,
  brow_ember: vec4f,
  eye_l: vec4f,
  eye_r: vec4f,
  com_yaw: vec4f,
  groups: array<vec4f, 8>,
  audit0: vec4f,
  lava_sig: vec4f,
  volcano_sig: vec4f,
}

struct WirePrim {
  kind_r: vec4f,
  a: vec4f,
  b: vec4f,
  color: vec4f,
}

struct WireCamera {
  eye_fov: vec4f,
  target_grid: vec4f,
  grid_meta: vec4f,
}

@group(1) @binding(0) var<storage, read> GolemBlocks: array<PosedBlock>;
@group(1) @binding(1) var<storage, read> GolemMeta: array<PosedMeta>;
@group(1) @binding(2) var<storage, read_write> WirePrims: array<WirePrim>;
@group(1) @binding(3) var<storage, read_write> WireCams: array<WireCamera>;

@compute @workgroup_size(1)
fn emit_wireframe() {
  let gm = GolemMeta[0];
  let com = gm.com_yaw.xyz;
  let head = gm.head_pos_jaw.xyz;
  let rumble = gm.lava_sig.x;
  let peak = gm.lava_sig.y;
  let glow = max(rumble, peak);

  var n = 0u;
  // 65 posed obsidian body rocks -> dark solid envelopes with crisp slate-cyan rims.
  for (var i = 0u; i < 65u; i = i + 1u) {
    let blk = GolemBlocks[i];
    if blk.center_radius.w > 0.01 {
      WirePrims[n] = WirePrim(
        vec4f(0.0, blk.center_radius.w * 0.88, 0.24, -1.0),
        vec4f(blk.center_radius.xyz, 0.0),
        vec4f(0.0),
        vec4f(0.28, 0.36, 0.46, 1.0),
      );
      n = n + 1u;
    }
  }
  // Head envelope sphere.
  WirePrims[n] = WirePrim(vec4f(0.0, 0.56, 0.28, -1.0), vec4f(head, 0.0), vec4f(0.0), vec4f(0.45, 0.58, 0.72, 1.0));
  n = n + 1u;
  // Spine line (COM -> Head).
  WirePrims[n] = WirePrim(vec4f(1.0, 0.045, 0.0, -1.0), vec4f(com, 0.0), vec4f(head, 0.0), vec4f(0.28, 0.86, 0.98, 1.0));
  n = n + 1u;
  // Ground contact / impact ring under COM.
  let ring_col = mix(vec3f(0.25, 0.78, 0.52), vec3f(1.0, 0.48, 0.14), gm.lava_sig.z);
  WirePrims[n] = WirePrim(vec4f(2.0, 1.15, 0.055, -1.0), vec4f(com.x, 0.02, com.z, 0.0), vec4f(0.0), vec4f(ring_col, 0.90));
  n = n + 1u;
  // Eyes (strictly gated to glow > 0.02; cold slate at rest, blazing amber->crimson on roar).
  let eye_kind = select(0.0, 4.0, glow > 0.02);
  let eye_col = mix(vec3f(0.20, 0.24, 0.30), mix(vec3f(1.0, 0.52, 0.08), vec3f(1.0, 0.14, 0.04), peak), glow);
  WirePrims[n] = WirePrim(vec4f(eye_kind, 0.095, 0.35, -1.0), vec4f(gm.eye_l.xyz, 0.0), vec4f(0.0), vec4f(eye_col, 1.0));
  n = n + 1u;
  WirePrims[n] = WirePrim(vec4f(eye_kind, 0.095, 0.35, -1.0), vec4f(gm.eye_r.xyz, 0.0), vec4f(0.0), vec4f(eye_col, 1.0));
  n = n + 1u;

  let yaw = {{CAM_YAW}}();
  let dist = {{CAM_DIST}}();
  let eye = vec3f(com.x + dist * sin(yaw), 2.15, com.z + dist * cos(yaw));
  let tgt = vec3f(com.x, max(1.15, com.y + 0.35), com.z);
  WireCams[0] = WireCamera(
    vec4f(eye, 0.58),
    vec4f(tgt, 0.0),
    vec4f(1.0, 1.0, f32(n), 1.5),
  );
}
