//@import "../../../stdlib/materials/edge_optics.wgsl" as eo
@group(3) @binding(0) var EdgeDfg: texture_2d<f32>;

@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
  return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0.,1.);
}

// One f32 per scanline, low bit first. Black/white survive display transfer.
// Integrate the actual BRDF addition with two-point Gauss on each linear cell.
@fragment fn integrate(@builtin(position) p:vec4f) -> @location(0) vec4f {
  let row = u32(p.y);
  let mu = array<f32,6>(.001,.02,.1,.25,.6,1.)[row%6u];
  let r = array<f32,6>(.1,.25,.45,.65,.96875,1.)[row/6u];
  let avg = eo::edge_dfg_mean(EdgeDfg,r);
  var sum = 0.;
  for (var j=0; j<190; j++) {
    let lo = pow(f32(j/2)/95.,3.);
    let hi = pow(f32(j/2+1)/95.,3.);
    let u = mix(lo,hi,.5+select(-.288675135,.288675135,j%2==1));
    sum += (hi-lo)*u*eo::edge_ggx_kulla_conty_dfg(EdgeDfg,mu,u,r,avg,vec3f(1.)).x;
  }
  let bits = bitcast<u32>(sum*3.14159265);
  return vec4f(vec3f(f32((bits>>u32(p.x))&1u)),1.);
}
