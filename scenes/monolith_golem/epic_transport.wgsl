{{STORAGE}}
{{CORE}}
{{LATTICE}}
{{GRAD}}
{{SPECTRA}}
{{MICRO_FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{MICRO_SURFACE}}
{{STUDY}}
{{OBSERVATION_TYPE}}
{{OBSERVER}}
{{GRANITE}}
{{CUT}}
{{MATERIAL}}
{{MOLTEN}}
{{ORBITAL}}
{{GEOMETRY}}
{{CALDERA}}
@group(1) @binding(0) var<storage,read> ActingParts:array<ActingPart>;
@group(1) @binding(1) var<storage,read> MotionKeys:array<vec4f>;
@group(1) @binding(2) var<storage,read> ContinuumBank:array<ContinuumRow>;
fn continuum_load(i:u32)->ContinuumRow{return ContinuumBank[i];}

@vertex fn vs_epic(@builtin(vertex_index)i:u32)->@builtin(position) vec4f {
  return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
struct Lens { o:vec3f, d:vec3f, pitch:f32 }
fn camera_ray(pixel:vec2f)->Lens {
  let t=frame.eye.w;let tick=u32(clamp(round(t*96.),0.,768.));
  let hips=MotionKeys[tick*32u].xyz;
  let pivot=smoothstep(2.32,3.48,t);let inhale=smoothstep(3.35,3.91,t);
  let roar=smoothstep(3.90,4.37,t);let guard=smoothstep(5.00,5.53,t);let wide=smoothstep(6.52,7.79,t);
  var centre=hips;
  if tick<231u {
    let a=min(154u,77u*(tick/77u));let b=min(a+77u,230u);
    let rail=mix(MotionKeys[32u*a].xyz,MotionKeys[32u*b].xyz,f32(tick-a)/f32(b-a));
    centre=mix(MotionKeys[230u*32u].xyz,rail,.77);
  }
  let yaw=.42-.17*smoothstep(0.,2.4,t)-.17*pivot-.20*wide;
  let radius=7.23-.28*smoothstep(0.,2.4,t)-1.03*pivot-1.13*inhale-1.82*roar+2.24*guard+2.56*wide;
  let impact=bands().z;
  let tremor=impact*(1.-smoothstep(2.34,2.70,t)+smoothstep(5.25,5.55,t)*(1.-wide));
  let look=vec3f(centre.x-.115,1.29+.27*pivot+.48*inhale+.12*roar-.25*guard-.22*wide,centre.z+.36+.49*pivot);
  let o=vec3f(look.x+radius*sin(yaw)+.014*tremor*sin(t*107.+.7),
     1.04+.19*smoothstep(0.,2.35,t)-.51*pivot+.41*roar-.15*wide+.018*tremor*cos(93.*t),
     look.z+radius*cos(yaw));
  let f=normalize(look-o);let right=normalize(cross(f,vec3f(0,1,0)));let up=cross(right,f);
  let uv=(pixel-.5*vec2f(frame.size.xy))*vec2f(1,-1);
  let pitch=.57349/f32(frame.size.y);
  return Lens(o,normalize(f+pitch*(right*uv.x+up*uv.y)),pitch);
}
struct Finish { a:vec3f, n:vec3f, r:f32, e:vec3f }
fn finish(p:vec3f,n:vec3f,v:vec3f,id:u32,w:f32)->Finish {
  if id==LAND {
    let grain=grain3(13.*p);let slope=vec3f(grain3(13.*p+.09)-grain,0.,grain3(13.*p-.13)-grain);
    return Finish(ground_color(p,w),normalize(n+.24*slope*(1.-smoothstep(.01,.05,w))),.94,vec3f(0));
  }
  let q=local(p,id);let a=bands();let heat=a.y;
  if id>=EYES {
    return Finish(vec3f(.009,.003,.001),n,.29,roar_radiance(molten_eye(q,w,.12,id-EYES),heat));
  }
  let rot=ActingParts[id].rotation;let inv={{CONJUGATE}}(rot);
  let ln={{ROTATE}}(inv,n);let fp=continuum_fp_from_cone(w,ln,{{ROTATE}}(inv,v));
  let seed=seed_of(id);let scale=scale_of(id);let depth=max(0.,-base_field(p,id));
  var s=granite_obsidian(q,ln,{{ROTATE}}(inv,vec3f(0,-1,0)),fp,seed,scale,depth);
  // Only the mineral host carries pale quartz contacts and a broad dry lobe.
  let host=smoothstep(.010,.028,dot(s.albedo,vec3f(.2126,.7152,.0722)));
  let fabric=grain3(q*57.+2.3*grain3(q*21.));
  let crystal=grain3(q*196.+3.7*fabric);
  let grains=(.64*(fabric-.5)+.73*(crystal-.5)*(1.-smoothstep(.002,.009,w)));
  s.albedo*=mix(1.,1.32+grains,host);
  s.roughness=mix(s.roughness,max(s.roughness,.56+.16*fabric),host);
  var emit=vec3f(0.);
  if id==HEAD && q.z>.11 {
    var m:ContinuumMacroState;m.albedo_mean=s.albedo;m.macro_normal_ws=s.normal;m.r_base=s.roughness;
    emit=heat_fracture(q,ln,fp,orbital_fissures(q),min(1.,.16+.90*a.x+.17*a.z),&m);
    s.albedo=m.albedo_mean;s.normal=m.macro_normal_ws;s.roughness=m.r_base;
  }
  if id==HEAD {
    // The return wall of the opened SDF mouth recedes behind the mineral lip.
    let jaw=ActingParts[HEAD].controls.z;
    let throat=(1.-smoothstep(.18,.315,abs(q.x)))*(1.-smoothstep(.09,.24,abs(q.y+.28+.40*jaw)))
      *(1.-smoothstep(.21,.39,q.z))*smoothstep(-.14,.07,q.z)*smoothstep(.045,.225,jaw);
    let ore=noise_at(q*21.);
    let fold=.5+.5*sin(69.*q.y+4.9*sin(12.*q.x)+8.*ore);
    let core=1.-smoothstep(.07,.19,length(vec2f(q.x,1.55*(q.y+.28+.4*jaw))));
    let radiance=(.16+.92*fold*fold)*(.28+.96*ore)*(1.-.84*core);
    emit+=throat*roar_radiance(vec3f(.97,.28,.012)*radiance,heat);
    emit.b+=.013*throat*radiance*heat;
  }
  let cut=fracture_cut(q,scale,seed);
  let fissure=(1.-smoothstep(.012,.048,abs(cut.across)/scale))*smoothstep(.004,.044,depth/scale);
  emit+=a.z*fissure*vec3f(2.2,.19,.024);
  return Finish(s.albedo,normalize({{ROTATE}}(rot,s.normal)),s.roughness,emit);
}
fn near_light(p:vec3f,n:vec3f)->vec3f {
  let h=ActingParts[HEAD].center_radius.xyz+{{ROTATE}}(ActingParts[HEAD].rotation,vec3f(0,-.10,.51));
  let l=h-p;let r2=dot(l,l);return vec3f(.22,.018,.003)*bands().y*max(0.,dot(n,l*inverseSqrt(max(.001,r2))))/(.115+r2);
}
fn shadow(p:vec3f,n:vec3f,l:vec3f,id:u32)->f32 {
  if dot(n,l)<=0. {return 0.;}
  return f32(trace_scene(p+.002*n,l,16.,false,id).id==AIR);
}
fn direct(p:vec3f,s:Finish,v:vec3f,part_id:u32,ng:vec3f)->vec3f {
  let f=transpose(continuum_surface_frame(s.n));let view=f*v;
  let key=shadow(p,ng,KEY,part_id);let rim=shadow(p,ng,RIM,part_id);
  if part_id==LAND {
    // The porous ash covers the glassy substrate. Its broad sky reflection is
    // integrated by the return paths, leaving the diffuse key and rim here.
    return s.a*(vec3f(.18,.20,.25)+key*max(0.,dot(s.n,KEY))*vec3f(1.78,1.47,1.14)
              +rim*max(0.,dot(s.n,RIM))*vec3f(.41,.60,.91));
  }
  // Finite angular lights broaden the analytic GGX highlights on chilled glass.
  let k=continuum_fast_far_brdf(view,f*KEY,s.a,max(.27,s.r),vec3f(.042));
  let r=continuum_fast_far_brdf(view,f*RIM,s.a,max(.24,s.r),vec3f(.042));
  let front=normalize(vec3f(-.17,.44,.88));
  let bounce_fill=s.a*vec3f(.69,.73,.83)*(.26+.74*max(0.,dot(s.n,front)));
  return bounce_fill+key*max(0.,dot(s.n,KEY))*k*vec3f(6.1,5.10,4.12)+
    rim*max(0.,dot(s.n,RIM))*r*vec3f(2.8,4.3,6.8)+near_light(p,s.n)*s.a+s.e;
}
fn returned_light(o:vec3f,d:vec3f,skip:u32)->vec3f {
  let hit=trace_scene(o,d,16.,false,skip);
  if hit.id==AIR {return environment(d);}
  let p=o+d*hit.t;var n=hit.n;var a=vec3f(.055,.061,.069);
  if hit.id==LAND {a=ground_color(p,.08);}
  if hit.id==HEAD {n=geom_normal(p,HEAD);}
  if hit.id>=EYES && hit.id<LAND {return roar_radiance(molten_eye(local(p,hit.id),.025,.12,hit.id-EYES),bands().y);}
  let direct_return=shadow(p,n,KEY,hit.id)*max(0.,dot(n,KEY))*vec3f(1.93,1.62,1.31);
  return a*(direct_return+environment(n)*.42+near_light(p,n));
}
fn bad(x:vec3f)->bool{return any((bitcast<vec3u>(x)&vec3u(0x7f800000u))==vec3u(0x7f800000u));}
fn expose(pixel:vec2f,count:u32,stratum:u32)->vec4f {
  if {{DIAGNOSTIC}}()>.5 && {{DIAGNOSTIC}}()<1.5 {return vec4f(0);}
  let lens=camera_ray(pixel);let o=lens.o;let d=lens.d;
  let h=trace_scene(o,d,72.,true,AIR);let p=o+h.t*d;
  if {{DIAGNOSTIC}}()>1.5 {return vec4f(vec3f(f32(h.id==HEAD)),1.);}
  let sky=ash_sky(o,d);
  var land=vec4f(sky,100.);
  if h.id>=LAND {land=landscape(o,d,h.t,sky);}
  var light=land.rgb;
  if h.id!=AIR && h.t<land.a {
    var n=h.n;if h.id<LAND {n=geom_normal(p,h.id);}
    let s=finish(p,n,-d,h.id,max(.00016,h.t*lens.pitch));
    light=direct(p,s,-d,h.id,n);
    let frame_n=continuum_surface_frame(s.n);
    let reflected=reflect(d,s.n);let gloss=continuum_surface_frame(reflected);
    let f0=select(.042,.012,h.id==LAND);
    let fres=f0+(max(f0,1.-s.r)-f0)*pow(1.-clamp(dot(-d,s.n),0.,1.),5.);
    var indirect=vec3f(0.);
    // Stratify diffuse and rough reflection separately. Shared azimuth keeps
    // adjacent pixels coherent as the polished panels move through the rim.
    for(var i=0u;i<count;i++){
      let j=i/2u;let v=(f32(j)+.5)/f32(count/2u);
      let phi=2.399963*f32(j)+1.5707963*f32(stratum)+.79;
      let hemi=vec3f(sqrt(v)*cos(phi),sqrt(v)*sin(phi),sqrt(1.-v));
      let spec=(i&1u)==1u;
      var l=frame_n*hemi;var weight=s.a*(1.-fres);
      if spec {l=normalize(gloss*vec3f(s.r*s.r*hemi.xy,hemi.z));weight=vec3f(fres);}
      if dot(n,l)>0. {indirect+=weight*returned_light(p+.002*n,l,h.id);}
    }
    light+=2.*indirect/f32(count);
    let fog=1.-exp(-max(0.,h.t-2.)*.021);
    light=mix(light,ash_sky(o,d),fog);
  }
  light+=scatter(o,d,min(h.t,land.a),ActingParts[HEAD].center_radius.xyz,bands().y)+embers(o,d,min(h.t,land.a),lens.pitch);
  // Catch invalid f32 before half-float storage, then propagate one reserved sentinel to film.
  if bad(light) || any(abs(light)>vec3f(65504.)) {return vec4f(65504.,0.,65504.,1.);}
  return vec4f(light,h.t);
}


@fragment fn fs_epic(@builtin(position)pixel:vec4f)->@location(0) vec4f {
  if {{DIAGNOSTIC}}()>.5 {return expose(pixel.xy,2u,0u);}
  let pattern=array(vec2f(-.375,-.125),vec2f(.125,-.375),vec2f(-.125,.375),vec2f(.375,.125));
  let count=max(2u,u32(round({{SAMPLES}}()))/4u);
  var hdr=vec4f(0.);
  for(var s=0u;s<4u;s++){
    let tap=expose(pixel.xy+pattern[s],count,s);
    if all(tap.rgb==vec3f(65504.,0.,65504.)) {return tap;}
    hdr+=.25*tap;
  }
  return hdr;
}
