{{SHADOW_PCF}}
@group(1) @binding(0) var<storage,read> StoneVertices:array<vec4u>;
@group(1) @binding(1) var<storage,read> StoneIndices:array<u32>;
struct StoneV {
  @builtin(position) clip:vec4f, @location(0) p:vec3f, @location(1) n:vec3f,
  @location(2) rgb:vec3f, @location(3) @interpolate(flat) mat:u32, @location(4) access:vec3f
}
fn corner(i:u32) -> vec4u {
  let packed=StoneIndices[i/2u];
  return StoneVertices[(packed>>((i%2u)*16u))&65535u];
}
fn position(a:vec4u) -> vec3f {
  let q=vec3f(vec3u(a.x,a.x>>16u,a.y)&vec3u(65535u));
  let mat=(a.y>>16u)&255u;
  let far=(mat==9u || mat==10u || mat==11u || mat==19u);
  let p=select(q/8191.0-vec3f(4,1,4),q/vec3f(204,2048,204)-vec3f(160,8,160),far);
  return p*0.12+vec3f(0,-0.21,0);
}
@vertex fn vs_shadow(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
  let a=corner(i); let mat=(a.y>>16u)&255u;
  if mat==9u||mat==10u||mat==11u||mat==19u { return vec4f(0,0,2,1); }
  return frame.light_vp*vec4f(position(a),1);
}
@fragment fn fs_shadow() {}
@vertex fn vs_stone(@builtin(vertex_index) i:u32) -> StoneV {
  let a=corner(i);
  let p=position(a);
  let n=unpack4x8snorm(a.z).xyz;
  return StoneV(frame.view_proj*vec4f(p,1),p,n,unpack4x8unorm(a.w).rgb,(a.y>>16u)&255u,vec3f(vec3u(a.z,a.w,a.y)>>vec3u(24u))/255.0);
}
struct Solid { @location(0) color:vec4f, @location(1) vis:vec2u }
@fragment fn fs_stone(i:StoneV) -> Solid {
  let v=normalize(frame.eye.xyz-i.p);
  let nn=normalize(i.n);
  var n=select(-nn,nn,dot(nn,v)>=0.0);
  if i.mat==1u { n=normalize(nn-min(0.0,dot(nn,v))*v+.003*v); }
  let id=vec2u(0x77760000u|i.mat,bitcast<u32>(distance(frame.eye.xyz,i.p)));
  if {{AOV_MODE}}u==1u { if i.mat==9u||i.mat==10u||i.mat==11u||i.mat==19u { discard; } return Solid(vec4f(n*0.5+0.5,1),id); }
  if i.mat==9u {return Solid(vec4f(.035,.055,.055,1),id);}
  if i.mat==10u {
    let world=(i.p+vec3f(0,.21,0))/.12;
    let dist=length(world.xz); let h=smoothstep(16.0,86.0,dist);
    let l=.49+.36*max(dot(n,normalize(vec3f(.86,.58,-.33))),0.0);
    var hill=mix(i.rgb*l*vec3f(.20,.28,.40),vec3f(.056,.107,.134),.13+.43*h);
    if dist<29.0 {hill=mix(hill,vec3f(.068,.114,.135),.38);}
    return Solid(vec4f(hill,1),id);
  }
  let sun=normalize(frame.sun.xyz);
  let sh=vol_shadow_map_pcf(i.p,n,sun,0.0,i.clip.xy,1.9);
  let p=(i.p+vec3f(0,0.21,0))/0.12;
  let q={{HEAD}}(p);
  let pigment={{FBM}}(p*3.8);
  let salt={{NOISE}}(p*74.0);
  let rim=pow(1.0-saturate(dot(n,v)),3.0);
  let ore={{NOISE}}(vec3f(4.1*p.x+3.1*p.y,p.z*5.7,15.3*p.y)+pigment*.7);
  let dry={{NOISE}}(p*5.8+vec3f(0.31,3.2,1.9));
  let bump=vec3f(salt-.5,{{NOISE}}(p*72.0+vec3f(4,1,6))-.5,{{NOISE}}(p*81.0+vec3f(7,4,2))-.5);
  n=normalize(n+(bump-n*dot(n,bump))*select(.34,.060,i.mat==1u));
  let lamp_key=normalize(vec3f(-2.80,5.76,4.25)-p);
  // The transferred area-key visibility already includes the skull and brow.
  // A second hard directional map would put a serrated terminator inside the nostril.
  let key_vis=mix(0.019,1.0,i.access.y)*select(.62+.38*sh,1.0,i.mat==1u);
  let d=vec3f(-2.80,5.76,4.25)-p;
  let aim=normalize(vec3f(.29,2.99,1.92)-vec3f(-2.8,5.76,4.25));
  let aperture=.15+.85*smoothstep(.83,.978,dot(aim,-lamp_key));
  let key=key_vis*max(dot(n,lamp_key),0.0)*21.0*aperture/(1.0+dot(d,d));
  let moon=i.access.z*max(dot(n,normalize(vec3f(0.86,0.58,-0.33))),0.0);
  let ambient=mix(0.055,1.0,i.access.x);
  let fill=(0.51+0.49*n.y)*vec3f(0.105,0.148,0.194)*ambient;
  let lights=vec3f(3.12,2.59,1.91)*key+fill+vec3f(.78,1.33,1.76)*moon+vec3f(0.036,0.032,0.024)*ambient;
  let halfDir=normalize(lamp_key+v);
  let shine=pow(saturate(dot(n,halfDir)),38.0)*key;
  var c=vec3f(0);
  switch i.mat {
    case 11u: { c=vec3f(.43,.258,.074)*(.86+.24*rim); }
    case 19u: { c=i.rgb*vec3f(.53,.73,.68)*(.60+.38*max(n.y,0.0)); }
    case 1u: {
      let stain={{FBM}}(p*9.5+vec3f(2,4,0));
      let ivory=mix(vec3f(0.83,0.72,0.57),vec3f(0.51,0.42,0.30),0.7*stain);
      let pits=smoothstep(.57,.83,salt);
      let bed=q.y*2.8+.83*q.x+.22*dry+.036*pigment;
      let mineralCrack=(1.0-smoothstep(.006,.071,abs(sin(4.6*bed))))*smoothstep(.49,.70,dry);
      let wall=distance(vec3f(abs(q.x),q.y,q.z)*vec3f(.77,1.9,.75),vec3f(.405,.060,.325)*vec3f(.77,1.9,.75));
      let orbitalShade=mix(.21,1.0,smoothstep(.17,.36,wall));
      let cortex=ivory*(1.0-.12*pits-.19*mineralCrack-.14*stain);
      c=cortex*lights*orbitalShade*vec3f(.96,.87,.77)+vec3f(.12)*shine;
    }
    case 2u: { c=vec3f(0.025,0.019,0.013)*(0.5+lights)+0.020*shine; }
    case 6u,7u: {
      let lens=.65+.40*max(dot(n,lamp_key),0.0);
      c=i.rgb*(vec3f(2.40,1.55,.79)*lens+lights*.16)+vec3f(.44,.28,.13)*shine;
    }
    case 12u: {
      let thread=.5+.5*sin(p.y*242.0+p.x*83.0+1.2*sin(p.z*84.0));
      c=mix(vec3f(.079,.0035,.008),vec3f(.192,.010,.018),thread*.35+.40*pigment)*lights
        +vec3f(.07,.017,.018)*rim*ambient;
    }
    case 8u,13u,14u,16u: {
      let metal=select(vec3f(.094,.107,.112),vec3f(.40,.225,.077),i.mat==13u);
      let wood=mix(vec3f(.079,.035,.014),vec3f(.22,.091,.036),ore);
      let reflectSky=mix(vec3f(.027,.034,.037),vec3f(.19,.26,.31),saturate(.5+.5*reflect(-v,n).y));
      c=select(metal*(.13*lights+reflectSky*(.49+.51*ambient))+vec3f(.59)*shine,
               wood*lights*(.69+.38*salt),i.mat==14u);
      if i.mat==16u { c+=reflectSky*(.17+.26*rim)*(.45+.55*ambient); }
    }
    case 3u: {
      let peat=mix(vec3f(0.048,0.060,0.021),vec3f(0.18,0.24,0.062),pigment);
      c=peat*lights*(0.64+0.65*salt)+0.035*rim;
    }
    default: {
      let beds=abs(fract(p.y*3.1+p.x*0.48+p.z*0.21+0.81*pigment)-0.5);
      let cleft=(1.0-smoothstep(0.012,0.10,beds))*smoothstep(0.45,0.74,pigment);
      let rock=i.rgb*vec3f(0.46,0.51,0.49)*(0.56+0.78*pigment)*(0.84+0.28*salt-0.28*cleft);
      let vein=(1.0-smoothstep(.02,.10,abs(ore-.49)))*smoothstep(.39,.74,dry);
      let living=smoothstep(.51,.71,.54*pigment+.27*dry+.19*salt)*saturate(.43+.60*n.y);
      let basalt=mix(rock+vec3f(.055,.067,.067)*vein,vec3f(.116,.127,.055)*(.60+.51*salt),living*.58);
      c=basalt*lights+vec3f(0.061,0.069,0.072)*shine+vec3f(0.016,0.025,0.030)*rim*ambient;
    }
  }
  return Solid(vec4f(c,1),id);
}
