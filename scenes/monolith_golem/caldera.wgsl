// World-space distances separate the crater wall from two more distant ridges as the camera travels.
const KEY = vec3f(-.551,.737,.391);
const RIM = vec3f(.68,.47,-.562);
fn noise_at(p:vec3f)->f32 {return .55*grain3(p)+.28*grain3(2.07*p+3.2)+.12*grain3(4.31*p-9.7)+.05*grain3(9.4*p);}
fn ash_sky(o:vec3f,d:vec3f)->vec3f {
  let slope=d.y/max(.05,length(d.xz));
  let clouds=noise_at(vec3f(d.xz*7.,d.y*15.)+vec3f(1.,4.,2.));
  let horizon=exp(-2.5*abs(slope-.16));
  var col=mix(vec3f(.032,.05,.079),vec3f(.23,.272,.31),horizon*(.55+.45*clouds));
  let vent=exp(-4.*abs(d.x+.75));
  col+=vec3f(.19,.074,.026)*vent*horizon*clouds;
  for(var i=0u;i<3u;i++){
    let radius=70.-24.*f32(i);
    let x=o.xz+radius*d.xz/max(.05,length(d.xz));let seed=4.1*f32(i);
    let ridge=.05+.40*noise_at(vec3f(.105*x.x,seed,.09*x.y))-.071*f32(i);
    let y=(o.y+slope*radius)/radius;
    let cliff=smoothstep(-.003,.003,ridge-y);
    let rock=noise_at(vec3f(x.x*.56,3.*y*radius+seed,x.y*.46));
    let flute=grain3(vec3f(x*1.7,y*radius*.21+seed));
    let wall=mix(vec3f(.034,.048,.064),vec3f(.097,.132,.153),.64*rock+.36*flute);
    let ledge=exp(-68.*abs(ridge-y))*(.38+.62*rock);
    col=mix(col,wall*(1.-.16*f32(i))+vec3f(.018,.024,.033)*ledge+
        vec3f(.042,.018,.009)*vent*(1.-rock),cliff);
  }
  return col;
}
fn environment(d:vec3f)->vec3f {
  let sky=mix(vec3f(.034,.051,.066),vec3f(.25,.34,.48),smoothstep(-.2,.85,d.y));
  return sky+vec3f(4.1,3.0,2.15)*pow(max(0.,dot(d,KEY)),18.)
    +vec3f(1.8,3.2,5.8)*pow(max(0.,dot(d,RIM)),14.);
}
fn ground_color(p:vec3f,fp:f32)->vec3f {
  let q=p.xz*1.27+vec2f(.12*grain3(p*1.9),.14*grain3(p*2.2+3.));
  let cell=vec2i(floor(q)); var first=5.;var next=6.;
  for(var y=-1;y<2;y++){for(var x=-1;x<2;x++){
    let c=cell+vec2i(x,y);let phase=unpack4x8unorm(continuum_hash(bitcast<u32>(c.x)*3217u ^ bitcast<u32>(c.y)));
    let v=vec2f(c)+.15+.7*phase.xy-q;let r=dot(v,v);
    if r<first {next=first;first=r;}else{next=min(next,r);}
  }}
  let crust=smoothstep(.006,.045+min(fp,.15),next-first);
  let grain=noise_at(p*5.)+.12*(grain3(p*64.)-.5)*(1.-smoothstep(.004,.021,fp));
  return vec3f(.068,.074,.080)*(.45+.80*grain)*mix(.47,1.,crust);
}
fn scatter(o:vec3f,d:vec3f,t:f32,h:vec3f,voice:f32)->vec3f {
  // Integrate a Gaussian plume analytically along the finite camera segment.
  let v=h-o;let x=clamp(dot(d,v),0.,t);let r=v-x*d;
  let plume=exp(-dot(r,r)*2.8)*smoothstep(0.,1.4,t)*(.72+.28*grain3((o+d*x)*5.+vec3f(0,-frame.eye.w*.4,0)));
  return vec3f(.092,.004,.001)*voice*plume;
}
fn embers(o:vec3f,d:vec3f,t:f32,fp:f32)->vec3f {
  var light=vec3f(0.);
  for(var i=0u;i<5u;i++){
    // Fixed depth slices advect independent sparse particles in world metres.
    let z=3.5-f32(i)*2.45;let s=(z-o.z)/min(d.z,-.01);
    if s<=0. || s>=t {continue;}let p=o+s*d;let time=frame.eye.w;
    let uv=p.xy*1.21-vec2f(.054*time,.18*time)+f32(i)*2.73;
    let c=vec2u(vec2i(floor(uv)));let r=unpack4x8unorm(continuum_hash(c.x*3911u ^ c.y*1097u ^ i));
    if r.w<.83 {continue;}
    let delta=fract(uv)-(.12+.76*r.xy);let width=max(.003,fp*s*1.1);
    let particle=length(delta*vec2f(1.,.62));let rad=.003+.008*r.z;
    light+=vec3f(.90,.18,.028)*(.27+.7*r.z)*(1.-smoothstep(rad,rad+width,particle))*rad/(rad+width);
  }
  return light;
}
