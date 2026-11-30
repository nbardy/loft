// Density in original sculpt metres. Bake the medium and the lantern's local
// visibility once. Phase is evaluated along each live view ray in mist.wgsl.
@group(1) @binding(0) var<storage,read_write> MarshAir:array<vec2f>;
@group(1) @binding(1) var<storage,read> GuardianSolid:array<f32>;
@group(1) @binding(2) var<storage,read> VolStateBuf:array<vec4u>;
fn bell(x:f32) -> f32 { return exp(-x*x); }
fn pocket(p:vec3f,c:vec3f,iw:vec3f) -> f32 { let q=(p-c)*iw; return exp(-dot(q,q)); }
fn rolling(p:vec3f,c:vec3f,shape:vec3f,turn:f32) -> f32 {
  let rel=p-c; let u=dot(rel.xy,vec2f(.92,.39)); let v=dot(rel.xy,vec2f(.39,-.92)); let z=rel.z/shape.z;
  let noise={{NOISE}}(vec3f(1.31*u+.51*v,2.36*v,z*.91));
  let x=u/shape.z+.35; let z0=z-.16-.24*v;
  let angle=turn*exp(-.74*x*x-1.23*z0*z0);
  let h=x*sin(angle)+z0*cos(angle)-.55-.19*sin(2.1*u)-.70*(noise-.5);
  return (bell(h/.19)+.35*bell((h+.32)/.10))*bell(u/shape.x)*bell(v/shape.y)*(.24+1.20*noise);
}
fn body_distance(p:vec3f) -> f32 {
  let lo=vec3f(f32({{X0}}),f32({{Y0}}),f32({{Z0}}));
  let hi=vec3f(f32({{X1}}),f32({{Y1}}),f32({{Z1}}));
  let g=vec3u(clamp((p-lo)/(hi-lo)*160.0,vec3f(0),vec3f(159)));
  return GuardianSolid[g.x+160u*(g.y+160u*g.z)];
}
fn light_path(p:vec3f,lamp:vec3f) -> f32 {
  let delta=p-lamp; let r=length(delta); let w=delta/max(r,.00001);
  let h=normalize(w.xz+vec2f(1e-6));
  let A=vec2f(cos(.345),sin(.345));
  let x=dot(A,h); let y=dot(vec2f(-A.y,A.x),h);
  let diagonal=2.0*x*y; let aperture=diagonal*diagonal;
  // At the cage radius the ray may strike one of the four curved posts or the lid.
  let postDist=min(abs(x),abs(y))*.14;
  let open=smoothstep(.010,.025,postDist)*(1.0-smoothstep(.69,.82,abs(w.y)));
  let bay=1.0-.90*smoothstep(.37,.91,dot(h,normalize(vec2f(.37,.929))));
  let band=bell((w.y-.075-.11*diagonal)/.089)+.25*bell((w.y+.13)/.060);
  let photometry=(.12+18.8*aperture*aperture*band)*open*bay;
  var visibility=1.0; var t=.019;
  for(var i=0u;i<18u&&t<r;i++) {
    let d=body_distance(lamp+w*t);
    visibility=min(visibility,smoothstep(-.001,.006,d));
    t+=clamp(.84*d,.003,.045);
  }
  return photometry*visibility/(r*r/(.12*.12)+.022);
}
@compute @workgroup_size(4,4,4) fn fill_air(@builtin(global_invocation_id) g:vec3u) {
  if VolStateBuf[0].x!=0u { return; }
  let uv=vec3f(g)/vec3f(79,39,79);
  let q=mix(vec3f(-4.5,-.92,-4.5),vec3f(4.5,3.5,4.5),uv);
  let p=vec3f(q.x,-q.z,q.y);
  let lamp=vec3f(.824,-1.416,1.495);
  let l=p-lamp;
  let coarse={{NOISE}}(p*vec3f(.58,.72,.83)+vec3f(2.7,1.6,5.2));
  let coords=vec3f(.89*p.x+.49*p.y+1.23*p.z,1.25*p.y-.19*p.x,2.9*p.z)+vec3f(.72,-.57,1.65)*(coarse-.5);
  let f={{FBM}}(coords); let body=smoothstep(.28,.675,f);
  let wind=.27*sin(.94*p.x+.67*p.y)+.92*(coarse-.5)+.34*(f-.5);
  let lip=pocket(p,vec3f(-1.60,-1.65,-.22),vec3f(.43,.87,1.55))+.83*pocket(p,vec3f(2.05,.24,-.15),vec3f(.65,.54,1.72));
  let sickle=pocket(p,vec3f(-1.69,-1.97,1.19),vec3f(.67,1.04,1.72));
  let rear=pocket(p,vec3f(-.36,.97,.79),vec3f(.42,.74,.94));
  let ground=bell((p.z+.20-wind)/(.22+.23*f)); let fold=bell((p.z-1.15-wind-.12*p.x)/.27);
  var density=(.20*body+.95*body*body)*(lip*(.30+1.38*ground)+sickle*(.11+1.37*fold)+rear*(.22+.92*fold));
  let curl=.18*sin(3.3*l.x+1.65*l.y)+.29*(coarse-.5)+.24*(f-.5);
  let sheet=bell((l.z-.24*l.x+.13*l.y-curl)/.20);
  let wisp=pocket(p,lamp+vec3f(.04,-.10,.08),vec3f(.77,1.12,1.52));
  let seam=smoothstep(.09,.45,abs(dot(l,normalize(vec3f(.91,.40,-.12))))+.4*abs(l.z));
  let filament=bell((l.z+.13+.26*l.x-.14*sin(4.2*l.x+2.6*l.y)-.18*(f-.5))/.085);
  density+=wisp*(.032+.46*sheet+.68*filament)*(.14+1.55*body)*(.018+.982*seam);
  let along=dot(l.xy,vec2f(.37,-.929)); let across=dot(l.xy,vec2f(.929,.37));
  let front=.48+.18*across+.105*sin(4.6*across+1.3*l.z)+.17*(f-.5);
  let crest=.095+.17*across+.09*sin(4.0*across)+.22*(coarse-.5);
  let aperture=smoothstep(.12,.37,length(vec2f(across,.69*l.z)));
  density+=1.25*bell((along-front)/(.067+.064*body))*bell((l.z-crest)/(.29+.09*abs(across)))*bell((across-.07)/1.22)*aperture*(.24+.93*body);
  density+=.42*bell((along-.72)/1.02)*bell(across/1.69)*bell((l.z-.08-.085*across-.15*(coarse-.5))/.60)*(.39+.98*body)*(.04+.96*aperture);
  density*=.76;
  density+=2.8*rolling(p,vec3f(-1.55,-2.52,-.36),vec3f(1.72,.39,.64),3.53)
          +2.55*rolling(p,vec3f(2.26,-1.47,-.39),vec3f(1.54,.46,.53),-3.12)
          +2.30*rolling(p,vec3f(-2.04,-2.19,.84),vec3f(1.22,.40,.54),-2.91);
  density*=1.0-.97*pocket(p,vec3f(.50,-2.12,3.07),vec3f(.77,.69,1.77));
  let world=q*.12+vec3f(0,-.21,0); let emitter=vec3f(f32({{LX}}),f32({{LY}}),f32({{LZ}}));
  let r=distance(world,emitter);
  density*=smoothstep(f32({{CLEAR_R}}),f32({{CLEAR_R}})+.024,r);
  let lee=smoothstep(.105,.55,abs(across)+.32*abs(l.z));
  let light=light_path(world,emitter)*(.26+.74*lee)*exp(-.32*length(l));
  MarshAir[g.x+80u*(g.y+40u*g.z)]=vec2f(density,density*light)*1.04/.12;
}
