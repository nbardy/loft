
fn loft_light(world: u32, idx: u32, p: vec3f, rng: array<u32, 4>) -> loft_type_Lit {
  if world >= bitcast<u32>(world_word(world_descriptor_base())) || idx >= {{COUNT}} {
    return loft_type_Lit(vec3f(0.0, 1.0, 0.0), vec3f(0.0), 0.0, p, idx);
  }
  let sample = world_light(idx, p);
  var emitter = p + sample.wi * sample.t;
  if idx != 0u { emitter = world_lamp(idx).position.xyz; }
  // The supported emitters are deltas, so the conditional sample has unit mass.
  return loft_type_Lit(sample.wi, sample.l, select(0.0, 1.0, sample.t > 0.0), emitter, idx);
}

fn loft_pick_light(world: u32, p: vec3f, rng: array<u32, 4>) -> loft_type_Lit {
  let seed = path_hash(rng[0] ^ path_hash(rng[1]) ^ path_hash(rng[2] ^ path_hash(rng[3])));
  var chosen = loft_type_Lit(vec3f(0.0, 1.0, 0.0), vec3f(0.0), 0.0, p, 0u);
  var total = 0.0;
  var selected_weight = 0.0;
  for (var idx = 0u; idx < {{COUNT}}; idx++) {
    let sample = loft_light(world, idx, p, rng);
    let weight = max(0.0, dot(sample.l, vec3f(0.2126, 0.7152, 0.0722))) * sample.pdf;
    total += weight;
    if path_random(seed, idx) * total < weight {
      chosen = sample;
      selected_weight = weight;
    }
  }
  if total > 0.0 { chosen.pdf = selected_weight / total; }
  return chosen;
}
