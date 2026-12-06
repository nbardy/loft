// Rectangular distant emitters in a gnomonic chart. Apertures are angular
// half extents; the same radiance function serves BSDF and explicit sampling.
struct Softbox {
  axis: vec3f,
  across: vec3f,
  up: vec3f,
  aperture: vec2f,
  intensity: vec3f,
}

fn softbox(i: u32) -> Softbox {
  var axis: vec3f;
  var aperture: vec2f;
  var intensity: vec3f;
  switch i {
    case 0u: { axis = vec3f(-.28,.94,.19); aperture = vec2f(.70,.32); intensity = vec3f(3.2,3.7,4.6); }
    case 1u: { axis = vec3f(-.79,.42,.47); aperture = vec2f(.40,.65); intensity = vec3f(5.2,4.3,3.6); }
    case 2u: { axis = vec3f(.89,-.19,-.40); aperture = vec2f(.19,.56); intensity = vec3f(3.,4.4,5.9); }
    default: { axis = vec3f(.53,.24,.81); aperture = vec2f(.19,.34); intensity = vec3f(2.8,3.0,3.3); }
  }
  axis = normalize(axis);
  let across = normalize(cross(vec3f(0,1,0),axis));
  return Softbox(axis,across,cross(axis,across),aperture,intensity);
}

fn box_radiance(box: Softbox, d: vec3f) -> vec3f {
  let facing = dot(box.axis,d);
  if facing <= 0. { return vec3f(0); }
  let uv = vec2f(dot(d,box.across),dot(d,box.up))/(facing*box.aperture);
  let edge = max(abs(uv.x),abs(uv.y));
  if edge >= 1. { return vec3f(0); }
  return box.intensity*(1.-smoothstep(.53,1.,edge))*(1.-.14*dot(uv,uv));
}

fn env_fill(d: vec3f) -> vec3f {
  // The broad skylight reaches the vertical cheeks between strip reflections.
  let dome = smoothstep(-.84,.94,.72*d.y+.38*d.z-.26*d.x);
  return mix(vec3f(.071,.060,.065),vec3f(.49,.55,.64),dome);
}

fn env_radiance(d: vec3f) -> vec3f {
  var radiance = env_fill(d);
  for (var i = 0u; i < 4u; i++) { radiance += box_radiance(softbox(i),d); }
  return radiance;
}

fn studio_backdrop(d: vec3f) -> vec3f {
  let falloff = smoothstep(-.42,.44,d.y+.22*d.x);
  return mix(vec3f(.074,.069,.065),vec3f(.025,.032,.044),falloff);
}
