// A tensile opening, a shell-shaped flake bed and a displaced hackly shelf.
// All coordinates are in an orthonormal rest frame. Scale the domain and
// output together so the Lipschitz bound is identical on finger and shoulder.
struct FractureCut { height: f32, across: f32, cause: u32, tangent: vec3f }
fn fracture_cut(p: vec3f, scale: f32, seed: u32) -> FractureCut {
    let bits = continuum_hash(seed);
    let angle = 1.95*(f32(bits&1023u)/1023.-.5);
    let phase = 6.28318*f32((bits>>10u)&1023u)/1023.;
    let axis = vec2f(cos(angle),sin(angle));
    let q = p/scale;
    let t = dot(q.xy,axis)+.32*sin(phase);
    let y = dot(q.xy,vec2f(-axis.y,axis.x));
    let z = q.z;
    return fracture_profile(t,y,z,scale,phase,axis);
}

// A rigid chart may pin the same B+H profile to a known flaw in the host.
fn fracture_profile(t: f32,y: f32,z: f32,scale: f32,phase: f32,axis: vec2f) -> FractureCut {
    let bend = .12*sin(4.1*t+1.8*z+phase)+.043*sin(9.*t-2.1*z+phase);
    let c = y-.19*z-bend-.15*sin(phase);
    let width = .069+.035*cos(4.7*t-2.2*z+phase)+.021*sin(10.*t+.9*z);
    let floor_h = .077+.018*sin(5.*t+phase)+.009*cos(3.*z-t);
    // Shallow inclined cleavage chips eat into the lip while the bed stays
    // broad and still. The positive part arrests in a finite tensile tip.
    let chips = .013*sin(24.*t+7.*z+phase+.85*sin(5.*t))+.008*abs(sin(43.*t-9.*z));
    let arrest = .39*(1.68-abs(t+.14*z));
    let vein = min(arrest,min(.96*(width-abs(c+chips)),floor_h));
    let split = c-.27*(t-.32)+.022*sin(10.*t-2.*z+phase);
    let daughter = min(.79*(.038-abs(split)),.24*(.48-abs(t-.52+.09*z)));

    // A tilted, off-centre lens joins one bank. Its curved bed planes down
    // into the slip at one end and arrests abruptly at the opposite lip.
    let u = t-.31+.12*z+.24*cos(phase);
    let v = c-.066+.041*sin(4.*t+phase);
    let r2 = .19*u*u+v*v;
    let bowl = .156*(1.-min(1.,r2/.031));
    // Flake-front serrations are limited to the exposed rim of the basin.
    let basin = min(bowl,.19-abs(v+.56*chips));
    let run = t+.42-.12*z;
    let bank = c+.073+.022*sin(8.*run)+.64*chips;
    let edge = max(1.20*abs(bank),max(.38*run+.48*bank,-.49*run+.23*bank));
    let shelf = min(.104-edge,.055+.016*abs(sin(9.*run+1.5*z)));
    let tensile = max(vein,daughter);
    let h = max(tensile,max(basin,shelf));
    let cause = select(select(0u,1u,shelf>=tensile),2u,basin>max(tensile,shelf));
    return FractureCut(scale*max(h,0.),scale*c,cause,vec3f(axis,0.));
}

// |grad c| < 1.43; |grad v| < 1.55. The lens Jacobian norm is
// bounded by its Frobenius norm (<1.62). Thus |grad basin| <=
// 2*.156/sqrt(.031)*1.62 < 2.88. The vein and shelf each stay below
// 2.8 including the cleavage-chip slope (<.74). Max/min preserve the largest bound, including at sharp ledges.
const FRACTURE_LIP = 2.90;
fn fracture_step(base: f32, base_lip: f32, h: f32) -> f32 {
    return max(base/base_lip,(base+h)/(base_lip+FRACTURE_LIP));
}
