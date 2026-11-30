{{GUIDES}}
struct Sheet { a:vec4f,b:vec4f,c:vec4f,d:vec4f,sag:vec4f,hem:vec4f,color:vec4f }
@group(1) @binding(0) var<storage,read_write> MeshSheets:array<Sheet>;
@group(1) @binding(1) var<storage,read> VolStateBuf:array<vec4u>;
fn station(w:u32) -> vec3f {
  let p=vec3f(vec3u(w,w>>10u,w>>20u)&vec3u(1023u))*vec3f(8,7,8)/1023.0-vec3f(4,1,4);
  return p*0.12+vec3f(0,-0.21,0);
}
fn side(w:u32) -> vec3f { return unpack4x8snorm(w).xyz*(0.12*f32(w>>24u)/640.0); }

struct Lock {a:vec4f,b:vec4f,c:vec4f,d:vec4f}
@group(1) @binding(2) var<storage,read_write> VolHairLocks:array<Lock>;
// Two pendant collar shoots grow from existing shoulder and throat tracts.
// The folded laminae turn toward the side glass while the tips clear the cap.
fn collar_axis(root:vec3f,end:vec3f,t:f32,hand:f32) -> vec3f {
  return mix(root,end,t)+vec3f(.006*hand,.002,.012)*sin(3.141593*t);
}
fn collar_leaf(k:u32) -> Sheet {
  let shoot=k/8u; let leaf=k%8u;
  let hand=select(1.0,-1.0,shoot==1u);
  let guide=tracts[select(1695u,1007u,shoot==1u)];
  let root=station(guide.z);
  let end=select(vec3f(.153,.030,.207),vec3f(.075,.041,.200),shoot==1u);
  var a=root; var b=collar_axis(root,end,.33,hand);
  var c=collar_axis(root,end,.69,hand); var d=end;
  var width=vec3f(.00085,0,.00010);
  let seed=fract((f32(k)+.31)*.618034);
  if leaf>0u {
    let terminal=leaf==select(7u,4u,shoot==1u);
    let t=select(.08+select(.14,.25,shoot==1u)*f32(leaf-1u)+.075*seed,1.0,terminal);
    a=collar_axis(root,end,t,hand);
    let side=select(-1.0,1.0,(leaf&1u)==1u)*hand;
    let length_scale=select(1.0,.67,shoot==1u)*(.82+.27*seed);
    var delta=vec3f(side*(.014+.019*seed),-.020-.014*t,.004+.025*seed)*length_scale;
    if terminal {delta=vec3f(-.018*hand,-.024,.010)*length_scale;}
    let bow=vec3f(.0045*side,.003,.0085)*length_scale;
    b=a+.32*delta+.75*bow; c=a+.70*delta+.64*bow; d=a+delta;
    let across=normalize(vec3f(-delta.y,delta.x,(.18+.92*seed)*side*delta.x));
    width=across*(.0052+.0031*seed)*length_scale;
  }
  return Sheet(vec4f(a,.69),vec4f(b,.32),vec4f(c,.20),vec4f(d,6339.0),
    vec4f(width,seed),vec4f(width+vec3f(0,0,.13*width.x),0),vec4f(.51,.16,.10,0));
}
@compute @workgroup_size(64) fn plant(@builtin(global_invocation_id) g:vec3u) {
  let i=g.x;
  if i>=GUIDE_COUNT || VolStateBuf[0].x!=0u { return; }
  if i<13u { MeshSheets[LEAF_COUNT+i]=collar_leaf(i); }
  let tr=tracts[i]; let w=widths[i];
  let exposure=unpack4x8unorm(w.z);
  let pigment=(tr.x>>30u)|((tr.y>>30u)<<2u)|((tr.z>>30u)<<4u)|((tr.w>>30u)<<6u)|((w.w>>24u)<<8u);
  let a=station(tr.x); let b=station(tr.y); let c=station(tr.z); let d=station(tr.w);
  let seed=fract(f32(i)*0.618034+0.31);
  if i>=LEAF_COUNT {
    VolHairLocks[i-LEAF_COUNT]=Lock(vec4f(a,f32((pigment<<8u)|(w.x>>24u))),vec4f(b,length(side(w.y))),
      vec4f(c,f32(w.z&0xffffffu)),vec4f(d,f32(w.w&0xffffffu)));
    return;
  }
  let tip=unpack4x8unorm(w.w);
  MeshSheets[i]=Sheet(vec4f(a,tip.x),vec4f(b,tip.y),vec4f(c,tip.z),vec4f(d,f32(pigment)),
    vec4f(side(w.x),seed),vec4f(side(w.y),0),exposure);
}
