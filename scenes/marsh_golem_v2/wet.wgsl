// The stone grain and wood fibres break the substrate normal. The much
// smoother outer interface reflects the sky across those irregularities.
fn soaked(s0:MicroSurface,gn:vec3f,v:vec3f,sun:vec3f,shadow:f32,ao:f32,water:f32)->vec3f {
  var s=s0;
  s.normal=normalize(mix(gn,s.normal,.68));
  s.normal=normalize(s.normal+max(0.,.12-dot(s.normal,v))*v);
  s.roughness=max(s.roughness,.72);
  s.coat_normal=normalize(mix(gn,s.normal,.62));
  s.coat=.22*water;
  s.coat_darkening=.65;
  s.coat_rough=mix(.58,.42,water);
  s.ior=1.34;
  let basis=transpose(openpbr_frame(s.normal,s.tangent));
  let bsdf=openpbr_prepare(micro_to_openpbr(s),basis*v,DfgLut);
  let key=openpbr_eval(bsdf,basis*sun)*max(0.,dot(s.normal,sun))*shadow;
  let horizon=smoothstep(-.24,.22,reflect(-v,s.coat_normal).y);
  let sky=mix(vec3f(.026,.044,.042),vec3f(.40,.57,.66),horizon);
  let fresnel=.028+.972*pow(1.-saturate(dot(s.coat_normal,v)),5.);
  return key*vec3f(3.5,3.05,2.40)+bsdf.base_darkening*s.base_color*ao*
    (.55+.20*gn.y)*vec3f(.75,.90,1.)+sky*fresnel*(.22*water)*ao;
}
