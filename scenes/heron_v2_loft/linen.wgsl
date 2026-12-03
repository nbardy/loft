{{PCF}}
{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{SURFACE}}
{{CLOTH}}
{{WOVEN}}

fn habit_linen(p:vec3f,n:vec3f,v:vec3f,l:vec3f,occ:vec4f)->vec3f {
  let t=openpbr_frame(n,vec3f(0,1,.01));
  let chart=vec3f(atan2(p.z+.016,p.x)*.085,p.y,0.);
  let fp=max(.00002,max(length(dpdx(p)),length(dpdy(p))));
  let s=cs_linen(chart,vec3f(0,0,1),fp);
  let local=transpose(t);
  let wo=local*v; let wi=local*l;
  let sheen=woven_ltc(wo,wi,.59).x;
  let moon=max(wi.z,0.)*min(occ.y,occ.z);
  return s.base_color*(vec3f(.24,.27,.31)*occ.x+moon*vec3f(.64,.80,1.02))+
         min(sheen,1.)*.26*vec3f(.92,.83,.67)*moon;
}
