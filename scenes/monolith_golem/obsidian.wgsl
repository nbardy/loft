{{GLINTS}}

struct Cleavage {
  offset: vec3f,
  cross_edge: vec3f,
  edge: f32,
  seed: f32,
}

// Jittered lattice cells in a common 3D chart keep veins continuous across
// the sculpt and provide a stable seed and gradient for each cleavage plane.
fn cleavage(q: vec3f) -> Cleavage {
  let base = floor(q-.5);
  var d1 = 1e3;
  var d2 = 1e3;
  var a = vec3f(0);
  var b = vec3f(0);
  var seed = 0.;
  for (var i = 0u; i < 8u; i++) {
    let cell = base + vec3f(f32(i&1u),f32((i>>1u)&1u),f32(i>>2u));
    let key = vec3i(cell);
    let h = vec3f(lattice(key),lattice(key+vec3i(57,17,103)),lattice(key+vec3i(149,59,19)));
    let off = cell+.5+.60*(h-.5)-q;
    let d = dot(off,off);
    if d < d1 {
      d2 = d1; b = a;
      d1 = d; a = off; seed = h.z;
    } else if d < d2 {
      d2 = d; b = off;
    }
  }
  let cross_edge = b-a;
  let inv_len = inverseSqrt(max(dot(cross_edge,cross_edge),1e-6));
  return Cleavage(-a,cross_edge*inv_len,.5*(d2-d1)*inv_len,seed);
}

fn stone_warp(p: vec3f) -> vec3f {
  let a = sin(p.yzx*7.7+p.zxy*3.9);
  return .019*a+.0045*sin(p.zxy*35.+a*2.3);
}

fn fracture(c: Cleavage, frequency: f32, width: f32, fp: f32) -> f32 {
  let width_px = .55*fp*frequency;
  return (1.-smoothstep(max(width-.55*width_px,0.),width+width_px,c.edge))
         *min(1.,width/max(.70*width_px,1e-5));
}

fn volcanic_surface(site: StoneSite, variant: u32, primary: bool) -> StoneSurface {
  let p = site.p;
  let n = site.n;
  let fp = site.footprint;
  let q = p+stone_warp(p);
  let flow = sin(p*vec3f(8.2,9.7,10.8)+sin(p.yzx*3.7)*1.8);
  let glass = vec3f(.0068,.0079,.0095)*(.83+.29*site.tone);
  var base = glass;
  var rough = .066;
  var dry = 0.;
  var bump = .024*flow;
  var emission = vec3f(0);
  var flakes = 0.;
  let chips = site.wear*smoothstep(.41,.74,grain3(p*16.3))*(1.-.64*site.cavity);
  switch variant {
    case 0u: {
      let drift = q+vec3f(.035,-.023,.031)*sin(q.yzx*6.2+flow*.49);
      let c = cleavage(drift*vec3f(4.6,5.1,5.4));
      let f = cleavage((q+.014*flow)*14.);
      let fabric = grain3(q*9.8);
      let white = .10+.90*smoothstep(.33,.75,fabric*.76+.24*c.seed);
      let main = fracture(c,5.1,mix(.004,.017,c.seed),fp)*white;
      let branches = fracture(f,14.,.008,fp)
                     *smoothstep(.44,.71,fabric)*(.21+.79*exp(-7.*c.edge));
      let quartz = max(main,.73*branches);
      let scars = .94*chips*smoothstep(.34,.61,grain3(q*9.6));
      base = mix(glass,vec3f(.44,.47,.50),quartz*.88);
      base = mix(base,vec3f(.19,.21,.23),scars);
      dry = max(quartz,scars);
      bump += .24*c.cross_edge*main+.12*f.cross_edge*branches;
    }
    case 1u: {
      let c = cleavage((p+.25*stone_warp(p))*3.8);
      let shoulder = normalize(n + .52*normalize(c.offset+vec3f(.19,.43,-.26)));
      let flat = normalize(round(shoulder*5.)*.2);
      let face = c.offset- n*(.72*dot(c.offset,n));
      let r = length(face);
      let phase = (r+.067*sin(4.5*c.offset.y+2.*c.seed))*69.;
      let rings = pow(.5+.5*cos(phase),6.)*bl_octave_weight(54.,fp,1.);
      let chip_edge = fracture(c,3.8,.022,fp);
      let trough = rings*smoothstep(.22,.72,c.seed)*(.29+.71*smoothstep(.21,.7,r));
      dry = max(.86*chip_edge,max(.85*chips,.80*trough));
      base = mix(glass,vec3f(.18,.179,.169),max(.30*chip_edge,.52*trough));
      bump = .88*(flat-n)+normalize(face+vec3f(1e-5))*(.105*sin(phase))+.09*chip_edge*c.cross_edge;
      rough = .085;
    }
    case 2u: {
      let cloud = grain3(p*3.8)+.42*grain3(q*10.2)+.13*grain3(q*28.);
      let chart = dot(p,vec3f(.64,.43,-.53))+.12*sin(4.2*p.y-3.4*p.z+2.*cloud)
                +.049*sin(12.*p.x+11.*p.z+3.*cloud)+.019*flow.y;
      let fold = abs(sin(chart*13.+1.5*cloud));
      let gauze = exp(-5.5*fold)*smoothstep(.41,.97,cloud);
      let threads = exp(-24.*fold)*smoothstep(.65,1.09,cloud);
      let cloudy = vec3f(.023,.030,.042)*smoothstep(.71,1.22,cloud);
      base = vec3f(.013,.015,.019)+cloudy+vec3f(.28,.29,.33)*gauze+vec3f(.18,.20,.21)*threads;
      flakes = .24+.76*smoothstep(.58,.95,cloud);
      dry = .31*gauze+.18*chips;
      bump = .045*flow+.033*gauze*vec3f(.64,.43,-.53);
      rough = .125+.029*gauze;
    }
    case 3u: {
      let c = cleavage(p*12.4);
      let c2 = cleavage((p+vec3f(.02,.15,.05))*21.);
      let basis = openpbr_frame(n,vec3f(1,.38,.19));
      let v = transpose(basis)*c.offset;
      let a = atan2(v.y,v.x+1e-6)+c.seed*9.;
      let lobes = pow(.5+.5*cos(6.*a),2.);
      let branches = .30*pow(.5+.5*cos(12.*a+.8),4.);
      let r = length(v*vec3f(1.,1.,1.27));
      let radius = mix(.12,.28,c.seed)*(.61+.29*lobes+branches);
      let flower = (1.-smoothstep(radius-.025,radius+.05+fp*5.,r))*smoothstep(.29,.64,c.seed);
      let bud = .48*(1.-smoothstep(.044,.088+fp*9.,length(c2.offset)))*smoothstep(.63,.87,c2.seed);
      let ash = smoothstep(.18,.72,site.cavity)*(.50+.46*grain3(q*17.));
      dry = max(max(flower,bud),ash);
      base = mix(glass,vec3f(.38,.40,.394),max(flower,.63*bud));
      base = mix(base,vec3f(.16,.158,.147),ash*.79);
      rough = .068;
    }
    default: {
      let c = cleavage((p+.6*stone_warp(p))*7.5);
      let crack = fracture(c,7.5,.025,fp);
      let hot = crack*smoothstep(.44,.86,c.seed)*smoothstep(.05,.70,site.cavity+.14*site.wear);
      let seam = max(site.fire,.54*hot);
      let crust = max(smoothstep(.14,.69,site.cavity),.48*chips);
      dry = max(crust,.66*crack);
      base = mix(glass,vec3f(.041,.032,.027),dry);
      emission = vec3f(5.1,1.14,.085)*seam*seam*(.47+.53*grain3(q*24.));
      bump += .21*crack*c.cross_edge;
      rough = .084;
    }
  }
  if primary && dry > .08 && variant != 2u {
    // CC0 pitted-rock relief is confined to fractured mineral. Its unresolved
    // slopes are folded once while the continuous glass retains a narrow lobe.
    let relief = stone_relief(site,2.0);
    let scale = .36*dry;
    bump += scale*relief.slope;
    rough = bl_fold_roughness(mix(rough,.79,dry),relief.slope_variance*scale*scale,1.);
  } else {
    rough = mix(rough,select(.80,.38,variant==2u),dry);
  }
  // Perturbations change shading only. Offset rays with the geometric normal.
  let faced = normalize(n+bump-n*dot(bump,n));
  return StoneSurface(base,faced,rough,0.,.5,0.,flakes,emission,1.,vec3f(0));
}
