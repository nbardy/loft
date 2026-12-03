// A picked shoulder staple is a low bundle of nine closed fibres. Its control
// point follows the bed curvature; only the broken ends stand clear of the peat.
struct FeltStaple { root:vec4f, bend:vec4f, tip:vec4f, bed:vec4f }
@group(1) @binding(3) var<storage,read> FeltStaples:array<FeltStaple>;
const STAPLE_VERTS=9u*6u*4u*6u;
fn felt_vertex(index:u32)->Vertex {
  let id=index/STAPLE_VERTS;
  let staple=FeltStaples[id];
  if(staple.root.w<=0.0){
    return Vertex(vec4f(0,0,2,1),vec3f(0),vec3f(0,1,0),vec3f(0,-1,0),vec2f(0),vec2f(0),0x20000u+id);
  }
  let local=index%STAPLE_VERTS;
  let strand=local/144u;
  let corner=local%6u;
  let station=f32(local%144u/24u+select(0u,1u,corner==2u || corner>=4u))/6.0;
  let side=f32(local%24u/6u+select(0u,1u,corner==1u || corner==2u || corner==4u));
  let key=id*79u+strand*131u;
  let seed=hsh(key+5u);
  let primary=strand==0u;
  let start=select(0.22*hsh(key+2u),0.0,primary);
  let stop=select(0.69+0.47*hsh(key+4u),1.0,primary);
  let t=mix(start,stop,station);
  let a=staple.root.xyz;
  let b=staple.bend.xyz;
  let c=staple.tip.xyz;
  let axis=unit(mix(b-a,c-b,t),vec3f(0,-1,0));
  let width=unit(cross(axis,staple.bed.xyz),vec3f(1,0,0));
  let up=normalize(cross(width,axis));
  let arch=sin(station*3.14159265);
  let split=smoothstep(0.28,0.98,station);
  let taper=mix(1.0,0.028,smoothstep(0.36+0.22*seed,1.0,station));
  let lane=2.0*(f32(strand)-0.7+0.5*seed)/8.0-1.0;
  let spread=select(staple.root.w*lane*(0.96+0.94*split),0.0,primary);
  let bend=select(staple.root.w*(0.24*arch*sin(3.1*t+6.0*seed)+0.48*split*(2.0*seed-1.0)),0.0,primary);
  let lift=select(staple.bend.w*(0.50*arch+0.64*split*seed),0.0,primary);
  let center=mix(mix(a,b,t),mix(b,c,t),t)+width*(spread+bend)+up*lift;
  let rx=staple.root.w*select(0.10+0.26*seed,0.76,primary)*(0.70+0.30*arch)*taper;
  let ry=staple.bend.w*select(0.16+0.19*seed,0.72,primary)*taper;
  let phi=side*1.5707963+0.32;
  let p=center+width*(rx*cos(phi))+up*(ry*sin(phi));
  // Press the fibre normals toward the bed. A broad felt bundle has a softer
  // response than individually polished cylinders at this screen footprint.
  let section=unit(width*ry*cos(phi)+up*rx*sin(phi),up);
  let normal=unit(up*0.68+section*0.32,up);
  return Vertex(project(p),p,normal,axis,vec2f(-2.0,station),
                vec2f(staple.tip.w*0.75+seed*0.25,staple.bed.w),0x20000u+id);
}
{{DFG}}
{{PBR}}
fn felt_light(v:Vertex,n:vec3f,sun:vec3f,key:vec3f)->vec3f {
  let worn=smoothstep(0.20,0.92,v.uv.y);
  let view=normalize(frame.eye.xyz-v.p);
  let basis=transpose(openpbr_frame(n,v.tangent));
  var s:OpenPbrBsdf;
  s.p=openpbr_defaults(); s.p.sheen_ltc=true; s.p.sheen_roughness=.58;
  s.v=basis*view; s.v.z=saturate(s.v.z);
  let tint=vec3f(.46,.50,.30);
  s.sheen_scale=tint*op_zeltner_albedo(s.v.z,.58);
  let root=mix(vec3f(.043,.057,.022),vec3f(.086,.104,.052),v.vary.x);
  let albedo=mix(root,vec3f(.185,.195,.082),worn*.8)*v.vary.y;
  let nl=dot(n,sun);
  let front=albedo*(vec3f(.28,.37,.41)+key*saturate(nl))*(1.-s.sheen_scale);
  let back=vec3f(.19,.22,.048)*worn*pow(saturate(-nl),1.4);
  return front+key*(eval_sheen(s,basis*sun)*saturate(nl)+back)+.13*s.sheen_scale;
}
