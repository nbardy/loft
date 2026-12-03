// Sculpt units. Plant the back directly on the ellipsoidal thorax in ribs().
fn dorsal(r:f32, a:f32) -> vec3f {
  let q = vec3f(1.22*r*cos(a),3.34+0.94*sqrt(max(0.0,1.0-r*r)),-0.40+0.94*r*sin(a));
  return vec3f(0.374,1.35,-0.54)+vec3f(0.91330,-0.32557,0.24472)*q.x+
    vec3f(0.25379,0.92486,0.28325)*(q.y-1.37)+vec3f(-0.31855,-0.19658,0.92730)*(q.z+0.58);
}

fn crown_point(x:f32,y:f32,z:f32) -> vec3f {
  return vec3f(0.485,3.025,1.670)+vec3f(0.97924,-0.06976,0.19034)*x+
    vec3f(0.05158,0.99377,0.09881)*y+vec3f(-0.19605,-0.08694,0.97673)*z;
}

fn lock_curve(a:vec3f,b:vec3f,c:vec3f,d:vec3f,w:f32,seed:f32) -> Lock {
  return Lock(vec4f(world(a),w*scale),vec4f(world(b),w*0.29*scale),
    vec4f(world(c),(seed-0.5)*0.050*scale),vec4f(world(d),0.70+0.30*seed));
}

fn fell(i:u32) -> Lock {
  let flank = select(-1.0,1.0,i>=36u);
  let rank = f32((i%36u)/12u);
  let s = select(vec3f(-0.348,3.594,0.195),vec3f(1.862,2.806,0.787),flank>0);
  let seed = fract(f32(i)*0.618034+0.19);
  let a = -2.12+3.95*(f32(i%12u)+0.20+0.37*rank+0.39*seed)/12.0;
  let out = vec3f(flank*cos(a),0,sin(a));
  let comb = vec3f(-flank*sin(a),0,cos(a))*(0.16*sin(2.6*a+0.7*rank)-0.12);
  let r = 0.84-0.27*rank;
  let root = s+out*r+up*(0.26+0.18*rank+0.06*cos(a));
  let drop = (1.15-0.33*rank)*(0.73+0.57*seed)+0.15*max(flank,0.0);
  return lock_curve(root,root+out*(0.26+0.13*rank)+up*(0.05+0.055*rank)+comb,
    root+out*(0.33+0.15*rank)+comb*1.6-up*(0.47*drop),
    root+out*(0.19+0.11*rank)+comb*2.0-up*drop,0.144+0.035*seed,seed);
}

fn spine_plume(i:u32) -> Lock {
  let rank = f32(i/12u);
  let seed = fract(0.22+0.75488*f32(i));
  let a = (f32(i%12u)+0.41*rank+0.25*seed)*0.523599;
  // Locks part to either side of the nape. Keep the front centre short.
  let front = smoothstep(0.65,1.0,sin(a));
  let root = dorsal(0.22+0.24*rank,a);
  let bend = dorsal(0.53+0.18*rank,a-0.06)+up*0.085;
  let end = dorsal(0.79+0.095*rank,a-0.14);
  let down = (0.13+0.28*rank+0.39*seed)*(1.0-0.76*front);
  let drift = vec3f(0.19*cos(a),0,0.17*sin(a));
  return lock_curve(root,bend,end+drift*0.6+up*0.09,end+drift-up*down,0.17+0.044*seed,seed);
}

fn hairline(i:u32) -> Lock {
  let seed = fract(f32(i)*0.618034+0.63);
  let a = (f32(i)+0.27*seed)*0.314159;
  let x = cos(a);
  let z = sin(a);
  let side = abs(x);
  let root = crown_point(0.31*x,0.59,-0.09+0.21*z);
  let brow = max(z,0.0);
  let tip = crown_point(0.72*x,0.48-0.42*side*seed-0.10*(1.0-brow),-0.10+0.42*z);
  return lock_curve(root,crown_point(0.50*x,0.74,-0.09+0.30*z),
    crown_point(0.68*x,0.61,-0.09+0.38*z),tip,0.089+0.042*seed,seed);
}

fn feather(i:u32) -> Sheet {
  let rank = f32(i/12u);
  let k = f32(i%12u);
  let seed = fract(0.41+k*0.618034+rank*0.37);
  let a = (k+0.42*rank+0.16*seed)*0.523599;
  let r = 0.075+rank*0.42;
  let t = 0.60+0.33*rank+0.045*seed;
  let fall = 0.06*rank*(1.0-smoothstep(0.65,1.0,sin(a)));
  return Sheet(vec4f(world(dorsal(r,a-0.40)),1),vec4f(world(dorsal(r,a+0.40)),0.001),
    vec4f(world(dorsal(t,a-0.33)-up*fall),1),vec4f(world(dorsal(t,a+0.26)-up*fall),0.0021),
    vec4f(0),vec4f(2,0.12,0.004,4),vec4f(0,0,0,0));
}

// Raised blades clear the wool at the shoulders and leave a window over the brow.
fn sprout(i:u32) -> Sheet {
  let seed=fract(.19+f32(i)*.618034);
  var a=f32(i%8u)*.67-2.35+.18*seed;
  var root=select(vec3f(-.348,3.594,.195),vec3f(1.862,2.806,.787),i>=8u);
  var spread=.72+.32*seed;
  var rise=.38+.44*seed;
  if i>=16u {
    a=2.399963*f32(i);
    root=crown_point(.25*cos(a),.56,-.14+.16*sin(a));
    spread=.37+.20*seed;
    rise=.32+.23*seed;
  } else {
    let flank=select(-1.,1.,i>=8u);
    a=select(3.14159-a,a,flank>0.);
    root+=vec3f(.53*cos(a),.34,.51*sin(a));
  }
  let side=vec3f(-sin(a),.28*cos(a+4.*seed),cos(a));
  let reach=vec3f(spread*cos(a),rise,spread*sin(a));
  let width=select(.25,.145,i>=16u)*(.86+.28*seed);
  return Sheet(vec4f(world(root-width*side),1),vec4f(world(root+width*side),.001),
    vec4f(world(root+reach-width*side),1),vec4f(world(root+reach+width*side),.0015),
    vec4f(0,-.008,0,0),vec4f(0,0,.007,4),vec4f(0));
}
