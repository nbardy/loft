{{WOVEN}}

fn marsh_wool(uv:vec2f, dye:vec3f, trim:f32, n:vec3f, warp:vec3f, v:vec3f, sun:vec3f, shadow:f32)->vec3f {
  let basis=transpose(openpbr_frame(n,warp));
  let yarn=uv*vec2f(12.,75.);
  let resolve=1.-smoothstep(.22,.55,max(fwidth(yarn.x),fwidth(yarn.y)));
  let crossing=.5+.45*resolve*cos(3.14159*yarn.x)*cos(3.14159*yarn.y);
  var cloth=woven_defaults();
  let selvage=uv.y>1.-trim || abs(uv.y-.91)<.006;
  cloth.warp_color=select(dye*1.3,vec3f(.42,.21,.055),selvage);
  cloth.weft_color=select(vec3f(.078,.018,.033),vec3f(.19,.084,.023),selvage);
  cloth.sheen_color=vec3f(.15,.074,.058);
  cloth.sheen_roughness=.63;
  let wi=basis*sun;
  let yarn_color=mix(cloth.weft_color,cloth.warp_color,crossing);
  return yarn_color*vec3f(.48,.40,.42)+vec3f(2.4,2.0,1.6)*shadow*max(wi.z,0.)*
    woven_eval(cloth,basis*v,wi,crossing);
}
