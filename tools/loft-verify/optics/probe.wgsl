//@import "../../../stdlib/materials/glass.wgsl" as gl
//@import "../../../stdlib/materials/edge_optics.wgsl" as eo
//@import "../../../stdlib/post/light_wrap.wgsl" as lw
@group(2) @binding(0) var<storage, read_write> values: array<vec4f>;

@compute @workgroup_size(64)
fn probe(@builtin(global_invocation_id) gid: vec3u) {
  let j = gid.x;
  let u = (f32(j)+.5)/65536.;
  let xi = vec3f(fract(f32(j)*.618034),u,fract(f32(j)*.41421356));
  let n = vec3f(0.,0.,1.);
  let t = vec3f(1.,0.,0.);
  let b = vec3f(0.,1.,0.);
  let wo = normalize(vec3f(.35,-.2,.914877));
  let a = vec2f(.3,.55);
  let s = gl::sample_glass_bsdf(wo,1.,1.5,a,1u,xi);
  let e = gl::sample_glass_bsdf(n,1.5,1.,vec2f(1.),1u,xi);
  let i = s.wi;
  let p = gl::pdf_glass_bsdf(wo,i,1.,1.5,a);
  let f = gl::eval_glass_bsdf(wo,i,1.,1.5,a,0u);
  let flip = vec3f(1.,-1.,-1.);
  let rev = gl::eval_glass_bsdf(i*flip,wo*flip,1.5,1.,a,0u);
  let k = j*8u;
  values[k] = vec4f(f32(s.event),s.weight,s.prob,p);
  values[k+1u] = vec4f(f,rev,i.z,f32(e.event));
  let bk = GlassSellmeierCoeffs(vec3f(1.03961212,.231792344,1.01046945),0.,vec3f(.00600069867,.0200179144,103.560653),0.);
  let nm = gl::glass_hero_wavelength_nm(u);
  let nb = gl::glass_sellmeier_ior(bk,nm);
  let nk = eo::edge_gulbrandsen_nk_scalar(.999*u,f32(j%5u)*.25);
  values[k+2u] = vec4f(nb.ior,gl::glass_cauchy_ior(1.5168,64.17,nm),
    eo::edge_conductor_fresnel(1.,nk.x,nk.y),eo::edge_conductor_fresnel(u,.18,3.));
  let sigma = vec3f(.35,1.4,3.5);
  let beer = gl::glass_beer_lambert(sigma,2.7);
  let split = gl::glass_beer_lambert(sigma,u*2.7)*gl::glass_beer_lambert(sigma,(1.-u)*2.7);
  let slab = gl::glass_incoherent_slab(vec3f(u),beer);
  values[k+3u] = vec4f(abs(beer-split),slab.transmittance.x+slab.reflectance.x);
  let op = EdgeShapeOp(vec4f(10.,0.,0.,0.),1u,0u,0u,0u);
  let rd = vec3f(sqrt(.99),0.,-.1);
  let x = eo::edge_ray_cone_footprint(a,n,t,b,rd,.001,op,1.,.25);
  let y = eo::edge_ray_cone_footprint(a,n,t,b,rd.yxz,.001,op,1.,.25);
  let tok = eo::edge_toksvig_footprint(a,n,t,b,vec3f(0.),.01,.25);
  values[k+4u] = vec4f(x.trace_added/y.trace_added,tok.trace_added,
    lw::lw_decode_depth(.05,0.,.1,0.,1u),lw::lw_decode_depth(0.,0.,.1,0.,1u));
  let eta = gl::glass_cauchy_ior(1.7847,25.76,nm);
  let enter = gl::glass_snell_fresnel(.5,1.,eta);
  let leave = gl::glass_snell_fresnel(cos(1.04719755-acos(enter.cos_t)),eta,1.);
  let deviation = acos(leave.cos_t);
  values[k+5u] = vec4f(gl::glass_spectral_weight_ee(nm)*(1.-enter.fresnel)*(1.-leave.fresnel),deviation);
  let critical = bitcast<f32>(bitcast<u32>(.74535599f)-1u+2u*(j%2u));
  let smoothExit = gl::sample_glass_bsdf(n,1.5,1.,vec2f(0.),0u,xi);
  values[k+6u] = vec4f(f32(gl::glass_snell_fresnel(critical,1.5,1.).is_tir),
    gl::glass_snell_fresnel(inverseSqrt(3.25),1.,1.5).fresnel,smoothExit.weight,
    f32(gl::sample_glass_bsdf(n,1.,1.000005,a,0u,xi).event));
  // A parallel pencil 1 mm off axis through the same two spheres as
  // prism_lens. Measure focus from the back vertex, not the centre.
  let front = vec3f(.001,0.,sqrt(.85*.85-.001*.001)-.62);
  let lensIn = gl::glass_refract_dir(n,normalize(front+.62*n),1.,nb.ior);
  let local = front-.62*n;
  let d = dot(local,lensIn.wt);
  let back = front+lensIn.wt*(sqrt(d*d+.85*.85-dot(local,local))-d);
  let lensOut = gl::glass_refract_dir(-lensIn.wt,normalize(.62*n-back),nb.ior,1.);
  let focus = back.x*lensOut.wt.z/lensOut.wt.x-back.z-.23;
  let pane = gl::glass_refract_dir(vec3f(-.6,0.,.8),n,1.,eta);
  let offset = .135*(.75-pane.wt.x/pane.cos_t);
  let swapped = gl::pdf_glass_bsdf(wo.yxz,i.yxz,1.,1.5,a.yx);
  let near = gl::sample_glass_bsdf(wo,1.,1.0001,a,1u,xi);
  let nearP = gl::pdf_glass_bsdf(wo,near.wi,1.,1.0001,a);
  values[k+7u] = vec4f(focus,offset,abs(swapped-p)/max(p,1e-6),abs(nearP-near.prob)/max(near.prob,1e-6));
}
