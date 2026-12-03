{{TRACE}}
{{STUDY}}
{{MOSS}}
{{GRANITE}}
{{WET}}
@group(1) @binding(2) var DfgLut:texture_2d<f32>;

fn marsh_substrate(p:vec3f,n:vec3f,v:vec3f,sun:vec3f,sh:f32,ao:f32,platform:f32)->vec3f {
  let fp=max(.00045,distance(frame.eye.xyz,p)*.00068);
  let moisture=grain3(p*10.)+.26*grain3(p*31.);
  let growth=smoothstep(.37,.84,n.y*.39+.70*moisture-.37*platform+.13*(grain3(p*82.)-.5));
  // The top face of the dais uses its horizontal chart.
  let stone=weathered_coastal_granite(p.xzy,n.xzy,fp);
  var substrate=stone;
  substrate.normal=stone.normal.xzy;
  substrate.base_color*=vec3f(.29,.39,.44);
  if growth>.02 {
    let moss=moss_material(p,n,fp,0u);
    substrate.base_color=mix(substrate.base_color,moss.base_color*vec3f(.89,.91,.72),growth);
    substrate.normal=normalize(mix(substrate.normal,moss.normal,growth));
    substrate.roughness=mix(stone.roughness,moss.roughness,growth);
  }
  return soaked(substrate,n,v,sun,sh,ao,(.60+.33*platform)*(1.-.85*growth));
}
