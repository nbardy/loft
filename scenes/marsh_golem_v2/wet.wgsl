// The stone grain and wood fibres break the substrate normal. The much
// smoother outer interface reflects the sky across those irregularities.
fn soaked(s0:MicroSurface,gn:vec3f,v:vec3f,sun:vec3f,shadow:f32,ao:f32,water:f32)->vec3f {
  var s=s0;
  s.normal=normalize(mix(gn,s.normal,.58));
  s.normal=normalize(s.normal+max(0.,.12-dot(s.normal,v))*v);
  s.coat_normal=normalize(mix(gn,s.normal,.09));
  s.coat=water;
  s.coat_darkening=.94;
  s.coat_rough=mix(.29,.14,water);
  s.ior=1.36;
  let basis=transpose(openpbr_frame(s.normal,s.tangent));
  let bsdf=openpbr_prepare(micro_to_openpbr(s),basis*v,DfgLut);
  let key=openpbr_eval(bsdf,basis*sun)*max(0.,dot(s.normal,sun))*shadow;
  let horizon=smoothstep(-.24,.22,reflect(-v,s.coat_normal).y);
  let sky=mix(vec3f(.026,.044,.042),vec3f(.40,.57,.66),horizon);
  let fresnel=.028+.972*pow(1.-saturate(dot(s.coat_normal,v)),5.);
  return key*vec3f(3.7,3.22,2.54)+bsdf.base_darkening*s.base_color*ao*
    (.55+.20*gn.y)*vec3f(.75,.90,1.)+sky*fresnel*water*ao;
}
