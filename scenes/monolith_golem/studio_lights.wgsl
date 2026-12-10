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
    case 0u: { axis = vec3f(-.28,.94,.19); aperture = vec2f(.59,.24); intensity = vec3f(10.3,10.7,11.); }
    case 1u: { axis = vec3f(-.79,.42,.47); aperture = vec2f(.36,.49); intensity = vec3f(12.8,12.2,11.4); }
    case 2u: { axis = vec3f(.86,.33,-.37); aperture = vec2f(.115,.49); intensity = vec3f(3.,4.2,5.6); }
    default: { axis = vec3f(.53,.24,.81); aperture = vec2f(.10,.31); intensity = vec3f(7.8,8.2,8.6); }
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
  return box.intensity*(1.-smoothstep(.86,1.,edge))*(1.-.14*dot(uv,uv));
}

fn env_fill(d: vec3f) -> vec3f {
  return mix(vec3f(.043,.046,.051),vec3f(.111,.117,.126),smoothstep(-.19,.95,d.y));
}

fn env_radiance(d: vec3f) -> vec3f {
  var radiance = env_fill(d);
  for (var i = 0u; i < 4u; i++) { radiance += box_radiance(softbox(i),d); }
  return radiance;
}

fn studio_backdrop(d: vec3f) -> vec3f {
  let falloff = smoothstep(-.08,.42,d.y);
  return mix(vec3f(.066,.070,.076),vec3f(.023,.026,.032),falloff);
}
