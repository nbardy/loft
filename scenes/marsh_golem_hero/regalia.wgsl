// Seed once, after the field dispatch and before the first shadow caster.
// The completion word is published in a separate dispatch from the parallel voxel writes.
struct Sweep { a:vec4f, b:vec4f, c:vec4f, d:vec4f, profile:vec4f, color:vec4f }
struct Emitter { position_range:vec4f, end_type:vec4f, color_power:vec4f, config:vec4f }
@group(1) @binding(0) var<storage,read_write> MeshSweeps:array<Sweep>;
@group(1) @binding(3) var<storage,read_write> SceneLights:array<Emitter>;
@group(1) @binding(4) var<storage,read_write> VolStateBuf:array<vec4u>;

const scale = 0.12;
const origin = vec3f(0,-0.21,0);
const iron = vec4f(0.103,0.090,0.069,0.25);
const brass = vec4f(0.40,0.225,0.079,0.32);
const round_metal = vec4f(8,0.035,0,1);
const forged = vec4f(10,1,1,1);
const up = vec3f(0,1,0);

fn world(p:vec3f) -> vec3f { return p*scale+origin; }
fn curve(a:vec3f,b:vec3f,c:vec3f,d:vec3f,r:vec2f,aspect:f32,profile:vec4f,color:vec4f) -> Sweep {
  return Sweep(vec4f(world(a),scale*r.x),vec4f(world(b),scale*r.y),vec4f(world(c),aspect),
               vec4f(world(d),0),profile,color);
}

fn rod(a:vec3f,b:vec3f,r:vec2f,profile:vec4f,color:vec4f) -> Sweep {
  return curve(a,mix(a,b,0.3333),mix(a,b,0.6667),b,r,1,profile,color);
}

// Two cubic half-ellipses form a continuous closed chain link.
fn hoop(i:u32,c:vec3f,u:vec3f,v:vec3f,r:f32,color:vec4f) {
  let h = v*1.33333;
  let rail = vec4f(8,0,1,1);
  MeshSweeps[i] = curve(c+u,c+u+h,c-u+h,c-u,vec2f(r),1,rail,color);
  MeshSweeps[i+1u] = curve(c-u,c-u-h,c+u-h,c+u,vec2f(r),1,rail,color);
}


fn lantern(c:vec3f) {
  let brooch = vec3f(0.73,1.99,1.068);
  MeshSweeps[7] = curve(brooch,brooch+vec3f(0.018,0.12,0.12),c+vec3f(-0.03,0.51,-0.09),
                       c+up*0.443,vec2f(0.027,0.019),1,round_metal,brass);
  for (var k=0u;k<3u;k++) {
    let u = select(vec3f(0.039,0,0),vec3f(0.009,0,0.037),k==1u);
    hoop(8u+2u*k,c+up*(0.406-0.063*f32(k)),u,up*0.052,0.011,iron);
  }
  for (var k=0u;k<4u;k++) {
    let a = 1.57079633*f32(k)+.345;
    let radial = vec3f(cos(a),0,sin(a));
    MeshSweeps[14u+k] = curve(c+radial*0.102-up*0.197,c+radial*0.154-up*0.119,
      c+radial*0.146+up*0.106,c+radial*0.121+up*0.177,vec2f(0.014,0.012),1,round_metal,iron);
  }
  MeshSweeps[20] = rod(c-up*0.25,c-up*0.207,vec2f(0.081,0.143),forged,iron);
  MeshSweeps[21] = rod(c-up*0.211,c-up*0.185,vec2f(0.144,0.104),forged,brass);
  MeshSweeps[22] = rod(c+up*0.151,c+up*0.177,vec2f(0.138,0.157),forged,brass);
  MeshSweeps[23] = rod(c+up*0.176,c+up*0.256,vec2f(0.157,0.042),forged,iron);
  MeshSweeps[24] = rod(c+up*0.25,c+up*0.272,vec2f(0.047,0.022),forged,brass);
  MeshSweeps[25] = rod(c-up*0.196,c-up*0.130,vec2f(0.071,0.040),forged,brass);
  MeshSweeps[26] = rod(c-up*0.144,c-up*0.076,vec2f(0.020,0.014),vec4f(6,0,1,0),vec4f(0.024,0.018,0.014,0.77));
  MeshSweeps[27] = curve(c-up*0.108,c+vec3f(-0.017,-0.033,0),c+vec3f(0.005,0.056,-0.002),
    c+vec3f(0.023,0.125,0),vec2f(0.067,0.020),0.83,vec4f(0,0,2,-4),vec4f(3.0,1.13,0.14,0.3));
  hoop(28u,brooch,vec3f(0.102,0,0.024),up*0.104,0.020,brass);
  MeshSweeps[30] = rod(brooch+vec3f(-0.115,-0.076,0.015),brooch+vec3f(0.12,0.073,0.038),vec2f(0.020,0.009),round_metal,brass);
}

@compute @workgroup_size(1)
fn dress() {
  if VolStateBuf[0].x!=0u { return; }
  let lamp = vec3f(f32({{LX}}),f32({{LY}}),f32({{LZ}}));
  lantern((lamp-origin)/scale);
  // Root curtains are grouped into colonies at cracks along the original rim.
  for (var k=0u;k<48u;k++) {
    let seed=fract(0.37+0.618034*f32(k));
    let a=f32(k/6u)*2.39996+0.36+(f32(k%6u)-2.5)*0.033+(seed-0.5)*0.078;
    let dir=vec3f(cos(a),0,sin(a)); let side=vec3f(-dir.z,0,dir.x);
    let radius=2.78+.068*sin(-3.0*a+.3)+.047*cos(7.0*a)-.034*sin(12.0*a);
    let start=dir*(radius-0.16)+up*0.018;
    let lip=dir*(radius+0.11);
    MeshSweeps[31u+k]=curve(start,lip+side*(seed-0.5)*0.24+up*0.10,lip+side*(0.37-0.73*seed)-up*(0.12+0.25*seed),
      lip+side*(seed-0.27)*0.32-up*(0.16+0.54*seed),vec2f(0.011+0.007*seed,0.0025),0.65,
      vec4f(5,0.16,2,0),vec4f(0.055+0.04*seed,0.081+0.055*seed,0.022,0.71));
  }

  SceneLights[0]=Emitter(vec4f(lamp,0.32),vec4f(0),vec4f(1.0,0.372,0.074,0.0107),vec4f(0.025,0.16,0.38,1));
  for (var i=0u;i<2u;i++) {
    let side = select(-1.0,1.0,i==1u);
    let iris = vec3f(0.485,3.025,1.670)+vec3f(0.97924,-0.06976,0.19034)*(0.46*side)+
      vec3f(0.05158,0.99377,0.09881)*0.057+vec3f(-0.19605,-0.08694,0.97673)*0.423;
    SceneLights[i+1u]=Emitter(vec4f(world(iris),0.079),vec4f(0),vec4f(1,0.33,0.064,0.00013),vec4f(0.025,0.12,0.08,1));
  }
  VolStateBuf[0]=vec4u(1,0,0,0);
}
