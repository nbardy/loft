{{CLUMP_LIBRARY}}
{{NAP}}
{{TUFTS}}

const COAT_RINGS=20u;
const COAT_SIDES=28u;
const COAT_COUNT=COAT_RINGS*COAT_SIDES*6u;
fn mantle_vertex(vid:u32,shadow:bool)->VhlVert {
  let id=vid/COAT_COUNT;
  let local=vid%COAT_COUNT;
  let lock=VolHairLocks[id];
  let bed=TuftBeds[id];
  if(lock.p0_rx.w<=0.0 || (shadow && lock.p3_cfg.w<0.0) || (bed.root.w<=0.0 && local>=VHL_VERTS_PER_LOCK)){
    return VhlVert(vec4f(0,0,2,1),vec3f(0),vec3f(0,1,0),vec3f(1,0,0),vec2f(0),0,id);
  }
  if(bed.root.w<=0.0){return vhl_vertex(id*VHL_VERTS_PER_LOCK+local,shadow);}
  let quad=local/6u;
  let corner=local%6u;
  let ring=quad/COAT_SIDES+select(0u,1u,corner==2u || corner>=4u);
  let side=quad%COAT_SIDES+select(0u,1u,corner==1u || corner==2u || corner==4u);
  let t=f32(ring)/f32(COAT_RINGS);
  let angle=f32(side)*VHL_TAU/f32(COAT_SIDES);
  let f=fan_point(lock.p0_rx,lock.p1_ry,lock.p2_wv,lock.p3_cfg,bed,t,angle);
  return VhlVert(frame.view_proj*vec4f(f.p,1),f.p,f.n,f.axis,vec2f(t,angle),abs(lock.p3_cfg.w),id);
}
@vertex fn vs_mantle(@builtin(vertex_index) vid:u32) -> VhlVert {return mantle_vertex(vid,false);}
@vertex fn vs_mantle_shadow(@builtin(vertex_index) vid:u32) -> VhlVert {return mantle_vertex(vid,true);}

@fragment fn fs_mantle(v:VhlVert) -> VhlFrag {
  let id=f32(v.id);
  let t=v.uv.x;
  let phi=v.uv.y;
  let tangent=normalize(v.tangent);
  let side=normalize(v.n);
  let seed=fract(sin(id*81.145+13.0)*8652.13);
  let nap=fibre_relief(phi,t,seed);
  let groove=nap.y;
  let n=normalize(side+cross(tangent,side)*groove*0.27);
  let tag=vec2u(0x77780000u|v.id,bitcast<u32>(length(v.p-frame.eye.xyz)));
  if(VHL_CONFIG.aov==1u){return VhlFrag(vec4f(n*0.5+0.5,1),tag);}
  let sun=normalize(frame.sun.xyz);
  let mode={{VIEW_KIND}}();
  if(mode>=1.0 && mode<5.0){return VhlFrag(vec4f(tuft_curvature(mode,v.p,side,sun),1),tag);}
  let view=normalize(frame.eye.xyz-v.p);
  let h=vhl_unit_or(view+sun,n);
  let sh=vol_shadow_map_pcf(v.p,side,sun,0.0,v.clip.xy,VHL_CONFIG.shadow_soft);
  let taupe=mix(vec3f(0.100,0.074,0.054),vec3f(0.186,0.147,0.111),seed);
  let worn=smoothstep(0.42+0.28*seed,1.0,t)*(0.48+0.42*seed);
  let pigment=mix(mix(VHL_CONFIG.root,taupe,smoothstep(0.0,0.44,t)),VHL_CONFIG.tip,worn)*v.tint*(0.95+0.21*nap.x);
  let wrap=saturate((dot(n,sun)+0.18)/1.18);
  let root=mix(0.69,1.0,smoothstep(0.07,0.43,t));
  let sky=vec3f(0.27,0.37,0.45)*(0.68+0.31*n.y);
  let key={{SUN_COLOR}}()*sh*wrap;
  let rough=vhl_lobe(tangent,n,h,0.15+0.03*groove,18.0);
  let wet=vhl_lobe(tangent,n,h,-0.14,63.0)*(1.0-worn);
  let rim=pow(1.0-saturate(dot(n,view)),2.8)*saturate(dot(n,normalize(vec3f(-0.55,0.56,-0.62))));
  let color=(pigment*(sky+key)+key*(0.026*wet+pigment*0.28*rough))*root+vec3f(0.047,0.066,0.071)*rim;
  return VhlFrag(vec4f(color,1),tag);
}
