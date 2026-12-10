{{FOLIAGE}}
{{SHADOW_PCF}}

// Short acrocarp shoots occupy a few wet mortar joints, with alternate lean and height.
fn random01(id: u32) -> f32 {
  var h=id*747796405u+2891336453u;
  h=((h>>((h>>28u)+4u))^h)*277803737u;
  return f32((h>>22u)^h)/4294967296.0;
}
struct Shoot { @builtin(position) clip: vec4f, @location(0) p: vec3f, @location(1) uv: vec2f,
  @location(2) across: vec3f, @location(3) along: vec3f,
  @location(4) @interpolate(flat) id: u32 }
@vertex fn v_moss(@builtin(vertex_index) i: u32) -> Shoot {
  let id=i/36u; let tile=(i%36u)/6u; let j=i%6u;
  let uv=vec2f(f32(tile%2u+u32(j==1u || j==2u || j==4u))/2.0,f32(tile/2u+u32(j==2u || j>=4u))/3.0);
  let group=id/80u;
  let center=array<vec2f,6>(vec2f(-0.145,0.121),vec2f(-0.079,0.174),vec2f(0.105,0.120),
    vec2f(-0.140,-0.004),vec2f(0.100,-0.119),vec2f(0.203,-0.004))[group];
  let k=id*7u; let p0=random01(k);
  let r=sqrt(p0)*0.032; let az=random01(k+1u)*6.283185;
  let t=vec2f(cos(az),sin(az))*r;
  let xz=center+select(t*vec2f(1.8,0.24),t*vec2f(0.26,1.13),group==1u);
  let a=random01(k+3u)*6.283185;
  let radial=vec3f(cos(a),0,sin(a)); let across=vec3f(sin(a),0,-cos(a));
  let ht=(0.0028+0.008*random01(k+4u))*(1.25-0.42*p0);
  let width=(0.00015+0.0019*sin(3.14159*uv.y))*mix(0.6,1.3,random01(k+5u));
  let p=vec3f(xz.x,-0.2805,xz.y)+radial*ht*(0.36*uv.y+0.72*uv.y*uv.y)+
        vec3f(0,ht*(1.35*uv.y-0.55*uv.y*uv.y),0)+across*(2.0*uv.x-1.0)*width;
  let along=normalize(radial*(0.36+1.44*uv.y)+vec3f(0,1.35-1.10*uv.y,0));
  return Shoot(frame.view_proj*vec4f(p,1),p,uv,across,along,id);
}
struct MossOutput { @location(0) color: vec4f, @location(1) vis: vec2u }
@fragment fn f_moss(h: Shoot,@builtin(front_facing) front: bool) -> MossOutput {
  let eye=normalize(frame.eye.xyz-h.p);
  let L=normalize(frame.sun.xyz);
  let n=normalize(cross(h.across,h.along));
  let vis=vec2u(0x777c0000u|h.id,bitcast<u32>(length(frame.eye.xyz-h.p)));
  let jitter=random01(h.id*7u+6u);
  var mat={{MATERIAL}}();
  mat.albedo_top=mix(vec3f(0.052,0.071,0.037),vec3f(0.135,0.159,0.078),jitter);
  mat.albedo_bottom=mat.albedo_top*1.12;
  mat.coat_weight_top=0.11;
  let blade=leaf_blade(h.uv,0.20,fwidth(leaf_vein_phase(h.uv,0.20)));
  let face=dot(n,eye)>0.0;
  let s={{SURFACE}}(mat,n,h.across,h.along,normalize(n+vec3f(0,0.39,0)),face,blade,2.0*jitter-1.0,eye);
  if {{NORMAL_VIEW}}u==1u {return MossOutput(vec4f(s.n_macro*0.5+0.5,1),vis);}
  let sh=vol_shadow_map_pcf(h.p,s.n_macro,L,0.001,h.clip.xy,2.0);
  let c={{DIRECT}}(s,eye,L,vec3f(1.2,1.6,1.7)*sh)+{{IBL}}(s,vec3f(0.35,0.41,0.48),vec3f(0.15,0.18,0.17),0.72);
  return MossOutput(vec4f(c,1),vis);
}
