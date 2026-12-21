// Three samples of Planck radiance, with the red channel calibrated at 1550 K.
// Keep the temperature-dependent intensity so the same radiance lights secondary hits.
fn molten_radiance(kelvin: f32) -> vec3f {
  let lambda_nm = vec3f(610.,550.,460.);
  let c2_nm_k = 1.438777e7;
  return vec3f(1.,1.679,4.10)*(exp(c2_nm_k/(610.*1550.))-1.)/
         (exp(c2_nm_k/(lambda_nm*kelvin))-1.);
}

fn molten_eye(p: vec3f, width: f32, progress: f32, side: u32) -> vec3f {
  let time = frame.eye.w+1.73*f32(side);
  let q = p*vec3f(22.,31.,17.);
  // Advect a slow curl and the smaller crust rafts at different rates.
  let drift = vec3f(.49,-.74,.32)*time;
  let roll = grain3(q+drift);
  let folded = q+vec3f(1.7*roll,.58*roll,-1.30*roll);
  let rafts = mix(.5,grain3(2.51*folded+.34*drift),1.-smoothstep(.007,.022,width));
  let open = smoothstep(.27,.68,.62*roll+.38*rafts);
  let rim = 1.-smoothstep(.46,1.04,length(p.xy/vec2f(.107,.054)));
  // Thin cresting liquid reaches the yellow-white end of the display while
  // the larger, cooler rafts keep texture in the pools below the lids.
  let hot = (1210.+(575.+70.*progress)*open)*(.91+.09*rim)+85.*rim;
  return 1.16*molten_radiance(hot);
}

fn roar_radiance(rest: vec3f, peak: f32) -> vec3f {
  // The source area brightens at the vocal peak. The red window through
  // cooling crust changes chromaticity independently of that radiance gain.
  let spectral = molten_radiance(mix(1550.,900.,peak));
  let base = molten_radiance(1550.);
  let transmission = exp(-peak*vec3f(0.,3.9,2.));
  return rest*(1.+5.*peak)*transmission*(spectral/spectral.r)/(base/base.r);
}

fn socket_ember(p: vec3f,width: f32,side: u32,signals: vec2f) -> vec3f {
  // Closed orbital beds have zero source radiance, including secondary hits.
  let opening = max(.25*signals.x,signals.y);
  if opening<=0. { return vec3f(0); }
  // Preserve amber in the exposed centre while the colder edge reddens.
  return opening*(.46*roar_radiance(molten_eye(p,width,0.,side),.34*signals.y)
       + .58*molten_radiance(1550.)*exp(-dot(p.xy,p.xy)*290.));
}
