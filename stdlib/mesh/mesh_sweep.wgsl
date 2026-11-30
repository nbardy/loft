{{SHADOW_PCF}}

struct MeshSweepRow {
  p0_r0: vec4<f32>, p1_r1: vec4<f32>, p2_asp: vec4<f32>, p3_tw: vec4<f32>,
  prof_mat: vec4<f32>, color_rm: vec4<f32>,
}
@group(1) @binding(0) var<storage, read> MeshSweeps: array<MeshSweepRow>;

const MSW_SEGS = 20u;
const MSW_SIDES = 16u;
const MSW_VERTS_PER_ROW = MSW_SEGS * MSW_SIDES * 6u;
const MSW_TAU = 6.28318530718;

fn msw_unit(v: vec3<f32>, fallback: vec3<f32>) -> vec3<f32> {
  let l2 = dot(v,v);
  return select(fallback, v*inverseSqrt(max(l2,1e-16)), l2 > 1e-16);
}

struct SweepFrame { p: vec3<f32>, axis: vec3<f32>, width: vec3<f32> }

fn msw_frame(row: MeshSweepRow, t: f32) -> SweepFrame {
  let a = row.p0_r0.xyz;
  let b = row.p1_r1.xyz;
  let c = row.p2_asp.xyz;
  let d = row.p3_tw.xyz;
  var axis = msw_unit(b-a, msw_unit(c-a, msw_unit(d-a,vec3<f32>(0,1,0))));
  let seed = select(vec3<f32>(1,0,0),vec3<f32>(0,0,1),abs(axis.x)>0.85);
  var width = normalize(cross(axis,seed));
  for (var i = 1u; i <= u32(ceil(t*f32(MSW_SEGS))); i++) {
    let u = min(t, f32(i)/f32(MSW_SEGS));
    let next = msw_unit(mix(mix(b-a,c-b,u),mix(c-b,d-c,u),u),axis);
    let k = cross(axis,next);
    let cosine = dot(axis,next);
    if cosine > -0.9999 {
      let bend = cross(k,width);
      width += bend + cross(k,bend)/(1.0+cosine);
    }
    width = msw_unit(width-next*dot(width,next),width);
    axis = next;
  }
  let mid = mix(b,c,t);
  let p = mix(mix(mix(a,b,t),mid,t),mix(mid,mix(c,d,t),t),t);
  return SweepFrame(p,axis,width);
}

fn msw_profile(phi: f32, count: f32, amp: f32) -> f32 {
  if count >= 3.0 && amp >= 0.99 {
    let n = floor(count);
    let half_sector = 0.5*MSW_TAU/n;
    return cos(half_sector)/max(cos((2.0*fract(phi*n/MSW_TAU)-1.0)*half_sector),0.25);
  }
  if count >= 1.0 { return 1.0 + clamp(amp,-0.4,0.4)*cos(count*phi); }
  return 1.0;
}

fn msw_cap(t: f32, mode: f32) -> f32 {
  if mode < 0.5 { return sin(smoothstep(0.0,0.08,t)*1.5707963)*sin(smoothstep(0.0,0.08,1.0-t)*1.5707963); }
  if mode < 1.5 { return 1.0; }
  return sin(smoothstep(0.0,0.06,t)*1.5707963)*(1.0-smoothstep(0.60,1.0,t));
}

fn msw_eval(row: MeshSweepRow, b: SweepFrame, t: f32, phi: f32) -> vec3<f32> {
  let aspect = select(1.0,row.p2_asp.w,row.p2_asp.w>0.0);
  let radius = mix(row.p0_r0.w,select(row.p0_r0.w,row.p1_r1.w,row.p1_r1.w>0.0),t);
  let binormal = cross(b.axis,b.width);
  let twist = t*row.p3_tw.w;
  let u = b.width*cos(twist) + binormal*sin(twist);
  let v = cross(b.axis,u);
  let radial = u*cos(phi) + v*(aspect*sin(phi));
  return b.p + radial*(radius*msw_cap(t,row.prof_mat.z)*msw_profile(phi,row.prof_mat.x,row.prof_mat.y));
}

struct SweepVert {
  @builtin(position) clip: vec4<f32>, @location(0) p: vec3<f32>, @location(1) n: vec3<f32>,
  @location(2) uv: vec2<f32>, @location(3) @interpolate(flat) id: u32,
}
fn msw_vertex(vid: u32, shadow: bool) -> SweepVert {
  let id = vid / MSW_VERTS_PER_ROW;
  var out: SweepVert;
  out.clip = vec4<f32>(0,0,2,1);
  if id >= arrayLength(&MeshSweeps) { return out; }
  let row = MeshSweeps[id];
  if row.p0_r0.w <= 0.0 || (shadow && row.prof_mat.w < 0.0) { return out; }
  let quad = (vid % MSW_VERTS_PER_ROW)/6u;
  let corner = vid % 6u;
  let ring = quad/MSW_SIDES + u32(corner == 2u || corner >= 4u);
  let side = quad%MSW_SIDES + u32(corner == 1u || corner == 2u || corner == 4u);
  let t = f32(ring)/f32(MSW_SEGS);
  let phi = f32(side%MSW_SIDES)*MSW_TAU/f32(MSW_SIDES);
  let b = msw_frame(row,t);
  let p = msw_eval(row,b,t,phi);
  out.clip = frame.view_proj * vec4<f32>(p,1);
  if shadow { return out; }
  let lo = max(0.0,t-0.001);
  let hi = min(1.0,t+0.001);
  let dp_dt = msw_eval(row,msw_frame(row,hi),hi,phi) - msw_eval(row,msw_frame(row,lo),lo,phi);
  let dp_dphi = msw_eval(row,b,t,phi+0.001) - msw_eval(row,b,t,phi-0.001);
  let radial = msw_unit(p-b.p,select(-b.axis,b.axis,t>0.5));
  let n = msw_unit(cross(dp_dphi,dp_dt),radial);
  out.n = select(-n,n,dot(n,radial)>=0.0);
  out.p = p;
  out.uv = vec2<f32>(t,phi);
  out.id = id;
  return out;
}

@vertex fn vs_mesh_sweep(@builtin(vertex_index) vid: u32) -> SweepVert { return msw_vertex(vid,false); }
@vertex fn vs_mesh_sweep_shadow(@builtin(vertex_index) vid: u32) -> @builtin(position) vec4<f32> { return msw_vertex(vid,true).clip; }
@fragment fn fs_mesh_sweep_shadow() {}

struct SweepFrag { @location(0) color: vec4<f32>, @location(1) vis: vec2<u32> }
@fragment fn fs_mesh_sweep(in: SweepVert) -> SweepFrag {
  let row = MeshSweeps[in.id];
  let vis = vec2<u32>(0x77790000u | (in.id & 0xFFFFu),bitcast<u32>(length(in.p-frame.eye.xyz)));
  var n = msw_unit(in.n, vec3<f32>(0.0, 1.0, 0.0));
  if row.prof_mat.x >= 3.0 && row.prof_mat.y >= 0.99 {
    let face = msw_unit(cross(dpdx(in.p),dpdy(in.p)),n);
    n = select(-face,face,dot(face,n)>=0.0);
  }
  if {{AOV_MODE}}u == 1u { return SweepFrag(vec4<f32>(n*0.5+0.5,1),vis); }
  let sun = normalize(frame.sun.xyz);
  let v = msw_unit(frame.eye.xyz-in.p, vec3<f32>(0.0, 0.0, 1.0));
  let h = msw_unit(v+sun,n);
  let sh = vol_shadow_map_pcf(in.p,n,sun,0.0,in.clip.xy,f32({{SHADOW_SOFT}}));
  var base = select(row.color_rm.rgb,vec3<f32>(0.45,0.43,0.40),all(row.color_rm.rgb==vec3<f32>(0)));
  let material = u32(floor(abs(row.prof_mat.w)+0.5));
  let nv = clamp(dot(n,v),0.001,1.0);
  let one_minus_nv = max(1.0-nv, 0.0);
  let nl = max(dot(n,sun),0.0);
  var metal = 0.04;
  var extra = vec3<f32>(0);
  var diff = nl;
  switch material {
    case 1u: { metal = 0.88; }
    case 2u: {
      metal = 0.02;
      base *= 0.94+0.06*cos(18.0*in.uv.y+sin(25.0*in.uv.x));
      extra = vec3<f32>(0.12,0.08,0.045)*pow(one_minus_nv,3.0);
    }
    case 3u: { diff = clamp((dot(n,sun)+0.30)/1.30,0.0,1.0); extra = base*pow(one_minus_nv,2.5)*0.7; }
    case 4u: { return SweepFrag(vec4<f32>(base*(2.2+0.2*nl*sh),1),vis); }
    default: { base *= 0.97+0.03*sin(dot(in.p,vec3<f32>(135,193,217))); }
  }
  let rough = clamp(select(0.45,row.color_rm.w,row.color_rm.w>0.0),0.08,1.0);
  let a2 = rough*rough*rough*rough;
  let nh = max(dot(n,h),0.0);
  let den = nh*nh*(a2-1.0)+1.0;
  let d = a2/max(3.14159*den*den,1e-6);
  let k = (rough+1.0)*(rough+1.0)/8.0;
  let f0 = mix(vec3<f32>(0.04),base,metal);
  let f = f0+(1.0-f0)*pow(max(1.0-clamp(dot(v,h),0.0,1.0),0.0),5.0);
  let spec = f*d/(4.0*mix(nv,1.0,k)*mix(nl,1.0,k));
  let sky = mix(vec3<f32>(0.16,0.12,0.09),vec3<f32>(0.40,0.50,0.70),0.5+0.5*reflect(-v,n).y);
  let color = base*(1.0-metal)*(0.20+diff*sh) + spec*nl*sh + sky*f0*mix(1.0,0.28,rough) + extra;
  return SweepFrag(vec4<f32>(max(color,vec3<f32>(0)),1),vis);
}
