// The signed host is recessed by a union of bevelled line segments. Distance
// to a segment is 1-Lipschitz; the 1.6 wall slope fits FRACTURE_LIP (2.90).
fn groove(q: vec2f,a: vec2f,b: vec2f,w: f32) -> f32 {
  let ab = b-a;
  let t = saturate(dot(q-a,ab)/dot(ab,ab));
  return 1.60*(w-length(q-a-t*ab));
}
fn socket_cut(p: vec3f,socket: vec3f) -> FractureCut {
  let v = p-socket;
  let q = vec2f(select(-v.x,v.x,p.x>0.),v.y);
  // A broken chevron above each lid and one descending cheek cut share a root.
  let corner = vec2f(.113,.012);
  let elbow = vec2f(.177,.108);
  let knee = vec2f(.159,-.085);
  let brow = max(groove(q,corner,elbow,.021),groove(q,elbow,vec2f(.226,.112),.018));
  let crown = groove(q,vec2f(.226,.112),vec2f(.306,.295),.014);
  let cheek = max(groove(q,corner,knee,.019),groove(q,knee,vec2f(.115,-.199),.014));
  let h = min(min(.032,2.0*(p.z-.125)),max(crown,max(brow,cheek)));
  return FractureCut(max(0.,h),q.x,0u,vec3f(0,1,0));
}
fn socket_ember(p: vec3f,width: f32,side: u32,signals: vec2f) -> vec3f {
  let drive = max(signals.x,signals.y);
  return drive*molten_eye(p,width,drive,side)*mix(vec3f(.87,.95,.8),vec3f(1.38,.036,.12),signals.y);
}

// Roughness and specular response of the closed orbital insert.
fn socket_reflection() -> vec2f { return vec2f(.11,.50); }
