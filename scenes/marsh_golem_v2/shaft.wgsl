{{SWEEPS}}
{{STUDY}}
{{WOOD}}
{{WET}}
@group(1) @binding(1) var DfgLut:texture_2d<f32>;
@fragment fn fs_root(in:SweepVert)->SweepFrag {
  let n=normalize(in.n);
  let v=normalize(frame.eye.xyz-in.p);
  let sun=normalize(frame.sun.xyz);
  let sh=vol_shadow_map_pcf(in.p,n,sun,0.,in.clip.xy,2.6);
  let axis=normalize(MeshSweeps[0].p1_r1.xyz-MeshSweeps[0].p0_r0.xyz);
  let x=normalize(cross(axis,vec3f(0,0,1)));
  let chart=mat3x3f(x,axis,cross(x,axis));
  var s=wood_finish(0u,transpose(chart)*in.p,transpose(chart)*n,.001);
  s.normal=chart*s.normal;
  s.tangent=axis;
  s.base_color*=vec3f(.88,.75,.58);
  let vis=vec2u(0x77790000u,bitcast<u32>(distance(in.p,frame.eye.xyz)));
  let col=soaked(s,n,v,sun,sh,.88,.78);
  return SweepFrag(vec4f(select(col,.5*s.normal+.5,{{AOV_MODE}}u==1u),1),vis);
}
