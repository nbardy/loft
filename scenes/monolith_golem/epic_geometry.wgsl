// The broad phase uses the same enclosing sphere and eleven support planes as the pose pass.
const HEAD_CENTER = vec3f(-.06,2.08,.73);
const LAND = 68u;
const AIR = 69u;
struct Hit { t: f32, id: u32, n: vec3f }
fn bands() -> vec4f { return ActingParts[HEAD].planes[0]; }
fn socket(q: vec3f) -> vec3f {
  return {{EMBER_CENTER}}(u32(q.x>0.))-HEAD_CENTER;
}
fn movie_cut(q: vec3f,id: u32) -> FractureCut {
  if id==HEAD { return socket_cut(q,socket(q)); }
  return fracture_cut(q,scale_of(id),seed_of(id));
}
fn vocal_drive() -> vec2f {
  // Audio can contain low-band footfalls and chest impacts outside the vocal take.
  let t = frame.eye.w;
  return bands().xy*smoothstep(2.4,2.55,t)*(1.-smoothstep(5.12,5.4,t));
}
fn local(p: vec3f,id:u32) -> vec3f {
  return {{ROTATE}}({{CONJUGATE}}(ActingParts[id].rotation),p-ActingParts[id].center_radius.xyz);
}
fn scale_of(id:u32)->f32 {return clamp(.72*ActingParts[id].center_radius.w,.09,.52);}
fn seed_of(id:u32)->u32 {return 1u ^ continuum_hash(id*2654435761u+17u);}
fn base_field(p:vec3f,id:u32)->f32 {
  let ctl=ActingParts[id].controls;
  if id>=EYES {return {{EYE}}(local(p,id),select(-.15,.15,id>EYES));}
  if id==HEAD {
    let q=local(p,id);
    let cock=.092*bands().w*smoothstep(.01,.23,q.x)*smoothstep(.07,.19,q.y)*(1.-smoothstep(.31,.51,q.y));
    return {{HEAD}}(q+HEAD_CENTER-vec3f(0,cock,0),ctl.y,ctl.z,ctl.z);
  }
  let q=p-ActingParts[id].center_radius.xyz;
  var d:array<f32,11>;
  for(var i=0u;i<11u;i++){let plane=ActingParts[id].planes[i];d[i]=abs(dot(q,plane.xyz))-plane.w;}
  return {{COMBINE}}(max(d[0],max(d[1],d[2])),max(max(d[3],d[4]),max(d[5],d[6])),
    max(d[7],d[8]),max(d[9],d[10]),length(q)-ActingParts[id].center_radius.w,ctl.y);
}
fn field(p:vec3f,id:u32)->f32 {
  let d=base_field(p,id);
  if id>=EYES {return d;}
  let lip=select(1.,4.35,id==HEAD);
  if d>.0012 {return d/lip;}
  return fracture_step(d,lip,movie_cut(local(p,id),id).height);
}
fn geom_normal(p:vec3f,id:u32)->vec3f {
  let e=.00035;
  let a=vec3f(1,-1,-1);let b=vec3f(-1,-1,1);let c=vec3f(-1,1,-1);let d=vec3f(1);
  // Differentiate the actual implicit sum, independently of the conservative march step.
  var g=vec3f(0.);
  let dirs=array(a,b,c,d);
  for(var i=0u;i<4u;i++){let k=dirs[i];let x=p+e*k;var f=base_field(x,id);
    if id<EYES {f+=movie_cut(local(x,id),id).height;} g+=k*f;}
  return normalize(g+vec3f(0.,1e-10,0.));
}
fn trace_scene(o:vec3f,d:vec3f,limit:f32,primary:bool,ignore:u32)->Hit {
  var best=Hit(limit,AIR,vec3f(0,1,0));
  if d.y < -.0001 {let t=(-.002-o.y)/d.y;if t>.0003 && t<best.t {best=Hit(t,LAND,vec3f(0,1,0));}}
  for(var id=0u;id<PARTS;id++){
    if id==ignore {continue;}
    let bound=ActingParts[id].center_radius;
    let delta=bound.xyz-o;let along=dot(delta,d);
    if along+bound.w<.0001 || along-bound.w>=best.t {continue;}
    let perp=delta-along*d;let disc=bound.w*bound.w-dot(perp,perp);
    if disc<=0. {continue;}
    let root=sqrt(disc);var lo=max(.00025,along-root);var hi=min(best.t,along+root);
    var n=-normalize(perp+d*root);
    if id<SLABS {
      for(var j=0u;j<11u;j++){
        let plane=ActingParts[id].planes[j];let vel=dot(d,plane.xyz);let b=dot(delta,plane.xyz);
        if abs(vel)<1e-7 {if abs(b)>plane.w {hi=-1.;break;}continue;}
        let a=b/vel;let w=plane.w/abs(vel);
        if a-w>lo {lo=a-w;n=-sign(vel)*plane.xyz;} hi=min(hi,a+w);
        if hi<lo {break;}
      }
    }
    if hi<lo {continue;}
    // Far diffuse rays see angular support planes. The concave skull and sockets
    // retain their actual holes for shadow and return paths.
    if !primary && id<SLABS {best=Hit(lo,id,n);continue;}
    for(var k=0u;k<260u && lo<=hi;k++){
      let step=field(o+lo*d,id);
      if step<.00012 {best=Hit(lo,id,n);break;}lo+=step;
    }
  }
  return best;
}
