
// Keep the hit until eval_bsdf supplies directions. Each kind owns its lobe layout.
struct LoftWorldMaterial { l0_0: loft_type_Hit }

fn loft_material(world: u32, hit: loft_type_Hit) -> LoftWorldMaterial {
  var h = hit;
  if world >= bitcast<u32>(world_word(world_descriptor_base())) { h.t = -1.0; }
  return LoftWorldMaterial(h);
}

fn loft_eval_material(material: LoftWorldMaterial, n: vec3f, wo: vec3f, wi: vec3f) -> vec3f {
  let h = material.l0_0;
  if h.t < 0.0 { return vec3f(0.0); }
  let at = world_at(LoftLeafRef(h.kind_id, h.row_id));
  switch h.kind_id { {{EVAL}} default: { return vec3f(0.0); } }
}
