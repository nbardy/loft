{{FOLIAGE}}

struct MarshEmitter { pos_rad:vec4f, end_type:vec4f, col_pow:vec4f, cfg:vec4f }
@group(1) @binding(1) var<storage,read> SceneLights:array<MarshEmitter>;
@group(1) @binding(2) var<storage,read> GuardianSolid:array<f32>;

// Gradient and signed radius of the sculpt's ellipsoids, in its Y-up frame.
fn tract_shell(p:vec3f,center:vec3f,radii:vec3f) -> vec4f {
  let q=(p-center)/radii;
  let g=q/radii;
  let k=max(length(g),1e-5);
  return vec4f(g/k,(dot(q,q)-1.0)/(.0001+2.0*k));
}
fn join_shell(a:vec4f,b:vec4f) -> vec4f {
  let h=saturate(.5+.5*(b.w-a.w)/.52);
  return vec4f(mix(b.xyz,a.xyz,h),mix(b.w,a.w,h)-.52*h*(1.0-h));
}
fn canopy_normal(world:vec3f) -> vec3f {
  let p=(world+vec3f(0,.21,0))/.12;
  let back=tract_shell(p,vec3f(.79,3.42,-.24),vec3f(1.06,.60,.81));
  let high=tract_shell(p,vec3f(-.37,3.63,.03),vec3f(.78,.66,.88));
  let low=tract_shell(p,vec3f(1.78,2.82,.60),vec3f(.71,.59,.79));
  let brow=tract_shell(p,vec3f(.48,3.17,1.52),vec3f(.71,.44,.60));
  return normalize(join_shell(join_shell(back,high),join_shell(low,brow)).xyz+vec3f(0,1e-7,0));
}
fn marsh_leaf_material(pigment:vec3f,seed:f32,t:f32) -> LeafMaterial {
  var m={{MATERIAL}}();
  let dry=smoothstep(1.06,1.67,pigment.r/max(.015,pigment.g));
  let age=(.78+.31*t)*(.87+.24*seed);
  m.albedo_top=mix(vec3f(.026,.126,.048),vec3f(.108,.098,.031),dry)*age;
  m.albedo_bottom=mix(vec3f(.082,.193,.100),vec3f(.157,.153,.061),dry)*age;
  m.trans_tint=mix(vec3f(.71,.95,.18),vec3f(.83,.71,.105),dry);
  m.translucency=.55;
  m.normal_blend=mix(.45,.60,seed);
  return m;
}
fn marsh_hemisphere(n:vec3f) -> vec3f {
  let sky=saturate(.5+.5*n.y-.09*n.x);
  return mix(vec3f(.057,.115,.062),vec3f(.335,.442,.555),sky);
}
// Integrate the finite wick's line of sight through the baked body. The cap
// intercepts near-vertical rays, while the side glass illuminates the collar.
fn wick_visibility(p:vec3f,lamp:vec3f) -> f32 {
  let ray=p-lamp;
  let side=length(ray.xz)/max(ray.y,.00001);
  let opening=mix(.10,1.0,smoothstep(.35,.93,side));
  let lo=vec3f(f32({{X0}}),f32({{Y0}}),f32({{Z0}}));
  let hi=vec3f(f32({{X1}}),f32({{Y1}}),f32({{Z1}}));
  var vis=1.0;
  for(var j=0u;j<6u;j++) {
    let t=(f32(j)+.65)/7.0;
    let g=vec3u(clamp((lamp+t*ray-lo)/(hi-lo)*160.0,vec3f(0),vec3f(159)));
    let dist=GuardianSolid[g.x+160u*(g.y+160u*g.z)];
    vis=min(vis,smoothstep(-.008,.004,dist));
  }
  return opening*vis;
}
fn marsh_frond(s:LeafSurface,p:vec3f,view:vec3f,px:vec2f,transfer:vec3f,leaf_visibility:f32) -> vec3f {
  let key_dir=normalize(vec3f(-.336,.4812,.510)-p);
  let sh=vol_shadow_map_pcf(p,s.n_macro,key_dir,0.0,px,1.6);
  let ao=mix(.14,1.0,transfer.x);
  let sky_front=marsh_hemisphere(s.n_macro)*mix(vec3f(.16,.30,.19),vec3f(.75),transfer.x);
  // eval_leaf_ibl applies Jiménez AO to reflected diffuse itself. The opposite
  // hemisphere has its own filtered irradiance before it enters the tissue.
  let access=transfer.x;
  let occluded=multi_bounce_ao(mix(.055,.72,access*access),s.rho_d);
  // In a closed collar the back hemisphere sees adjacent green laminae.
  let reflected_sky=marsh_hemisphere(vec3f(0,1,0))*vec3f(.12,.31,.105);
  let sky_back=marsh_hemisphere(-s.n_macro)*occluded+(1.0-access)*reflected_sky;
  var c={{IBL}}(s,sky_front,sky_back,ao);
  c+={{DIRECT}}(s,view,key_dir,vec3f(3.55,3.08,2.26)*min(.10+.90*sh,.025+.975*transfer.y));
  let moon=normalize(vec3f(.86,.58,-.33));
  c+={{DIRECT}}(s,view,moon,vec3f(.66,1.10,1.45)*(.032+.968*transfer.z));
  let lamp=SceneLights[0]; let ray=lamp.pos_rad.xyz-p;
  let d2=dot(ray,ray); let range2=lamp.pos_rad.w*lamp.pos_rad.w;
  if d2<range2 {
    let window=1.0-d2*d2/(range2*range2);
    let radiance=lamp.col_pow.rgb*(12.0*lamp.col_pow.w)*window*window/(d2+.00065);
    var lit=s;
    lit.tau_d*={{TRANSMISSION}}();
    c+={{DIRECT}}(lit,view,ray*inverseSqrt(max(d2,1e-10)),radiance*leaf_visibility*wick_visibility(p,lamp.pos_rad.xyz));
  }
  return c;
}
