{{LOCKS}}
{{HAIR}}
{{BOTANICAL}}

@fragment fn fs_moss_lock(in:VhlVert)->VhlFrag {
  let t=in.uv.x;
  let phi=in.uv.y;
  let seed=fract(.17+.618034*f32(in.id));
  let tan=normalize(in.tangent);
  let gn=normalize(in.n);
  let v=normalize(frame.eye.xyz-in.p);
  let sun=normalize(frame.sun.xyz);
  let grooves=sin(9.*phi+1.6*sin(4.*t+seed*5.))*(1.-smoothstep(.12,.51,fwidth(phi)*1.43));
  let n=normalize(gn+.13*cross(tan,gn)*grooves);
  let vis=vec2u(0x77780000u|in.id,bitcast<u32>(distance(in.p,frame.eye.xyz)));
  if VHL_CONFIG.aov==1u { return VhlFrag(vec4f(.5*n+.5,1),vis); }
  let basis=transpose(mat3x3f(tan,normalize(cross(gn,tan)),normalize(cross(tan,cross(gn,tan)))));
  // Broken longitudinal ridges stay resolved on the broad shoulder locks.
  let streak=phi*3.4+.44*sin(7.*t+5.*seed)+.18*sin(15.*t-phi);
  let filament=cos(6.28318*streak)*(1.-smoothstep(.16,.51,fwidth(streak)));
  let uv=vec2f(.025*cos(phi)+.28*seed,.099*t+.19*seed);
  let moss=moss_analytical_maps_filtered(in.p,gn,uv,.55,max(length(dpdx(uv)),length(dpdy(uv))));
  let flecks=.69+1.65*moss.albedo.g;
  let pigment=flecks*(1.+.18*filament)*mix(vec3f(.022,.052,.021),mix(vec3f(.083,.157,.039),vec3f(.17,.136,.052),seed),smoothstep(.04,.93,t));
  var fiber=hair_defaults();
  fiber.beta_m=.43; fiber.beta_n=.48; fiber.h=.46*sin(phi);
  fiber.sigma_a=hair_sigma_from_reflectance(pigment,fiber.beta_n);
  let shadow=vol_shadow_map_pcf(in.p,n,sun,0.,in.clip.xy,2.6);
  let scattering=hair_scattering(fiber,basis*v,basis*sun);
  let lamp=vec3f(f32({{LX}}),f32({{LY}}),f32({{LZ}}))-in.p;
  let color=pigment*(.40+.16*n.y+.07*grooves)+vec3f(1.65,1.45,.90)*shadow*
    (pigment*max(dot(n,sun),0.)+.62*scattering)
    +pigment*vec3f(.0044,.0017,.00032)/(.004+dot(lamp,lamp));
  return VhlFrag(vec4f(color,1),vis);
}
