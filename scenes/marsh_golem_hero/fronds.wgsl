{{FOLIAGE}}

// The stock sheet and Bishop-lock vertices supply the same shadow silhouettes.
// Map a lock's circumference onto both blade faces with no seam at 2 pi.
fn marsh_frond(s:FrondSurface,p:vec3f,n:vec3f,px:vec2f,along:f32,seed:f32) -> vec3f {
  let view = normalize(frame.eye.xyz-p);
  let sun = normalize(frame.sun.xyz);
  let face = select(-n,n,dot(view,n)>=0.0);
  let shadow = vol_shadow_map_pcf(p,face,sun,0.0,px,2.6);
  let sky = vec3f(0.15,0.225,0.245)*(0.56+0.44*face.y);
  let key = vec3f(1.86,1.49,1.04)*shadow;
  let lamp = vec3f(f32({{LX}}),f32({{LY}}),f32({{LZ}}))-p;
  let bounce = vec3f(0.0044,0.0017,0.00032)/(0.004+dot(lamp,lamp));
  let root = mix(0.57,1.0,smoothstep(0.0,0.43,along));
  return root*(0.79+0.21*seed)*(frond_light(s,face,view,sun,key,sky)+
    frond_light(s,face,view,normalize(lamp),bounce,vec3f(0)));
}
