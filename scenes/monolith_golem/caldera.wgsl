// World-space distances separate the crater wall from two more distant ridges as the camera travels.
const KEY = vec3f(-.551,.737,.391);
const RIM = vec3f(.68,.47,-.562);
fn noise_at(p:vec3f)->f32 {return .55*grain3(p)+.28*grain3(2.07*p+3.2)+.12*grain3(4.31*p-9.7)+.05*grain3(9.4*p);}
fn ash_sky(o:vec3f,d:vec3f)->vec3f {
  let q=d/max(.16,d.y+.30);
  let cloud=noise_at(vec3f(q.xz*1.8,1.9+.014*frame.eye.w));
  let smoke=noise_at(vec3f(q.xz*3.4+.83*cloud,3.3));
  let horizon=exp(-3.2*abs(d.y-.08));let plume=smoothstep(.25,.77,.64*cloud+.36*smoke);
  let hot=exp(-3.*abs(d.x+.58))*horizon;
  let zenith=mix(vec3f(.021,.028,.047),vec3f(.085,.098,.12),horizon);
  return zenith*(.48+.76*plume)+hot*vec3f(.34,.122,.044)*(.25+1.1*plume);
}
// Eroded inner ramparts share a ground datum with the arena. Intersections
// before the floor naturally cover the horizon, including camera parallax.
fn relief(x:vec2f)->f32 {
  let r=length(x);let q=vec3f(x.x,3.1,x.y);
  let f=noise_at(q*.12);let hills=noise_at(q*.047+3.4);
  let basin=smoothstep(8.4,19.,r);
  let ridge=1.-abs(2.*grain3(q*.22)-1.);
  return -.12+basin*(.20+4.1*f*f+2.1*ridge*hills)+
     smoothstep(19.,42.,r)*(1.4+6.4*hills+3.5*f)+3.8*smoothstep(37.,67.,r)*ridge;
}
fn landscape(o:vec3f,d:vec3f,limit:f32,sky:vec3f)->vec4f {
  // Fixed horizontal samples preserve vertical visibility ordering at the rim.
  // A slope-dependent iteration budget punched sky holes below distant peaks.
  let step=.82/max(.08,length(d.xz));
  var t=step;var last=0.;
  for(var i=0u;i<99u && last<limit;i++){
    t=min(t,limit);
    let p=o+t*d;let err=p.y-relief(p.xz);
    if err<0. {
      var lo=last;var hi=t;
      for(var k=0u;k<6u;k++){let m=.5*(lo+hi);let a=o+m*d;
        if a.y>relief(a.xz){lo=m;}else{hi=m;}}
      let x=o+hi*d;let e=.055+.001*hi;
      let n=normalize(vec3f(relief(x.xz-vec2f(e,0))-relief(x.xz+vec2f(e,0)),2.*e,
           relief(x.xz-vec2f(0,e))-relief(x.xz+vec2f(0,e))));
      let chips=noise_at(x*vec3f(.84,2.4,.92));
      let beds=grain3(x*vec3f(.43,3.1,.49)+1.8*chips);
      let shade=.24+.76*max(0.,dot(n,KEY));
      var rock=vec3f(.069,.058,.060)*shade*(.42+.72*chips+.41*beds);
      rock+=vec3f(.017,.032,.054)*max(0.,dot(n,RIM));
      let heat=exp(-abs(beds-.46)*46.)*smoothstep(.56,.77,chips);
      rock+=vec3f(.25,.048,.009)*heat;
      let haze=1.-exp(-hi*.024);
      let atmospheric=mix(rock,mix(vec3f(.063,.074,.095),sky,.37),haze);
      let bed=ground_color(x,.024)*(.60+1.35*max(0.,dot(n,KEY)))+vec3f(.004,.005,.008);
      return vec4f(mix(bed,atmospheric,smoothstep(8.3,16.5,length(x.xz))),hi);
    }
    last=t;t+=step;
  }
  return vec4f(sky,100.);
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
  return vec3f(.026,.023,.024)*(.34+1.02*grain)*mix(.47,1.,crust);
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
