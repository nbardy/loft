@group(2) @binding(0) var hdr_tex:texture_2d<f32>;
@group(2) @binding(1) var vis_tex:texture_2d<u32>;
@group(3) @binding(0) var shadow_tex:texture_depth_2d;
@group(3) @binding(1) var shadow_smp:sampler_comparison;

@vertex fn vs_mist(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
  let uv=vec2f(f32((i<<1u)&2u),f32(i&2u));
  return vec4f(uv*2.0-1.0,0,1);
}

fn key_visibility(p:vec3f) -> f32 {
  let clip = frame.light_vp*vec4f(p,1);
  let uv = clip.xy*vec2f(0.5,-0.5)+0.5;
  if frame.cold.z==0u || any(uv<vec2f(0)) || any(uv>vec2f(1)) { return 1.0; }
  return textureSampleCompareLevel(shadow_tex,shadow_smp,uv,clip.z);
}

@fragment fn fs_mist(@builtin(position) pos:vec4f) -> @location(0) vec4f {
  let px = vec2i(pos.xy);
  let hdr = textureLoad(hdr_tex,px,0);
  if {{AOV_MODE}}u!=0u { return hdr; }
  let vis = textureLoad(vis_tex,px,0).xy;
  let eye = frame.eye.xyz;
  let rd = loft_ray(pos.xy);
  let sun = normalize(frame.sun.xyz);
  let end = select(bitcast<f32>(vis.y),4.0,vis.x==LOFT_EMPTY);
  let hit = eye+rd*end;
  var base = hdr.rgb;
  // Only Fen is traced into the low visibility IDs. Reflect the distant
  // marsh in its shallow water; preserve the cast shadow from the lit shelf.
  if vis.x<0x01000000u && hit.y<-.285 {
    let ripple=.025*sin(hit.z*63.+sin(18.*hit.x))+.012*sin(49.*hit.x-17.*hit.z);
    let reflected=reflect(rd,normalize(vec3f(ripple,1.,.53*ripple)));
    let water_sky={{SKY}}(reflected,sun);
    base=.28*base+.72*water_sky;
  }
  // Beyond the shelf the identical directional radiance continues on empty rays.
  let far = select(smoothstep(0.50,1.30,length(hit.xz)),1.0,vis.x==LOFT_EMPTY);
  if far>0.0 { base=mix(base,{{SKY}}(rd,sun),far); }

  // Bound local air independently of the shelf, so crossing its far edge
  // cannot change the integrated optical depth. Distances are world metres.
  let center = vec3f(0,-0.17,0);
  let rel = eye-center;
  let mid = -dot(rel,rd);
  let disc = mid*mid-dot(rel,rel)+0.62*0.62;
  if disc<=0.0 { return vec4f(base,1); }
  let half_span = sqrt(disc);
  let start = max(0.0,mid-half_span);
  let stop = min(end,mid+half_span);
  if start>=stop { return vec4f(base,1); }
  let ds = (stop-start)/24.0;
  let jitter = fract(52.9829189*fract(dot(pos.xy,vec2f(0.06711056,0.00583715))));
  let lamp = vec3f(f32({{LX}}),f32({{LY}}),f32({{LZ}}));
  let clear_r = f32({{CLEAR_R}});
  var tr = 1.0;
  var scatter = vec3f(0);
  for (var i=0u;i<24u;i++) {
    let p = eye+rd*(start+(f32(i)+jitter)*ds);
    let delta = lamp-p;
    let r = length(delta);
    if p.y > -0.085 && r>0.235 { continue; }
    let hollow = smoothstep(clear_r,clear_r+0.032,r);
    let falloff = 1.0-smoothstep(0.40,0.62,length(p-center));
    let curl = sin(13.0*p.z+3.7*sin(7.1*p.x)-0.18*frame.eye.w);
    let bank = -0.207+0.027*curl;
    let drift = vec3f(0.014*frame.eye.w+0.046*curl,0,0.009*frame.eye.w);
    let eddy = {{FBM}}((p-drift)*vec3f(6.0,16.0,7.2));
    let wisp = (1.0-smoothstep(-0.043,0.090,p.y-bank))*smoothstep(0.29,0.78,eddy);
    let pool = 1.0-smoothstep(0.095,0.235,r);
    let density = hollow*falloff*(0.83*wisp+pool*(0.46+0.91*eddy));
    let opacity = 1.0-exp(-density*ds);
    let l = delta/max(r,1e-6);
    // Match the six uprights (first at 0.15 rad) and the two opaque caps.
    let angle = atan2(l.z,l.x+1e-8)-0.15;
    let aperture = smoothstep(0.13,0.60,abs(sin(3.0*angle)))*
                   (1.0-smoothstep(0.48,0.86,abs(l.y)));
    let phase = 1.2025-0.90*clamp(dot(rd,l),-1.0,1.0);
    let amber = vec3f(1,0.403,0.079)*(0.013*aperture*pool/(phase*sqrt(phase)*(0.003+r*r)));
    let moon = vec3f(0.049,0.084,0.094)*(0.38+0.62*key_visibility(p));
    scatter += tr*opacity*(moon+amber);
    tr *= 1.0-opacity;
  }
  return vec4f(tr*base+scatter,1);
}
