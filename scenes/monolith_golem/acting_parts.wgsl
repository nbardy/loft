{{STORAGE}}
@group(1) @binding(0) var<storage,read_write> ActingParts: array<ActingPart>;

@compute @workgroup_size(64)
fn pose_parts(@builtin(global_invocation_id) thread: vec3u) {
  let id = thread.x;
  if id >= PARTS { return; }
  let t = frame.eye.w;
  var part: ActingPart;
  if id < SLABS {
    let pose = {{STONE_POSE}}(t,id);
    let bind = {{LAYOUT}}(id,0u).xyz;
    let axis = {{LAYOUT}}(id,1u).xyz;
    let sizes = {{LAYOUT}}(id,2u);
    let uy = normalize(axis);
    let uz = normalize(cross(vec3f(1,0,0),uy));
    let ux = cross(uy,uz);
    part.rotation = {{POSE_ROTATION}}(pose);
    let center = {{POSE_POINT}}(pose,bind);
    let radius = 1.20 * max(sizes.x,max(sizes.y,sizes.z));
    part.center_radius = vec4f(center,radius);
    part.controls = vec4f(sizes.w,0.13 * min(sizes.x,min(sizes.y,sizes.z)),0.,0.);
    let a = {{ROTATE}}(part.rotation,ux) / sizes.x;
    let b = {{ROTATE}}(part.rotation,uy) / sizes.y;
    let c = {{ROTATE}}(part.rotation,uz) / sizes.z;
    for (var i = 0u; i < 11u; i++) {
      part.planes[i] = {{SUPPORT}}(a,b,c,i);
    }
  } else {
    let pose = {{SKULL_POSE}}(t);
    part.rotation = {{POSE_ROTATION}}(pose);
    if id == HEAD {
      part.center_radius = vec4f({{POSE_POINT}}(pose,{{HEAD_CENTER}}()),0.90);
      part.controls = vec4f(0.76,0.,{{JAW}}(t),0.);
    } else {
      part.center_radius = vec4f({{POSE_POINT}}(pose,{{EMBER_CENTER}}(id-EYES)),0.135);
      part.controls = vec4f(0.29,0.,0.,{{EMBER_GAIN}}(t));
    }
  }
  ActingParts[id] = part;
}
