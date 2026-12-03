{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{SURFACE}}
{{WOOD}}
{{PLUM_STUDY}}
{{CLOTH}}
{{SWEEP}}
@fragment fn fs_fittings(in:SweepVert)->SweepFrag {
  let row=MeshSweeps[in.id]; let mat=u32(round(abs(row.prof_mat.w)));
  let vis=vec2u(0x77790000u|in.id,bitcast<u32>(distance(in.p,frame.eye.xyz)));
  let n=msw_unit(in.n,vec3f(0,1,0)); let v=normalize(frame.eye.xyz-in.p); let l=normalize(frame.sun.xyz);
  if {{AOV_MODE}}u==1u {return SweepFrag(vec4f(n*.5+.5,1),vis);}
  let col=row.color_rm.rgb;
  if mat==4u {return SweepFrag(vec4f(col*(2.55+.25*cos(in.uv.y+in.uv.x*5.)),1),vis);}
  let sh=vol_shadow_map_pcf(in.p,n,l,.00065,in.clip.xy,4.);
  let nl=max(dot(n,l),0.); let r=reflect(-v,n);
  let h=msw_unit(l+v,n); let nh=max(dot(n,h),0.);
  let grit={{GRAIN}}(in.p*310.+vec3f(13.,17.,0.));
  let gold=smoothstep(1.4,2.2,col.r/max(.012,col.b));
  let bands=1.-smoothstep(.13,.58,abs(r.y-.42));
  var c=col*(vec3f(.34,.34,.40)+vec3f(.78,1.01,1.31)*nl*sh);
  if in.id==0u {
    let pos=vec3f(.006*in.uv.y,.60*in.uv.x,0.);
    let fp=max(length(dpdx(in.p)),length(dpdy(in.p)));
    let wood=wood_finish(2u,pos,vec3f(0,0,1),fp);
    let oil=wood.coat*(.3+.7*bands);
    c=wood.base_color*vec3f(.14,.17,.20)*(.42+nl*sh)+oil*vec3f(.28,.30,.33);
  } else if in.id==9u {
    let pos=vec3f(in.uv.x*.073,(in.uv.y/MSW_TAU-.5)*.044,0);
    let fp=max(length(dpdx(in.p)),length(dpdy(in.p)));
    let leather=cs_hide(pos,vec3f(0,0,1),fp);
    c=leather.base_color*(.46+nl*sh)+leather.coat*pow(nh,29.)*sh;
  } else if mat==1u {
    let patina=smoothstep(.40,.76,grit)*gold;
    let alloy=mix(col*(.88+grit*.28),vec3f(.103,.095,.049),patina*.56);
    let bank=vec3f(.12,.16,.24)+vec3f(.52,.68,.83)*bands*bands+vec3f(.27,.14,.066)*max(-r.y,0.);
    let flash=pow(nh,mix(88.,29.,grit))*sh*nl*3.3;
    c=op_f82_fresnel(alloy,mix(vec3f(.82,.81,.77),vec3f(.99,.79,.41),gold),saturate(dot(n,v)))*(bank+vec3f(.86,1.08,1.38)*flash+nl*sh*.34);
  } else if mat==2u {
    // Negative chart X keeps the toe on the scute side of the keratin study.
    let arc=row.p0_r0.w*in.uv.y;
    let length_m=distance(row.p0_r0.xyz,row.p3_tw.xyz);
    let local=vec3f(-.11+arc,length_m*in.uv.x,0);
    let fp=max(.00002,max(length(dpdx(in.p)),length(dpdy(in.p))));
    let shell=plum_keratin_geometry(local,vec3f(0,0,1),fp);
    c=mix(col,shell.base_color,.62)*(.49+vec3f(.78,1.01,1.31)*nl*sh);
    c+=vec3f(.09,.065,.032)*pow(nh,mix(52.,14.,shell.roughness))*nl*sh;
  }
  return SweepFrag(vec4f(c,1),vis);
}
