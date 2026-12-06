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

fn segment(p:vec2f,a:vec2f,b:vec2f)->f32 {
  let d=b-a;
  return length(p-a-d*clamp(dot(p-a,d)/dot(d,d),0.,1.));
}
// Two branching fault lines follow each orbit onto the cheek and brow. Extending the
// cut in head-local metres gives the rumble a spatial read even on a paused frame.
fn orbital_fault(p:vec3f, rumble:f32)->f32 {
  let q=vec2f(abs(p.x),p.y+0.045*p.x);
  let a=vec2f(0.25,0.080); let b=vec2f(0.334,0.063);
  let c=vec2f(0.366,-0.013); let d=vec2f(0.455,-0.060);
  let cheek=min(segment(q,a,b),min(segment(q,b,c),segment(q,c,d)));
  let brow=min(segment(q,b,vec2f(0.388,0.17)),segment(q,vec2f(0.388,0.17),vec2f(0.485,0.187)));
  let reach=0.080+0.212*rumble;
  return max(max(min(cheek,brow)-(0.006+0.013*rumble),length(q-a)-reach),0.185-p.z);
}
fn grain(p:vec3f)->f32 {
  let i=floor(p); let f=fract(p); let u=f*f*(3.-2.*f);
  var s=0.;
  for(var j=0u;j<8u;j++){
    let v=vec3f(vec3u(j,j>>1u,j>>2u)&vec3u(1u));
    let w=mix(1.-u,u,v);
    let h=fract(sin(dot(i+v,vec3f(27.61,57.19,91.17)))*13923.63);
    s+=w.x*w.y*w.z*h;
  }
  return s;
}
fn field(p: vec3f, id: u32) -> f32 {
  let b = ActingParts[id].center_radius;
  let ctl = ActingParts[id].controls;
  if id >= EYES { return {{EYE}}(local_point(p,id),select(-0.15,0.15,id == EYES+1u)); }
  if id == HEAD {
    let q=local_point(p,id);
    // Cock just one brow; blend the displacement out before the cheek and crown.
    let cock=0.092*ActingParts[id].planes[0].w*smoothstep(0.01,0.23,q.x)
      *smoothstep(0.07,0.19,q.y)*(1.-smoothstep(0.31,0.51,q.y));
    let skull={{HEAD}}(q+{{HEAD_CENTER}}()-vec3f(0.,cock,0.),ctl.y,ctl.z,ctl.z);
    let cut=orbital_fault(q,ActingParts[id].planes[0].x);
    return max(skull,min(skull+0.009,-cut));
  }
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
  let local=local_point(p,id);
  let strata=local.y+0.43*local.x+0.24*local.z+0.13*grain(local*5.);
  let glass=(1.-smoothstep(0.035,0.10,abs(fract(strata*2.7+0.31*f32(id))-0.5)));
  let mineral=grain(local*45.);
  // True jet-black obsidian glass surface (no pale grey granite)
  tone=clamp(tone*(0.30+0.25*mineral)-0.20*glass,0.,0.45);
  rough=mix(0.16,0.06,glass);
  var lit = {{LIGHT}}(tone,rough,n,-rd,sun,shadow,0.82);
  let bands=ActingParts[id].planes[0].xy;
  let eye_gate=clamp(max(bands.x,bands.y),0.,1.);
  // The ACES shoulder flattens high red radiance. Suppress green as the voice rises
  // so the photographed crest stays crimson at the same time its linear HDR power grows.
  let heat=vec3f(1.,0.255*exp(-7.8*bands.y),0.017*exp(-4.5*bands.y));
  let gain=0.85+7.8*bands.y;
  lit+=vec3f(0.18,0.26,0.34)*pow(1.-max(0.,dot(n,-rd)),3.)*smoothstep(-0.4,0.85,n.y-n.z);
  if id==HEAD {
    let cut=orbital_fault(local,bands.x);
    let molten=(1.-smoothstep(-0.002,0.0025,cut))*smoothstep(0.001,0.05,bands.x);
    lit=mix(lit,0.09*lit+heat*gain*(0.65+0.35*mineral),molten);
    let mouth=smoothstep(0.006,0.17,ctl.z)*(1.-smoothstep(0.14,0.27,abs(local.y+0.27+0.4*ctl.z)))
      *(1.-smoothstep(0.20,0.41,local.z))*(1.-smoothstep(0.25,0.38,abs(local.x)));
    lit*=1.-0.92*mouth;
  }
  if id>=EYES {lit=lit*0.12+eye_gate*heat*gain*(0.58+{{EMBER}}(local,1.).x);}
  if {{AOV_MODE}}u == 1u { lit = 0.5 + 0.5*n; }
  return Surface(vec4f(lit,1.),vec2u(0x77770100u + id,bitcast<u32>(t)),depth_at(p));
}
