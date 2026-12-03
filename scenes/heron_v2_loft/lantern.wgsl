{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{SURFACE}}
{{MOSS_STUDY}}
{{GLINTS}}
@group(2) @binding(2) var DfgLut: texture_2d<f32>;
{{STUDIO_LOCAL}}
struct Fitting { p0:vec4f,p1:vec4f,p2:vec4f,p3:vec4f,profile:vec4f,tint:vec4f }
@group(1) @binding(2) var<storage,read> MeshSweeps:array<Fitting>;
@group(1) @binding(3) var<storage,read> VolBase:array<f32>;
const PITCH=vec3f(.157,.111,.246)/128.;
fn bone_distance(p:vec3f)->f32 {
  let g=clamp((p-vec3f(-.107,.163,-.038))/PITCH-.5,vec3f(0),vec3f(126.9999));
  let a=vec3u(g); let f=fract(g);var sum=0.;
  for(var z=0u;z<2u;z++){for(var y=0u;y<2u;y++){for(var x=0u;x<2u;x++){
    let o=vec3u(x,y,z);let w=select(1.-f,f,o==vec3u(1));let q=a+o;
    sum+=w.x*w.y*w.z*VolBase[q.x+128u*(q.y+128u*q.z)];
  }}}
  return sum;
}
fn cortical_normal(p:vec3f,voxel:bool,fallback:vec3f)->vec3f {
  let pitch=select(vec3f(.00045),PITCH*1.2,voxel);var g=vec3f(0);
  for(var i=0u;i<3u;i++){
    var delta=vec3f(0);delta[i]=pitch[i];
    if voxel {g[i]=bone_distance(p+delta)-bone_distance(p-delta);}
    else {g[i]={{JAW}}(p+delta)-{{JAW}}(p-delta);}
  }
  g/=pitch;
  return select(fallback,g*inverseSqrt(max(dot(g,g),1e-12)),dot(g,g)>1e-12);
}
@fragment
fn fs_sanctuary(in: LocalVertex) -> @location(0) vec4<f32> {
  let px = vec2<i32>(in.pos.xy);
  let hdr = textureLoad(hdr_tex, px, 0);
  if {{AOV_MODE}}u == 1u { return hdr; }
  let z = ll_depth(px);
  if z == 0.0 { return hdr; }

  let view = -loft_ray(in.pos.xy);
  let p = frame.eye.xyz - view*z;
  let limit = vec2<i32>(textureDimensions(vis_tex)) - 1;
  let tx=ll_tangent(p,z,px,vec2i(1,0),limit);
  let ty=ll_tangent(p,z,px,vec2i(0,1),limit);
  let cr=cross(tx,ty);
  var n = view;
  if dot(cr,cr) >= 1e-18 { n = normalize(cr) * select(-1.0, 1.0, dot(cr,view) >= 0.0); }
  let c = max(hdr.rgb, vec3<f32>(0));
  let id=textureLoad(vis_tex,px,0).x;
  let family=id>>16u; let index=id&65535u;
  let field_bone=family==0x7777u && all(p>vec3f(-.107,.163,-.038)) && all(p<vec3f(.050,.274,.208));
  let bone=field_bone || (id>>24u)==0u;
  var albedo=clamp(c/(.28+c),vec3f(.055),vec3f(.72));
  var conductor=false;
  var spec_weight=vec3f(.11);
  if family==0x777bu {
    // Dyed weave absorbs a larger fraction of incident amber than bare cortical bone.
    albedo*=select(vec3f(.39,.39,.45),vec3f(.67,.49,.42),index==3u);
    if index==3u {albedo=max(albedo,vec3f(.036,.029,.076));}
    if index>=10u {albedo*=1.25;spec_weight=vec3f(.14,.16,.19);}
    if index==4u || index==9u {albedo*=.60;}
  } else if family==0x7779u {
    let fitting=MeshSweeps[index]; let metal=round(abs(fitting.profile.w))==1.;
    if index==0u {
      albedo=vec3f(.026,.018,.014);spec_weight=vec3f(.17);
    } else if metal {
      albedo=fitting.tint.rgb*.36;
      conductor=true;
      spec_weight=fitting.tint.rgb;
    } else {albedo=mix(albedo,fitting.tint.rgb,.62);}
  } else if bone {
    n=cortical_normal(p,field_bone,n);
    albedo={{PIGMENT}}(p)*.82;
    spec_weight=vec3f(.12);
  }
  var base_hdr=hdr.rgb;
  let kind_id=id>>24u;
  if kind_id==3u {
    // Open marsh is drowned peat, not masonry: the moss chart is a mm-scale stone texture and
    // tiled the 18 m floor in chartreuse blotches. Keep only decimetre-scale reed litter and a
    // thin, broken water film whose sheen borrows the mist colour, so the fog keeps the floor.
    let litter=moss_bank(p.xz*95.+vec2f(17.,-9.)).x;
    let silt=smoothstep(-.35,.75,litter);
    let peat=hdr.rgb*mix(vec3f(.86,.90,.96),vec3f(1.05,1.03,.90),silt);
    let nv=saturate(dot(n,view));
    let film=.30+.34*(1.-silt);
    var bog=openpbr_defaults();
    bog.base_color=albedo; bog.coat_ior=1.333;
    bog.coat_weight=film; bog.coat_darkening=.92;
    let sky=smoothstep(-.12,.50,reflect(-view,n).y)*vec3f(.040,.062,.080);
    base_hdr=peat*op_coat_darkening(bog,DfgLut,nv)+film*sky*op_coat_fresnel(bog,nv);
    albedo=albedo*.70;
    spec_weight=vec3f(.06)+film*.18;
  } else if kind_id>=1u && kind_id<=2u {
    let mm=p.xz*1000.+p.y*vec2f(310.,680.);
    let bank=moss_bank(mm);
    let cover=smoothstep(.13,.66,bank.x)*(.26+.74*saturate(n.y));
    let wet=(1.-cover)*(.54+.38*saturate(n.y));
    var stone=openpbr_defaults();
    stone.base_color=albedo; stone.coat_ior=1.333;
    stone.coat_weight=wet; stone.coat_darkening=.92;
    let nv=saturate(dot(n,view));
    let velvet=mix(vec3f(.033,.058,.022),vec3f(.13,.163,.062),saturate(bank.x));
    let moss=velvet*(.35+.55*saturate(n.y)) + vec3f(.115,.15,.072)*pow(1.-nv,3.);
    let sky=smoothstep(-.12,.50,reflect(-view,n).y)*vec3f(.135,.19,.255);
    base_hdr=mix(hdr.rgb*op_coat_darkening(stone,DfgLut,nv)+wet*sky*op_coat_fresnel(stone,nv),moss,cover*.78);
    // Sparse exposed mica shares the stone chart. Depth-aware tangents exclude neighbouring silhouettes.
    let local=transpose(openpbr_frame(n,vec3f(1,0,0)));
    let moon=normalize(frame.sun.xyz);
    let facet=eval_glint_ggx(local*view,local*moon,mm*.001,
      tx.xz+tx.y*vec2f(.31,.68),ty.xz+ty.y*vec2f(.31,.68),.41,18.,.083,vec3f(.048));
    base_hdr+=(1.-cover)*wet*max(dot(n,moon),0.)*min(vec3f(.038),facet*.017);
    albedo=mix(albedo,velvet,cover);
    spec_weight=mix(vec3f(.11)+wet*.55,vec3f(.045),cover);
  }
  let refl = reflect(-view,n);
  let nv = max(dot(n,view),0.08);
  let jitter = fract(52.9829189 * fract(dot(vec2<f32>(px), vec2<f32>(0.06711056,0.00583715))));
  let horn_path=select(0.,{{HORN}}(p),bone);
  var lit = vec3<f32>(0);
  for (var i = in.span.x; i < in.span.y; i++) {
    let l = SceneLights[i];
    if l.pos_rad.w <= 0.0 || l.col_pow.w <= 0.0 { continue; }
    let kind = u32(round(max(l.end_type.w, 0.0)));
    let l0 = l.pos_rad.xyz - p;
    let ab = select(vec3<f32>(0), l.end_type.xyz - l.pos_rad.xyz, kind == 1u);
    let to_light = l0 + ab * clamp(-dot(l0,ab)/max(dot(ab,ab),1e-6), 0.0, 1.0);
    let d = length(to_light);
    if d >= l.pos_rad.w { continue; }
    let dir = to_light / max(d,1e-5);
    let nd = dot(n,dir);
    let wrap = select(clamp(l.cfg.y, 0.0, 0.45), 0.0, kind == 2u);
    let diff = max((nd + wrap)/(1.0 + wrap), 0.0);
    let horn=horn_path*max(-nd,0.);
    if diff==0. && horn==0. {continue;}
    let radius = select(0.03, max(l.cfg.x,0.025), l.cfg.x > 0.0);
    let rr = d / l.pos_rad.w;
    let rr2 = rr*rr;
    let win = clamp(1.0 - rr2*rr2, 0.0, 1.0);
    var atten = win*win / (d*d + radius*radius + 0.0025);
    var diffuse_gain = 1.0;
    if kind == 1u {
      diffuse_gain += 0.45 * min(length(ab) / max(d + radius,0.08), 3.0);
    } else if kind == 2u {
      let axis_len = length(l.end_type.xyz);
      let axis = select(vec3<f32>(0,-1,0), l.end_type.xyz / max(axis_len,1e-6), axis_len > 1e-6);
      let outer = clamp(l.cfg.y,-0.95,0.99);
      atten *= smoothstep(outer, mix(outer,1.0,0.35), dot(-dir,axis));
      if atten == 0.0 { continue; }
    }
    var shadow = 1.0;
    if (u32(floor(max(l.cfg.w,0.0) + 0.5)) & 1u) != 0u {
      let origin = p + n*0.008;
      let contact=ll_contact(origin,dir,min(d-radius,max(l.cfg.z,.35)),px,jitter);
      let solid=ll_vol_shadow(origin,dir,d,radius);
      // The skull blocks its own light in 3D. Limit duplicate depth-buffer occlusion on its grazing planes.
      shadow=min(solid,mix(contact,1.,select(0.,.55,bone)));
    }
    let spec = ll_specular(l0, ab, refl, n, view, nv, d, radius);
    var spec_color=spec_weight;
    if conductor {
      let half_vector=view+dir;
      let vh=saturate(dot(view,half_vector)*inverseSqrt(max(dot(half_vector,half_vector),1e-9)));
      spec_color=4.6*op_f82_fresnel(spec_weight,vec3f(.98,.81,.52),vh);
    }
    let brdf = albedo * (diff*diffuse_gain*0.31830989) + spec_color*(spec*max(nd,0.0));
    lit += max(l.col_pow.rgb, vec3<f32>(0)) * l.col_pow.w * atten * shadow*(brdf+horn*vec3f(.79,.32,.078)*.15);
  }
  return vec4<f32>(max(base_hdr + lit, vec3<f32>(0)), hdr.a);
}
