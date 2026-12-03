{{LEAF}}
{{BOTANICAL}}

// A single blade owns the chart. One filter footprint drives both relief and absorption.
fn marsh_leaf(in:SheetVert, face:bool, seed:f32, view:vec3f, sun:vec3f, shadow:f32)->vec3f {
  let uv=vec2f(2.*in.uv.x-1.,in.uv.y);
  let map=leaf_analytical_maps_filtered(uv,.23*seed,face,9.*fwidth(uv.y)+2.5*fwidth(uv.x));
  // Integrate the midrib over the pixel in millimetres, as in foliage_study.
  let across_mm=uv.x*18.;
  let rib=leaf_rib(across_mm,mix(.85,.24,uv.y),fwidth(across_mm));
  let anatomy=max(rib.x,saturate((map.thickness-.22)/.38));
  let recipe=leaf_finish(2u);
  let n=select(-normalize(in.n),normalize(in.n),dot(in.n,view)>0.);
  let basis=openpbr_frame(n,in.tangent);
  let normal=normalize(basis*map.tangent_normal);
  var s=micro_surface_default(map.albedo,normal);
  s.thickness_mm=mix(.22,1.25,anatomy);
  s.sss_radius_mm=recipe.radius;
  s.sss_color=recipe.trans;
  s.sss_weight=.94;
  s.subsurface_anisotropy=.47;
  s.back_color=vec3f(.83,.96,.49);
  let cell=uv*vec2f(5.,11.);
  let id=vec2i(floor(cell));
  let drop=bm_hash(id+vec2i(i32(in.id),29));
  let drop_xy=fract(cell)-(.22+.56*drop);
  let rad=length(drop_xy);
  let bead=smoothstep(.68,.86,drop.y)*(1.-smoothstep(.055,.17,rad));
  let half_dir=normalize(view+sun);
  let dome=normalize(normal+basis*vec3f(drop_xy*8.*bead,0.));
  let glint=pow(saturate(dot(dome,half_dir)),mix(38.,135.,bead));
  let lamp=vec3f(f32({{LX}}),f32({{LY}}),f32({{LZ}}))-in.p;
  let key=vec3f(2.8,2.35,1.38)*shadow;
  return map.albedo*mix(vec3f(.37,.53,.33),vec3f(.80,.98,.54),seed)*map.cavity_ao
    +key*(map.albedo*max(dot(normal,sun),0.)+.12*glint*(1.+5.*bead)
        +2.45*micro_thin_transmission(s,normal,view,sun))
    +vec3f(.0044,.0017,.00032)/(.004+dot(lamp,lamp))*
      (map.albedo+micro_thin_transmission(s,normal,view,normalize(lamp)));
}
