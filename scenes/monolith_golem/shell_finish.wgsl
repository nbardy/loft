// Flakes break away on one bank of each joint. Preserve the donor's rough
// mineral islands and apply the polish before Continuum folds slope variance.
fn shell_finish(p: vec3f, n: vec3f, fp: MaterialFootprint, seed: u32, m: ptr<function,ContinuumMacroState>) {
  let d = (*m).d_seam_m;
  let face = glass_grit(6.4*p,seed+83u);
  let flake = smoothstep(.38,.74,face)*exp(-abs(d)*7.);
  let wave = 164.*d + 6.*face;
  let lip = exp(-abs(d)/.005);
  let band = continuum_band_gain(fp.width_m,26.,62.);
  let across = cross(n,(*m).seam_tangent);
  let slope = flake*band*{{OBS_SLOPE}}(wave) + .18*lip*sign(d)*band;
  (*m).macro_normal_ws = normalize((*m).macro_normal_ws - slope*across);
  (*m).r_base = max((*m).r_base,{{OBS_ROUGH}}(face,wave,lip));
  (*m).albedo_mean = mix((*m).albedo_mean,{{OBS_ALBEDO}}(flake,wave,lip),.34);
}
