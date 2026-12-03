// Seed once, after the field dispatch and before the first shadow caster.
// The completion word is published in a separate dispatch from the parallel voxel writes.
struct Sweep { a:vec4f, b:vec4f, c:vec4f, d:vec4f, profile:vec4f, color:vec4f }
struct Sheet { a:vec4f, b:vec4f, c:vec4f, d:vec4f, sag:vec4f, hem:vec4f, color:vec4f }
struct Lock { a:vec4f, b:vec4f, c:vec4f, d:vec4f }
struct Emitter { position_range:vec4f, end_type:vec4f, color_power:vec4f, config:vec4f }
@group(1) @binding(0) var<storage,read_write> MeshSweeps:array<Sweep>;
@group(1) @binding(1) var<storage,read_write> MeshSheets:array<Sheet>;
@group(1) @binding(2) var<storage,read_write> VolHairLocks:array<Lock>;
@group(1) @binding(3) var<storage,read_write> SceneLights:array<Emitter>;
@group(1) @binding(4) var<storage,read_write> VolStateBuf:array<vec4u>;

const scale = 0.12;
const origin = vec3f(0,-0.21,0);
const iron = vec4f(0.103,0.090,0.069,0.25);
const brass = vec4f(0.40,0.225,0.079,0.32);
const steel = vec4f(0.169,0.18,0.183,0.23);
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
{{MANTLE}}

fn sickle() {
  let grip = vec3f(-1.73,0.958,1.76);
  let axis = normalize(vec3f(-0.48,1,-0.27));
  let base = grip-axis*(grip.y/axis.y);
  let mount = grip+0.615*axis;
  MeshSweeps[0] = rod(base-0.023*axis,mount+0.098*axis,vec2f(0.120,0.096),vec4f(10,0.074,1,2),vec4f(0.133,0.065,0.032,0.49));
  for (var i=0u;i<3u;i++) {
    let h = array<f32,3>(-0.326,0.339,0.60)[i];
    MeshSweeps[1u+i] = rod(grip+(h-0.032)*axis,grip+(h+0.032)*axis,vec2f(0.119,0.124),forged,brass);
  }
  let start = mount+up*0.083;
  let along = vec3f(0.910,0,0.414);
  let tip = start+along*1.07+up*0.157;
  let shoulder = start+along*0.22+up*0.72;
  let bevel = tip-along*0.33+up*0.56;
  // One transported frame keeps the diamond edge in the swing plane through the apex.
  MeshSweeps[4] = curve(start,shoulder,bevel,tip,vec2f(0.042,0.018),3.0,vec4f(4,1,2,1),steel);
  MeshSweeps[5] = curve(start,shoulder+up*0.028,bevel+up*0.047,tip,
                       vec2f(0.019,0.008),1,vec4f(6,1,2,1),iron);
  MeshSweeps[6] = rod(base-0.02*axis,base+axis*0.157,vec2f(0.142,0.125),forged,iron);
}

fn lantern(c:vec3f) {
  let brooch = vec3f(0.73,1.99,1.068);
  MeshSweeps[7] = curve(brooch,brooch+vec3f(0.018,0.12,0.12),c+vec3f(-0.03,0.51,-0.09),
                       c+up*0.443,vec2f(0.027,0.019),1,round_metal,brass);
  for (var k=0u;k<3u;k++) {
    let u = select(vec3f(0.039,0,0),vec3f(0.009,0,0.037),k==1u);
    hoop(8u+2u*k,c+up*(0.406-0.063*f32(k)),u,up*0.052,0.011,iron);
  }
  for (var k=0u;k<6u;k++) {
    let a = 1.04719755*f32(k)+0.15;
    let radial = vec3f(cos(a),0,sin(a));
    MeshSweeps[14u+k] = curve(c+radial*0.102-up*0.197,c+radial*0.154-up*0.119,
      c+radial*0.146+up*0.106,c+radial*0.121+up*0.177,vec2f(0.015,0.013),1,round_metal,iron);
  }
  MeshSweeps[20] = rod(c-up*0.25,c-up*0.207,vec2f(0.081,0.143),forged,iron);
  MeshSweeps[21] = rod(c-up*0.211,c-up*0.185,vec2f(0.144,0.104),forged,brass);
  MeshSweeps[22] = rod(c+up*0.151,c+up*0.177,vec2f(0.138,0.157),forged,brass);
  MeshSweeps[23] = rod(c+up*0.176,c+up*0.256,vec2f(0.157,0.042),forged,iron);
  MeshSweeps[24] = rod(c+up*0.25,c+up*0.272,vec2f(0.047,0.022),forged,brass);
  MeshSweeps[25] = rod(c-up*0.196,c-up*0.130,vec2f(0.071,0.040),forged,brass);
  MeshSweeps[26] = rod(c-up*0.144,c-up*0.076,vec2f(0.020,0.014),vec4f(6,0,1,0),vec4f(0.024,0.018,0.014,0.77));
  MeshSweeps[27] = curve(c-up*0.108,c+vec3f(-0.017,-0.033,0),c+vec3f(0.005,0.056,-0.002),
    c+vec3f(0.029,0.127,0),vec2f(0.061,0.017),0.83,vec4f(0,0,2,-4),vec4f(3.2,1.19,0.16,0.3));
  hoop(28u,brooch,vec3f(0.102,0,0.024),up*0.104,0.020,brass);
  MeshSweeps[30] = rod(brooch+vec3f(-0.115,-0.076,0.015),brooch+vec3f(0.12,0.073,0.038),vec2f(0.020,0.009),round_metal,brass);
}

// Upper selvage follows the twisted ribs; the hem swings back toward the hips.
fn selvage(u:f32,lower:bool) -> vec3f {
  let v = select(0.0,1.0,lower);
  let a = -0.57+2.76*u+v*(0.41-0.13*sin(3.14159*u));
  let h = mix(2.74-0.39*u+0.19*sin(3.14159*u),1.14+0.76*u+0.13*sin(7.4*u),v);
  let r = 1.12-0.15*v;
  let x = r*sin(a);
  let z = r*cos(a)-0.26-0.19*v;
  return vec3f(0.374,1.35,-0.54)+vec3f(0.91330,-0.32557,0.24472)*x+
    vec3f(0.25379,0.92486,0.28325)*(h-1.37)+vec3f(-0.31855,-0.19658,0.92730)*(z+0.58);
}

fn stole(i:u32) -> Sheet {
  let u = f32(i)/8.0;
  let v = f32(i+1u)/8.0;
  // Integer fold cycles seat neighbouring panels on the same seam.
  return Sheet(vec4f(world(selvage(u,false)),1),vec4f(world(selvage(v,false)),0),
    vec4f(world(selvage(u,true)),1),vec4f(world(selvage(v,true)),0.0045),
    vec4f(0,-0.0025,0.002,0),vec4f(2,0.026,0,0),vec4f(0.185,0.014,0.024,0.035));
}

@compute @workgroup_size(1)
fn dress() {
  if VolStateBuf[0].x!=0u { return; }
  let lamp = vec3f(f32({{LX}}),f32({{LY}}),f32({{LZ}}));
  sickle();
  lantern((lamp-origin)/scale);
  for (var i=0u;i<8u;i++) { MeshSheets[i]=stole(i); }
  for (var i=8u;i<32u;i++) { MeshSheets[i]=feather(i-8u); }
  for (var i=32u;i<60u;i++) { MeshSheets[i]=sprout(i-32u); }
  for (var i=0u;i<72u;i++) { VolHairLocks[i]=fell(i); }
  for (var i=72u;i<108u;i++) { VolHairLocks[i]=spine_plume(i-72u); }
  for (var i=108u;i<128u;i++) { VolHairLocks[i]=hairline(i-108u); }

  SceneLights[0]=Emitter(vec4f(lamp,0.32),vec4f(0),vec4f(1.0,0.389,0.083,0.016),vec4f(0.025,0.16,0.38,1));
  for (var i=0u;i<2u;i++) {
    let side = select(-1.0,1.0,i==1u);
    let iris = vec3f(0.485,3.025,1.670)+vec3f(0.97924,-0.06976,0.19034)*(0.46*side)+
      vec3f(0.05158,0.99377,0.09881)*0.057+vec3f(-0.19605,-0.08694,0.97673)*0.423;
    SceneLights[i+1u]=Emitter(vec4f(world(iris),0.079),vec4f(0),vec4f(1,0.33,0.064,0.0035),vec4f(0.025,0.12,0.08,1));
  }
  VolStateBuf[0]=vec4u(1,0,0,0);
}
