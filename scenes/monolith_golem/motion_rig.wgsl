// Layout shared by the simulation, stone assembly and lossless readback.
// Per tick: three rigid anchors and rotations, face, COM, four chains of five words, event.
const WORDS = 32u;
const HZ = 96.;
const LAST = 768u;
const TURN = -0.92;
const HIPS = vec3f(0.,0.95,-0.45);
const NECK = vec3f(-0.06,2.02,0.44);
const SKULL = vec3f(-0.06,2.08,0.73);
struct Bones { socket: vec3f, hinge: vec3f, tip: vec3f }
fn bind_chain(i: u32) -> Bones {
  let s = select(-1.,1.,(i & 1u) != 0u);
  if i < 2u {
    return Bones(vec3f(s*1.19,select(2.48,2.34,i==1u),-0.02),
      vec3f(s*1.43,1.49,select(0.09,0.35,i==1u)),vec3f(s*1.49,0.45,select(0.72,0.98,i==1u)));
  }
  return Bones(vec3f(s*0.62,1.06,-0.52),vec3f(s*0.84,0.70,-0.14),vec3f(s*0.77,0.225,-0.63));
}
fn yaw(a: f32) -> vec4f { return vec4f(0.,sin(a*0.5),0.,cos(a*0.5)); }
fn pitch(a: f32) -> vec4f { return vec4f(sin(a*0.5),0.,0.,cos(a*0.5)); }
fn roll(a: f32) -> vec4f { return vec4f(0.,0.,sin(a*0.5),cos(a*0.5)); }
fn orient(y: f32,p: f32,r: f32) -> vec4f { return {{MUL}}(yaw(y),{{MUL}}(pitch(p),roll(r))); }
