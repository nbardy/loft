{{STORAGE}}
{{SHADOW_PCF}}
@group(1) @binding(0) var<storage,read> ActingParts: array<ActingPart>;

struct Proxy {
  @builtin(position) clip: vec4f,
  @location(0) ndc: vec2f,
  @location(1) @interpolate(flat) id: u32,
}

@vertex fn vs_proxy(@builtin(vertex_index) vertex: u32) -> Proxy {
  let id = vertex / 6u;
  let bounds = ActingParts[id].center_radius;
  var low = vec2f(1.);
  var high = vec2f(-1.);
  // Project the bounding cube. Its rectangle covers the sphere in perspective and in the light's orthographic view.
  for (var i = 0u; i < 8u; i++) {
    let sign = 2. * vec3f(vec3u(i, i >> 1u, i >> 2u) & vec3u(1)) - 1.;
    let h = frame.view_proj * vec4f(bounds.xyz + bounds.w * sign,1.);
    let xy = h.xy / h.w;
    low = min(low,xy);
    high = max(high,xy);
  }
  let corners = array(vec2f(0,0),vec2f(1,0),vec2f(0,1),vec2f(0,1),vec2f(1,0),vec2f(1,1));
  let ndc = mix(low,high,corners[vertex % 6u]);
  return Proxy(vec4f(ndc,0.,1.),ndc,id);
}

fn local_point(p: vec3f, id: u32) -> vec3f {
  return {{ROTATE}}({{CONJUGATE}}(ActingParts[id].rotation), p - ActingParts[id].center_radius.xyz);
}

fn field(p: vec3f, id: u32) -> f32 {
  let b = ActingParts[id].center_radius;
  let ctl = ActingParts[id].controls;
  if id >= EYES { return {{EYE}}(local_point(p,id),select(-0.15,0.15,id == EYES+1u)); }
  if id == HEAD { return {{HEAD}}(local_point(p,id) + {{HEAD_CENTER}}(),ctl.y,ctl.z,ctl.z); }
  let q = p - b.xyz;
  var d: array<f32, 11>;
  for (var j = 0u; j < 11u; j++) {
    let plane = ActingParts[id].planes[j];
    d[j] = abs(dot(q,plane.xyz)) - plane.w;
  }
  return {{COMBINE}}(max(d[0],max(d[1],d[2])), max(max(d[3],d[4]),max(d[5],d[6])),
    max(d[7],d[8]), max(d[9],d[10]), length(q)-b.w, ctl.y);
}

fn ray(ndc: vec2f, depth: f32) -> vec3f {
  let h = frame.inv_view_proj * vec4f(ndc,depth,1.);
  return h.xyz / h.w;
}

fn hit(ro: vec3f, rd: vec3f, id: u32) -> f32 {
  let b = ActingParts[id].center_radius;
  let center = b.xyz - ro;
  let travel = dot(center,rd);
  let perpendicular = center - travel * rd;
  let disk = b.w*b.w - dot(perpendicular,perpendicular);
  if disk < 0. { return -1.; }
  let spread = sqrt(disk);
  var t = max(0.,travel-spread);
  var end = travel + spread;
  if id < SLABS {
    // The smooth maximum is outside each half-space, so clipping to the original
    // sharp planes keeps every rounded hit while skipping empty space before it.
    for (var i = 0u; i < 11u; i++) {
      let plane = ActingParts[id].planes[i];
      let offset = -dot(center,plane.xyz);
      let velocity = dot(rd,plane.xyz);
      if abs(velocity) < 0.000001 {
        if abs(offset) > plane.w { return -1.; }
        continue;
      }
      let a = (-plane.w-offset)/velocity;
      let z = (plane.w-offset)/velocity;
      t = max(t,min(a,z));
      end = min(end,max(a,z));
      if t > end { return -1.; }
    }
  }
  // The exact rotated support normals are unit length. The sculpt uses a
  // conservative reciprocal of the 4.344 certificate measured by Loft.
  let scale = select(1.,1./4.35,id == HEAD);
  for (var i = 0u; i < 128u && t <= end; i++) {
    let d = field(ro + rd*t,id);
    if d <= 0.00035 { return t; }
    t += d * scale;
  }
  return -1.;
}

fn depth_at(p: vec3f) -> f32 {
  let h = frame.view_proj * vec4f(p,1.);
  return clamp(h.z/h.w,0.,1.);
}

@fragment fn fs_shadow(in: Proxy) -> @builtin(frag_depth) f32 {
  let ro = ray(in.ndc,0.);
  let rd = normalize(ray(in.ndc,1.) - ro);
  let t = hit(ro,rd,in.id);
  if t < 0. { discard; }
  return depth_at(ro+rd*t);
}

struct Surface {
  @location(0) hdr: vec4f,
  @location(1) vis: vec2u,
  @builtin(frag_depth) depth: f32,
}

fn normal(p: vec3f, id: u32) -> vec3f {
  let a = vec3f(1,-1,-1);
  let b = vec3f(-1,-1,1);
  let c = vec3f(-1,1,-1);
  let d = vec3f(1,1,1);
  let h = 0.0014;
  return normalize(a*field(p+a*h,id)+b*field(p+b*h,id)+c*field(p+c*h,id)+d*field(p+d*h,id));
}

@fragment fn fs_surface(in: Proxy) -> Surface {
  let id = in.id;
  let ro = frame.eye.xyz;
  let rd = normalize(ray(in.ndc,1.) - ro);
  let t = hit(ro,rd,id);
  if t < 0. { discard; }
  let p = ro+rd*t;
  let n = normal(p,id);
  let ctl = ActingParts[id].controls;
  let sun = normalize(frame.sun.xyz);
  let shadow = {{SHADOW_FN}};
  var tone = ctl.x;
  var rough = 0.49 + 0.16 * tone;
  if id == HEAD {
    let local = local_point(p,id);
    let mouth = (1.-smoothstep(0.047,0.131,abs(local.y+0.279+0.40*ctl.z)))
      * (1.-smoothstep(0.23,0.39,local.z)) * smoothstep(0.015,0.09,ctl.z);
    tone *= 1.-mouth;
    rough = 0.52 + 0.28*mouth;
  }
  var lit = {{LIGHT}}(tone,rough,n,-rd,sun,shadow,0.82);
  if id >= EYES { lit += {{EMBER}}(local_point(p,id),ctl.w); }
  if {{AOV_MODE}}u == 1u { lit = 0.5 + 0.5*n; }
  return Surface(vec4f(lit,1.),vec2u(0x77770100u + id,bitcast<u32>(t)),depth_at(p));
}
