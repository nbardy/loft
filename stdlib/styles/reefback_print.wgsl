// Register the colour plates against the visibility key before the sRGB store.
@group(1) @binding(0) var hdr_tex: texture_2d<f32>;
@group(1) @binding(1) var vis_tex: texture_2d<u32>;
const ink = vec3f(.064,.049,.081);
const paper = vec3f(1.,.86,.62);
@vertex fn vs_print(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
  return vec4f(vec2f(f32((i<<1u)&2u),f32(i&2u))*2.-1.,0.,1.);
}

fn grain(p:vec2f) -> f32 {
  var q = fract(vec3f(p.xyx)*.1031);
  q += dot(q,q.yzx+33.33);
  return fract((q.x+q.y)*q.z)-.5;
}

// One horizontal incision under a scalloped ridge. Taper both ends to a point.
fn cloud(c:vec3f, p:vec2f, width:f32, height:f32) -> vec3f {
  let t = p.x/width;
  let b = max(0.,1.-t*t);
  let top = b * height * (.69+.18*cos(14.*t)+.14*sin(8.*t));
  let d = max(abs(p.x)-width,max(-p.y-.002*b,p.y-top));
  return mix(mix(c,ink,1.-smoothstep(.0002,.0018,d)),paper,1.-smoothstep(-.002,-.0007,d));
}

fn ocean(x:f32, y:f32, t:f32) -> vec3f {
  // Compress successive wave trains into the distance. Pair each rising
  // shoulder with a fine cut, and lose the finer cut first in foreshortening.
  let z = log(1.+y*15.);
  let a = x*16.+z*4.+t+sin(x*7.-z);
  let b = x*24.-z*5.-t;
  let crest = sin(a)+.45*sin(b)+.17*sin(2.*a+b);
  let u = z*4.4+.20*crest+.026*sin(x*47.+z*9.);
  let band = cos(6.283185*u);
  let water = mix(vec3f(.039,.093,.19),vec3f(.10,.235,.355),.45+.15*band+.16*crest);
  let cut = abs(fract(u+.5)-.5);
  let line = (1.-smoothstep(.004,.033,cut))*smoothstep(-.6,.85,crest);
  let fine = (1.-smoothstep(.001,.022,abs(cut-.116)))*smoothstep(.13,.29,y);
  let glint = 1.-smoothstep(.01,.16,abs(x-f32({{SUN_X}})+.045*sin(z*28.)+.016*crest));
  let light = glint*(1.-smoothstep(.03,.39,y))*smoothstep(.52,.96,band);
  return mix(water,paper,(line*.90+fine*.18)*smoothstep(.035,.17,y)+.46*light);
}

@fragment fn fs_print(@builtin(position) pos:vec4f) -> @location(0) vec4f {
  if frame.cold.x == LOFT_NONCE { discard; }
  let px = vec2i(pos.xy);
  let size = vec2i(textureDimensions(vis_tex));
  let center = textureLoad(vis_tex,px,0).x;
  let raw = textureLoad(hdr_tex,px,0).rgb;
  if {{DEBUG_VIEW}} != 0 { return vec4f(select(raw,vec3f(0.),center==LOFT_EMPTY),1.); }
  let uv = pos.xy/vec2f(size);
  let rd = loft_ray(pos.xy);
  let x = (uv.x-.5)*f32(size.x)/f32(size.y);
  let elevation = rd.y / max(.001,length(rd.xz)) / (2.*length(frame.inv_view_proj[1].xyz));
  // Flatten the water perspective on the high portrait cameras, like a raised
  // horizon in a print. The foreground feet still meet the geometric sea.
  let h = max(elevation, f32({{HORIZON}})-uv.y);
  let p = vec2f(x,h);
  let g = grain(floor(pos.xy));
  var c = raw;
  let sea = raw.b>.98 && raw.r<.01;
  if center==LOFT_EMPTY || sea {
    if h<0. {
      c = ocean(x,max(0.,-h),frame.eye.w*.4);
    } else {
      c = {{SKY}}(vec3f(x,h,0.),frame.sun.xyz);
      let disc = length(p-vec2f(f32({{SUN_X}}),.05));
      let radius = f32({{DISC_RADIUS}});
      c = mix(c,vec3f(.838,.137,.078),1.-smoothstep(radius-.001,radius+.001,disc));
      c = cloud(c,p-vec2f(-.53,.256),.212,.027);
      c = cloud(c,p-vec2f(.51,.258),.223,.032);
      c = cloud(c,p-vec2f(.67,.218),.091,.011);
      c = cloud(c,p-vec2f(.12,.394),.146,.017);
    }
  }
  var edge = 0.;
  for(var j=-1;j<=1;j++){
    for(var i=-1;i<=1;i++){
      let q = clamp(px+vec2i(i,j),vec2i(0),size-1);
      let id = textureLoad(vis_tex,q,0).x;
      if id!=center {
        let nb = textureLoad(hdr_tex,q,0).rgb;
        let wet = nb.b>.98 && nb.r<.01;
        // The finite sea grid ends in open water, never in a black seam.
        if !((wet && center==LOFT_EMPTY)||(sea && id==LOFT_EMPTY)) {
          edge += select(.14,.57,i*j==0);
        }
      }
    }
  }
  // A shallow diagonal burin leaves the warm light and paper unmarked.
  if !sea && center != LOFT_EMPTY {
    let cool = smoothstep(-.02,.055,c.b-c.g);
    let dark = 1.-smoothstep(.24,.42,c.g);
    let hatch = smoothstep(.69,.99,cos((pos.x+pos.y)*1.21+3.*raw.r));
    c = mix(c,ink,.29*cool*dark*hatch);
  }
  c = mix(c,ink,min(1.,edge));
  let tooth = .045*g+.023*grain(floor(pos.xy/2.))+.014*grain(floor(pos.xy/5.));
  c = clamp(c+tooth+.008*sin(pos.y*2.4+sin(pos.x*.04)),vec3f(0.),vec3f(1.));
  return vec4f(pow((c+.055)/1.055,vec3f(2.4)),1.);
}
