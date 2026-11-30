{{SHADOW_PCF}}

struct MeshSheetRow {
  c00_w: vec4<f32>, c10_fl: vec4<f32>, c01_pl: vec4<f32>, c11_pa: vec4<f32>,
  sag_wind: vec4<f32>, hem_mat: vec4<f32>, color_tr: vec4<f32>,
}
@group(1) @binding(0) var<storage, read> MeshSheets: array<MeshSheetRow>;
const MSH_NU = 24u;
const MSH_NV = 24u;
const MSH_VERTS_PER_ROW = MSH_NU * MSH_NV * 6u;
const MSH_TAU = 6.28318530718;

fn msh_unit(v: vec3<f32>, fallback: vec3<f32>) -> vec3<f32> {
  let l2 = dot(v,v);
  return select(fallback, v*inverseSqrt(max(l2,1e-16)), l2 > 1e-16);
}

fn msh_eval(row: MeshSheetRow, u: f32, v: f32) -> vec3<f32> {
  var hem = v;
  if row.hem_mat.x > 0.5 && row.hem_mat.y > 1e-4 {
    hem *= 1.0 - clamp(row.hem_mat.y,0.0,0.4)*(0.5-0.5*cos(u*row.hem_mat.x*MSH_TAU));
  }
  let a = row.c00_w.xyz;
  let b = row.c10_fl.xyz;
  let c = row.c01_pl.xyz;
  let d = row.c11_pa.xyz;
  let base = mix(mix(a,b,u),mix(c,d,u),hem);
  let cross_uv = cross(mix(b-a,d-c,hem),mix(c-a,d-b,u));
  let n = cross_uv*inverseSqrt(max(dot(cross_uv,cross_uv),1e-18));
  let arch = row.hem_mat.z*4.0*u*(1.0-u)*(1.0-hem);
  let flutter = select(0.0,0.018*sin(u*9.0+hem*6.0-frame.eye.w*row.sag_wind.w)*hem*hem,row.sag_wind.w>1e-4);
  let phase = u*row.c01_pl.w*MSH_TAU;
  let pleat = row.c11_pa.w*smoothstep(0.04,0.85,hem)*(sin(phase)+0.28*sin(2.0*phase+1.1));
  return base + row.sag_wind.xyz*pow(max(hem,0.0),1.55) + n*(arch+row.c10_fl.w*hem*hem+pleat+flutter);
}

struct SheetVert {
  @builtin(position) clip: vec4<f32>, @location(0) p: vec3<f32>, @location(1) n: vec3<f32>,
  @location(2) uv: vec2<f32>, @location(3) tangent: vec3<f32>, @location(4) @interpolate(flat) id: u32,
}
fn msh_vertex(vid: u32, shadow: bool) -> SheetVert {
  let id = vid / MSH_VERTS_PER_ROW;
  var out: SheetVert;
  out.clip = vec4<f32>(0,0,2,1);
  if id >= arrayLength(&MeshSheets) { return out; }
  let row = MeshSheets[id];
  if row.c00_w.w <= 0.0 || (shadow && row.hem_mat.w < 0.0) { return out; }
  let quad = (vid % MSH_VERTS_PER_ROW)/6u;
  let corner = vid%6u;
  let u = f32(quad%MSH_NU + u32(corner == 1u || corner == 2u || corner == 4u))/f32(MSH_NU);
  let v = f32(quad/MSH_NU + u32(corner == 2u || corner >= 4u))/f32(MSH_NV);
  let p = msh_eval(row,u,v);
  out.clip = frame.view_proj*vec4<f32>(p,1);
  if shadow { return out; }
  let du = msh_eval(row,min(u+0.001,1.0),v)-msh_eval(row,max(u-0.001,0.0),v);
  let dv = msh_eval(row,u,min(v+0.001,1.0))-msh_eval(row,u,max(v-0.001,0.0));
  let fallback_u = msh_unit(row.c11_pa.xyz - row.c01_pl.xyz, vec3<f32>(1.0, 0.0, 0.0));
  let fallback_n = msh_unit(cross(fallback_u, dv), vec3<f32>(0.0, 0.0, 1.0));
  out.p = p;
  out.n = msh_unit(cross(du,dv), fallback_n);
  out.tangent = msh_unit(du, fallback_u);
  out.uv = vec2<f32>(u,v);
  out.id = id;
  return out;
}
@vertex fn vs_mesh_sheet(@builtin(vertex_index) vid: u32) -> SheetVert { return msh_vertex(vid,false); }
@vertex fn vs_mesh_sheet_shadow(@builtin(vertex_index) vid: u32) -> @builtin(position) vec4<f32> { return msh_vertex(vid,true).clip; }
@fragment fn fs_mesh_sheet_shadow() {}

struct SheetFrag { @location(0) color: vec4<f32>, @location(1) vis: vec2<u32> }
@fragment fn fs_mesh_sheet(in: SheetVert, @builtin(front_facing) ff: bool) -> SheetFrag {
  let gn = msh_unit(in.n, vec3<f32>(0.0, 1.0, 0.0));
  let n = select(-gn,gn,ff);
  let vis = vec2<u32>(0x777A0000u | (in.id & 0xFFFFu),bitcast<u32>(length(in.p-frame.eye.xyz)));
  if {{AOV_MODE}}u == 1u { return SheetFrag(vec4<f32>(n*0.5+0.5,1),vis); }
  let row = MeshSheets[in.id];
  var base = select(row.color_tr.rgb,vec3<f32>(0.22,0.08,0.09),all(row.color_tr.rgb==vec3<f32>(0)));
  let sun = normalize(frame.sun.xyz);
  let view = msh_unit(frame.eye.xyz-in.p, vec3<f32>(0.0, 0.0, 1.0));
  let half_dir = msh_unit(sun+view, n);
  let sh = vol_shadow_map_pcf(in.p,n,sun,0.0,in.clip.xy,f32({{SHADOW_SOFT}}));
  let tan_u = msh_unit(in.tangent, vec3<f32>(1.0, 0.0, 0.0));
  let weave_uv = dot(in.uv,vec2<f32>(88.0,56.0));
  let thread = sin(weave_uv*MSH_TAU)*(1.0-smoothstep(0.1,0.5,fwidth(weave_uv)));
  let woven_n = msh_unit(n+0.07*thread*tan_u, n);
  var mat_id = u32(floor(abs(row.hem_mat.w)+0.5));
  if row.color_tr.w > 0.005 && in.uv.y > 1.0-row.color_tr.w {
    base = vec3<f32>(0.80,0.48,0.14);
    mat_id = 3u;
  }
  let nl = dot(woven_n,sun);
  let nh = max(dot(woven_n,half_dir),0.0);
  let rim = pow(max(1.0-clamp(dot(n,view),0.0,1.0),0.0),2.5);
  var color = base*(0.20+sh*max(nl,0.0))*(1.0+0.035*thread);
  switch mat_id {
    case 1u: {
      let th = dot(tan_u, half_dir);
      color += vec3<f32>(0.56)*pow(nh,16.0)*exp(-24.0*th*th)*sh;
    }
    case 2u: { color += base*0.04*rim; }
    case 3u: { color = 0.6*color + base*(0.18+sh*2.0*pow(nh,40.0)); }
    case 4u: { color += base*0.55*max(-nl,0.0)*sh; }
    default: { color += (base+0.12)*rim*0.62; }
  }
  return SheetFrag(vec4<f32>(max(color,vec3<f32>(0)),1),vis);
}
