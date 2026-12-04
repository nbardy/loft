// Randomly shifted low-discrepancy strata: one dimension assigned each to
// lobe choice, direction, light choice and light aperture for every vertex.
fn strata(i: u32, count: u32, shift: u32) -> vec4f {
  let index = f32(i)+.5;
  return fract(vec4f(index/f32(count),index*.754877666,index*.569840296,index*.438579021)
             +vec4f(rnd(shift),rnd(shift+11u),rnd(shift+23u),rnd(shift+37u)));
}

struct Scatter { d: vec3f, weight: vec3f, specular: bool, roughness: f32 }

fn studio_sample_bsdf(ng: vec3f, n: vec3f, albedo: vec3f, roughness: f32,
                      f0: vec3f, wo: vec3f, xi: vec4f) -> Scatter {
  let basis = openpbr_frame(n,vec3f(.8,.22,-.17));
  let v = transpose(basis)*normalize(wo+n*max(.035-dot(wo,n),0.));
  let f = op_schlick(f0,v.z);
  let ratio = clamp(op_luma(f)/max(op_luma(f+albedo),1e-5),.14,.87);
  if xi.x < ratio {
    let alpha = vec2f(max(.001,roughness*roughness));
    let h = op_vndf(v,alpha,xi.yz);
    let l = reflect(-v,h);
    let d = basis*l;
    if l.z <= 0. || dot(ng,d) <= 0. { return Scatter(d,vec3f(0),true,roughness); }
    // VNDF cancels D, NdotV, and the half-vector Jacobian against the PDF.
    let f_h = op_schlick(f0,max(dot(v,h),0.));
    return Scatter(d,f_h*op_ratio(v,l,alpha)/ratio,true,roughness);
  }
  let l = op_cosine(xi.yz);
  let d = basis*l;
  let weight = select(vec3f(0),albedo*(1.-f)/(1.-ratio),dot(ng,d)>0.);
  return Scatter(d,weight,false,roughness);
}

const STUDIO_FLAKE_ROUGHNESS: f32 = .29;

fn studio_flake_direct(host: vec3f, flake: vec3f, f0: vec3f, wo: vec3f, wi: vec3f) -> vec3f {
  let coverage = length(flake);
  if coverage == 0. { return host; }
  let basis = transpose(continuum_surface_frame(flake/coverage));
  let l = basis*wi;
  let light_share = smoothstep(.10,.35,STUDIO_FLAKE_ROUGHNESS);
  let response = light_share*continuum_smooth_ggx_lobe(basis*wo,l,STUDIO_FLAKE_ROUGHNESS,f0)*max(0.,l.z);
  return mix(host,response,coverage);
}

fn studio_sample_layered(ng: vec3f, n: vec3f, albedo: vec3f, roughness: f32,
                         flake: vec3f, f0: vec3f, wo: vec3f, xi: vec4f) -> Scatter {
  let coverage = length(flake);
  // The area fractions are also the selection probabilities, so each
  // conditional sample already carries its share of the combined response.
  if xi.x < coverage {
    return studio_sample_bsdf(ng,flake/coverage,vec3f(0),STUDIO_FLAKE_ROUGHNESS,
        f0,wo,vec4f(xi.x/coverage,xi.yzw));
  }
  return studio_sample_bsdf(ng,n,albedo,roughness,f0,wo,
      vec4f((xi.x-coverage)/(1.-coverage),xi.yzw));
}
