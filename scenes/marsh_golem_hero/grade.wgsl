@group(1) @binding(0) var<storage,read_write> StormAmber:array<u32>;
@group(1) @binding(1) var<storage,read> VolStateBuf:array<vec4u>;
fn density(x:vec3f) -> vec3f { return x*(x+0.028)/(x*(x+0.54)+0.052); }
@compute @workgroup_size(64) fn grade(@builtin(global_invocation_id) g:vec3u) {
  if g.x>=35937u || VolStateBuf[0].x!=0u { return; }
  let uv=vec3f(vec3u(g.x%33u,(g.x/33u)%33u,g.x/1089u))/32.0;
  let src=(exp(uv*log(385.0))-1.0)/12.0;
  let y=dot(src,vec3f(0.2126,0.7152,0.0722));
  var c=src*1.04*vec3f(1.06,1.015,0.94)*mix(vec3f(1),vec3f(0.81,1.04,1.16),exp(-y/0.17));
  c*=1.0+y/(y+0.62)*vec3f(0.073,0.009,-0.057);
  c*=exp2(0.46*tanh(0.87*log2((y+0.006)/0.17)));
  let peak=0.02+max(c.r,max(c.g,c.b));
  let olive=saturate(3.1*(c.g-c.b)/peak)*saturate(3.0*(c.g-c.r)/peak+0.36);
  c=mix(c,vec3f(dot(c,vec3f(0.22,0.69,0.09))),0.11*olive);
  let m=max(c.r,max(c.g,c.b));
  let linear=0.977*(0.76*density(c)+0.24*c*density(vec3f(m))/max(m,1e-8));
  let srgb=select(1.055*pow(max(linear,vec3f(0)),vec3f(1.0/2.4))-0.055,12.92*linear,linear<=vec3f(0.0031308));
  let q=vec3u(round(1023.0*(1.1+252.7*srgb)/255.0));
  StormAmber[g.x]=q.r|(q.g<<10u)|(q.b<<20u);
}
