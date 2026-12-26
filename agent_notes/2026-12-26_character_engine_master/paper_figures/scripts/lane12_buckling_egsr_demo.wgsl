//@import "../../../stdlib/core/frame_uniform.wgsl" as sys

/* One deterministic press and release per 240 submitted frames. The key
   traverses a complete loop in two presses. All positions use panel units. */
@group(1) @binding(0) var<storage, read> Pose: array<vec4f>;
@group(1) @binding(1) var<storage, read> ArclengthLUT: array<f32>;
@group(2) @binding(0) var<storage, read_write> Motion: array<vec4f>;

const KEY = 4.0;
const INV_PI = 0.31830988618;

@compute @workgroup_size(1)
fn advance() {
    let tick = (u32(Motion[0].w) + 1u) % 480u;
    let a = f32(tick) * (6.28318530718 / 480.0);
    let push = 0.5 + 0.5*cos(2.0*a + 0.6);
    let l = normalize(vec3f(0.35 + 0.42*sin(a), -0.46 + 0.18*cos(a), 0.85));
    let h = normalize(l + vec3f(0,0,1));
    Motion[0] = vec4f(l, f32(tick));
    Motion[1] = vec4f(h, 0.035 + 0.965*pow(1.0-h.z,5.0));
    Motion[2] = vec4f(push, 1.0-0.14*push, 0.0, 0.0);
}

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(4.0*f32(i&1u)-1.0, 2.0*f32(i&2u)-1.0, 0, 1);
}

/* Effective full-period slope density. For the two nodes ±q/sqrt(2)
   every residual except E_{4k}=(-1)^(k+1) vanishes. Summing the geometric
   series gives P=rho^4/(1+rho^4), including the infinite harmonic tail. */
fn cmul(a: vec2f, b: vec2f) -> vec2f {
    return a.x*b + a.y*vec2f(-b.y,b.x);
}
fn cinv(a: vec2f) -> vec2f {
    return vec2f(a.x,-a.y)/max(dot(a,a),1e-12);
}
fn pole_residual(z: vec2f, q: f32) -> vec4f {
    let a = cmul(z,z)-vec2f(q*q,0);
    let t = sqrt(max(0.5*(length(a)-a.x),1e-12));
    let root = vec2f(0.5*a.y/t,t);
    let inv = cinv(root);
    let rho = q*cinv(z+root);
    let r2 = cmul(rho,rho);
    let r4 = cmul(r2,r2);
    let den = cinv(vec2f(1,0)+r4);
    let p = cmul(r4,den);
    let dp = 4.0*cmul(p,den);
    return vec4f(-2.0*cmul(inv,p), 2.0*cmul(cmul(inv,inv),dp+cmul(cmul(z,inv),p)));
}

/* h in (T,B,N), T across crests. The projected tangent after buckling
   is (T+sN)/sqrt(1+s²). D(s) is rational even when ax differs from ay. */
struct KeyLobe {
    nv: vec2f,
    nl: vec2f,
    nh: vec2f,
    abc: vec3f,
    k: f32,
    scale: f32,
}

fn lobe(n: vec3f, across: vec3f, widths: vec2f) -> KeyLobe {
    let h = Pose[1].xyz;
    let l = Pose[0].xyz;
    let x = dot(h,across);
    let y = dot(h,cross(n,across));
    let z = dot(h,n);
    let w = 1.0/(widths*widths);
    let abc = vec3f(x*x+z*z*w.x+y*y*w.y, x*z*(w.x-1.0), z*z+x*x*w.x+y*y*w.y);
    let alpha = widths.x*widths.y;
    let k0 = 1.0+sqrt(sqrt(alpha));
    return KeyLobe(vec2f(n.z,-across.z), vec2f(dot(l,n),-dot(l,across)), vec2f(z,-x),
                   abc, 0.125*k0*k0, 0.25*INV_PI*Pose[1].w/alpha);
}

fn sample_pair(b: KeyLobe, s: vec2f) -> vec4f {
    let len2 = 1.0+s*s;
    let inv = inverseSqrt(len2);
    let nv = max((b.nv.x+b.nv.y*s)*inv,vec2f(0.001));
    let nl = max((b.nl.x+b.nl.y*s)*inv,vec2f(0.0));
    let m = nl / ((nv*(1.0-b.k)+b.k)*(nl*(1.0-b.k)+b.k));
    let d = len2 / ((b.abc.x*s+2.0*b.abc.y)*s+b.abc.z);
    let value = select(vec2f(0.0),m*d*d,b.nh.x+b.nh.y*s>vec2f(0.0));
    return vec4f(b.scale*value,m);
}

fn arcsine(b: KeyLobe, q: f32) -> f32 {
    let r = q*0.70710678119;
    let samples = sample_pair(b, vec2f(-r,r));
    let base = 0.5*(samples.x+samples.y);
    let gain = smoothstep(0.42,0.55,b.nh.x)*smoothstep(0.0,0.12,b.nh.x-q*abs(b.nh.y))
              *smoothstep(0.02,0.04,q)*smoothstep(0.001,0.005,2.0*r);
    if gain <= 0.0 { return base; }
    let u = -b.abc.y/b.abc.x;
    let t2 = max(b.abc.z/b.abc.x-u*u,1e-12);
    let t = sqrt(t2);
    let poles = pole_residual(vec2f(u,t),q);
    let i1 = poles.y/t;
    let iy = poles.x;
    let i2 = (i1-poles.z)/(2.0*t2);
    let iy2 = poles.w/(2.0*t);
    let c = 1.0+u*u-t2;
    let j = 2.0*c+4.0*u*u;
    let h2 = c*c-4.0*u*u*t2;
    let e0 = j*i1+4.0*u*iy+h2*i2+4.0*u*c*iy2;
    let e1 = j*iy-4.0*u*t2*i1+h2*iy2+4.0*u*c*(i1-t2*i2);
    let slope = (samples.w-samples.z)/(2.0*r);
    let corr = samples.z*e0+slope*(e1+(r+u)*e0);
    return max(0.0, base+gain*b.scale*corr/(b.abc.x*b.abc.x));
}

/* Diagnostic pane only. Physicists' Hermite nodes scaled by q integrate
   N(0,q²/2), exactly matching the arcsine variance, without an extra sqrt(2). */
fn gaussian(b: KeyLobe, q: f32) -> f32 {
    let x = array<f32,8>(0.273481046,0.822951449,1.380258539,1.951787991,
                          2.546202158,3.176999162,3.869447905,4.688738939);
    let w = array<f32,8>(0.507929479,0.280647459,0.0838100414,0.0128803115,
                          9.32284009e-4,2.71186009e-5,2.32098084e-7,2.65480747e-10);
    var sum = 0.0;
    for (var i=0u; i<8u; i++) {
        let s = x[i]*q;
        let pair = sample_pair(b,vec2f(-s,s));
        sum += w[i]*(pair.x+pair.y);
    }
    return sum*0.56418958355;
}

fn peak_slope(excess: f32) -> f32 {
    let x = 255.0*sqrt(saturate(4.0*excess));
    let j = min(u32(x),254u);
    return mix(ArclengthLUT[j],ArclengthLUT[j+1u],x-f32(j));
}

/* Cell value and continuous analytic gradient. Sampling in the rest chart
   keeps pores, grain and the weave attached to the moving material. */
fn grain(p: vec2f) -> vec3f {
    let cell = vec2u(floor(p+512.0));
    var h = cell.x*1597334677u + cell.y*3812015801u
            + vec4u(0u,1597334677u,3812015801u,1114383182u);
    h = (h^(h>>vec4u(16u)))*2246822519u;
    h = h^(h>>vec4u(13u));
    let c = vec4f(h)*2.32830643654e-10;
    let t = fract(p);
    let v = t*t*(3.0-2.0*t);
    let a = mix(c.xz,c.yw,vec2f(v.x));
    let dx = mix(c.y-c.x,c.w-c.z,v.y);
    return vec3f(mix(a.x,a.y,v.y),6.0*t*(1.0-t)*vec2f(dx,a.y-a.x));
}

struct Patch {
    rest: vec2f,
    fold: vec2f,
    phase: vec2f,
    micro: vec2f,
    rgb: vec3f,
    widths: vec2f,
}

/* Each handler supplies exact derivatives of its broad relief in the rest
   chart. Resolved pores/yarns affect shading only, never stored slack. */
fn cheek(r: vec2f, push: f32, detail: f32) -> Patch {
    let base = -vec2f(0.37,0.32)*(r+vec2f(0.12,0.09));
    let width = 1.0+0.32*r.x;
    let v = (r.y+0.14*r.x*r.x-0.09*r.x)/width;
    let grad = vec2f(0.28*r.x-0.09-0.32*v,1.0)/width;
    let d = r+vec2f(0.05,0.07);
    let window = exp(-dot(d*d,vec2f(1.45,3.7)));
    let wave = 24.0*v;
    let z = 0.5+0.5*cos(wave);
    let fold = 0.021*push*window*z*z*z*(48.0*sin(wave)*grad+z*vec2f(2.9,7.4)*d);
    let g = grain(99.0*r);
    let tone = 0.9 + 0.2*grain(9.0*r).x + detail*0.12*(g.x-0.5);
    return Patch(base,fold,grad,0.062*detail*g.yz,vec3f(0.081,0.038,0.024)*tone,vec2f(0.25));
}

fn silk(r: vec2f, push: f32, detail: f32) -> Patch {
    let base = -vec2f(0.30,0.10)*r;
    let v = r.y+0.18*sin(2.75*r.x)-0.04*r.x;
    let grad = vec2f(0.495*cos(2.75*r.x)-0.04,1.0);
    let fold = -push*grad*(0.48*sin(10.0*v+0.4)+0.22*sin(21.0*v+1.2));
    let a = vec2f(344.0,294.0)*r;
    let yarn = cos(a);
    let over = 0.5+0.5*yarn.x*yarn.y;
    let warp = vec2f(over,1.0-over);
    let tone = 1.0+detail*0.18*dot(warp,yarn);
    return Patch(base,fold,grad,0.094*detail*warp*sin(a),vec3f(0.065,0.26,0.31)*tone,vec2f(0.15,0.32));
}

fn leather(r: vec2f, push: f32, detail: f32) -> Patch {
    let base = -vec2f(0.18,0.32)*(r-vec2f(0.05,0.18));
    let v = r.y+0.12*r.x*r.x-0.04*sin(4.0*r.x);
    let grad = vec2f(0.24*r.x-0.16*cos(4.0*r.x),1.0);
    let groove = 0.5+0.5*cos(11.0*v);
    let fold = push*grad*(0.96*groove*sin(11.0*v)+0.22*cos(6.0*v));
    let g = grain(r*vec2f(45,68));
    let ridge = g.x-0.50;
    let valley = exp(-110.0*ridge*ridge);
    let pore = grain(120.0*r);
    let bump = detail*(0.35*ridge*valley*g.yz+0.038*pore.yz)+0.05*ridge*valley*g.yz;
    let tone = 1.08-0.26*valley+0.18*detail*(pore.x-0.5);
    return Patch(base,fold,grad,bump,vec3f(0.154,0.052,0.022)*tone,vec2f(0.32,0.19));
}

fn material(index: u32, r: vec2f, push: f32, detail: f32) -> Patch {
    switch index {
        case 1u: { return silk(r,push,detail); }
        case 2u: { return leather(r,push,detail); }
        default: { return cheek(r,push,detail); }
    }
}

fn heat(x: f32) -> vec3f {
    let low = mix(vec3f(0.003,0.008,0.026), vec3f(0.014,0.168,0.31),saturate(x/0.075));
    let mid = mix(low,vec3f(0.83,0.203,0.057),saturate((x-0.075)/0.275));
    return mix(mid,vec3f(1.0,0.908,0.52),saturate((x-0.35)/0.65));
}

fn specimen(index: u32, p: vec2f, detail: f32) -> vec3f {
    let axes = array<vec2f,4>(vec2f(1,0),vec2f(0.6,0.8),vec2f(0.8,-0.6),vec2f(1,0));
    let a = axes[index];
    let plane = mat2x2f(a, vec2f(-a.y,a.x));
    let inv = vec2f(1.0,1.0/Pose[2].y);
    let r = (transpose(plane)*p)*inv;
    let b = material(index,r,Pose[2].x,detail);
    let slope = (b.rest+b.fold)*inv;

    /* For the graph (x,lambda*y,H), the physical gradient of an advected
       scalar is its horizontal covector projected onto the tangent plane.
       Compare against the *curved* rest graph, so push=0 stores no length. */
    let g0 = vec3f(b.phase,0);
    let n0 = normalize(vec3f(-b.rest,1));
    let k0 = length(g0-dot(n0,g0)*n0);
    let g = vec3f(plane*(b.phase*inv),0);
    let live = normalize(vec3f(-(plane*slope),1));
    let k = length(g-dot(live,g)*live);
    let q = peak_slope(0.13*max(k/k0-1.01,0.0));
    let n = normalize(vec3f(-(plane*(slope+b.micro*inv)),1));
    let across = normalize(g-dot(n,g)*n);
    let lamp = lobe(n,across,b.widths);
    let signal = arcsine(lamp,q);
    if index==3u {
        return heat(10.0*KEY*abs(gaussian(lamp,q)-signal));
    }
    let irradiance = vec3f(0.30,0.34,0.42)*(0.68+0.32*n.z);
    let key = KEY*vec3f(1.0,0.93,0.85);
    let rgb = b.rgb*(irradiance+key*max(0.0,lamp.nl.x)*INV_PI)+key*signal;
    let x = 1.36*rgb;
    return saturate((x*(2.51*x+0.03))/(x*(2.43*x+0.59)+0.14));
}

/* Six scan lines per glyph, most significant nibble first. */
fn caption(index: u32, cell: vec2f) -> vec3f {
    let bg = vec3f(0.009,0.013,0.019);
    let fg = vec3f(0.86,0.88,0.87);
    let title = array<vec4u,9>(
        vec4u(0xe9999e,0x78611e,0x88888f,0x788b97),
        vec4u(0x699f99,0xe4444e,0xf88e8f,0x699f99),
        vec4u(0xe99ea9,0x88888f,0x699f99,0x999996),
        vec4u(0x9accA9,0x9acca9,0xf22222,0x78611e),
        vec4u(0,0,0x999f99,0x78611e),
        vec4u(0x78611e,0,0xf88e8f,0),
        vec4u(0x9acca9,0,0xe99ea9,0x262227),
        vec4u(0xe4444e,0,0,0x699996),
        vec4u(0x9ddbb9,0,0,0x996699)
    );
    let xy = floor((cell-vec2f(0.036,0.948))*256.0);
    if all(xy>=vec2f(0.0)) && all(xy<vec2f(54,6)) {
        let q = vec2u(xy);
        let bit = (5u-q.y)*4u + 3u - min(q.x%6u,3u);
        let glyph = title[q.x/6u][index];
        if q.x%6u<4u && ((glyph>>bit)&1u)!=0u { return fg; }
    }
    if cell.x>0.66 && cell.x<0.963 && abs(cell.y-0.960)<0.007 {
        let v = (cell.x-0.66)/0.303;
        if index==3u { return heat(v); }
        return select(vec3f(0.05,0.064,0.09), vec3f(0.46,0.77,0.68), v<Pose[2].x);
    }
    return bg;
}

@fragment fn show(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let size = vec2f(sys::frame.size.xy);
    let uv = 2.0*px.xy/size;
    let cell = fract(uv);
    let pane = vec2u(uv);
    let index = pane.x+2u*pane.y;
    if min(min(cell.x,cell.y),min(1.0-cell.x,1.0-cell.y))<0.004 {
        return vec4f(0.003,0.004,0.007,1);
    }
    if cell.y>=0.922 { return vec4f(caption(index,cell),1); }
    let p = 2.0*(cell-vec2f(0.5,0.461))*vec2f(size.x/size.y,1.0);
    let detail = smoothstep(560.0,960.0,size.y);
    return vec4f(specimen(index,p,detail),1);
}
