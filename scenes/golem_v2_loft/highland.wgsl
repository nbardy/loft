{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{SURFACE}}
{{CLAY}}
{{GRANITE}}
{{GLINT}}
{{TRACE}}

@group(1) @binding(2) var DfgLut:texture_2d<f32>;

fn wet_granite(p:vec3f,n:vec3f,v:vec3f,sun:vec3f,occ:vec4f,film:f32,basalt:vec3f,lichen:f32)->vec3f {
  let mm=(p.xy+p.z*vec2f(.39,-.28))*1000.;
  let fp=max(.00006,max(length(dpdx(p)),length(dpdy(p))));
  let clay=hand_sculpted_clay_stone(p*3.1,n,fp*3.1);
  let grain=stone_fabric(mm,3.9,1000.*fp);
  let split=mc_reconstruct_normal(p*1000.,n,vec2f(dpdx(grain.relief),dpdy(grain.relief)),vec2f(0));
  let nn=normalize(n+.59*(clay.normal-n)+.25*(split-n));
  let basis=transpose(openpbr_frame(nn,vec3f(1,0,0)));
  let view=basis*v;
  let light=basis*sun;
  var m=openpbr_defaults();
  // Cloudy blue-grey feldspar gives way to a buff slip on the worn planes.
  let veins=stone_weather(mm/52.+3.5);
  let warm=smoothstep(.02,.45,veins+.13*grain.quartz);
  let slate=mix(vec3f(.28,.42,.49),vec3f(.77,.54,.35),warm);
  let fresh=mix(basalt*.88,clay.base_color*slate,.45)+.12*grain.pigment;
  m.base_color=mix(fresh,mix(vec3f(.052,.084,.023),vec3f(.16,.18,.049),grain.quartz),lichen);
  m.roughness_x=clamp(clay.roughness+.12,.76,.92); m.roughness_y=m.roughness_x;
  m.diffuse_roughness=.86;
  // Damp porous rock darkens slightly in rain without turning into glossy plastic.
  let damp=film*(1.-.94*lichen)*smoothstep(.15,.85,n.y);
  m.coat_normal=basis*normalize(mix(nn,n,.25)); m.coat_weight=.14*damp; m.coat_darkening=.55*film*(1.-.94*lichen);
  m.coat_ior=1.333; m.coat_roughness=.48;
  let s=openpbr_prepare(m,normalize(vec3f(view.xy,max(.035,view.z))),DfgLut);
  let direct=openpbr_eval(s,light)*max(0.,light.z);
  let glints=eval_glint_ggx(view,light,mm*.001,dpdx(mm)*.001,dpdy(mm)*.001,.58,19.,.14,vec3f(.52,.50,.44));
  let mica=(.038*grain.mica+.012*grain.quartz)*min(glints,vec3f(1.4));
  let sky=vec3f(.33,.46,.60)*(.64+.28*n.y)*occ.x;
  let mirror={{SKY}}(reflect(-v,nn),sun)*(.16*m.coat_weight)*op_coat_fresnel(m,saturate(dot(v,nn)))*occ.x;
  return sky*m.base_color*s.base_darkening*s.coat_pass+mirror+
         {{KEY_COLOR}}()*occ.z*(.4+.6*occ.y)*(2.4*direct+mica*max(0.,light.z));
}

fn bed_light(p:vec3f,n:vec3f,v:vec3f,sun:vec3f,occ:vec4f)->vec3f {
  let point=p*2.3;
  let fp=max(.0001,max(length(dpdx(point)),length(dpdy(point))));
  let felt=stylized_plush_felt_moss(point,n,fp);
  let nn=normalize(mix(n,felt.normal,.48));
  let basis=transpose(openpbr_frame(nn,vec3f(1,0,0)));
  let view=basis*v;
  let light=basis*sun;
  let m=micro_to_openpbr(felt);
  let s=openpbr_prepare(m,normalize(vec3f(view.xy,max(.04,view.z))),DfgLut);
  return vec3f(.71,.61,.61)*(felt.base_color*vec3f(.28,.36,.39)*occ.x+
         {{KEY_COLOR}}()*occ.z*2.1*openpbr_eval(s,light)*max(0.,light.z));
}
