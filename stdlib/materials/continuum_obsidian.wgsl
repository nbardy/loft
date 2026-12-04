// Bind ContinuumBank for reading and include continuum.wgsl before this file.
@group(1) @binding(7) var<storage,read> ContinuumBank: array<ContinuumRow>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }

// Uncoated volcanic glass: ((1.50 - 1)/(1.50 + 1)) squared.
const OBSIDIAN_F0 = .04;
struct ObsidianSurface { albedo: vec3f, normal: vec3f, roughness: f32, f0: f32 }
struct GlassImpact { center: vec2f, along: vec2f, span: f32, scale: f32, key: u32 }

fn glass_random(key: u32) -> f32 { return f32(continuum_hash(key)>>8u)/16777216.; }
fn glass_key(cell: vec2i, seed: u32) -> u32 {
    let u = bitcast<vec2u>(cell);
    return continuum_hash(u.x^continuum_hash(u.y^continuum_hash(seed)));
}
// Outcrop flaws occupy independently subdivided rock volumes. A long healed
// fracture can cross several metres beside a cluster of hand-sized chips.
fn glass_impact(chart: vec2f, seed: u32) -> GlassImpact {
    var size = 3.04;
    for (var level=0u;level<3u;level++) {
        let cell = vec2i(floor(chart/size));
        if glass_random(glass_key(cell,seed+631u*level)+9u) < .22+.13*f32(level) { break; }
        size *= .5;
    }
    let cell = vec2i(floor(chart/size));
    let k = glass_key(cell,seed+u32(size*100.)*19u);
    let a = (glass_random(k)-.5)*3.0;
    let c = (vec2f(cell)+.5+(.5-vec2f(glass_random(k+1u),glass_random(k+2u)))*.18)*size;
    return GlassImpact(c,vec2f(cos(a),sin(a)),.19+.11*glass_random(k+3u),size/.76,k);
}
fn glass_noise(p: vec2f,k: u32) -> f32 {
    let i = vec2i(floor(p));
    let t = fract(p);
    let w = t*t*(3.-2.*t);
    return mix(mix(glass_random(glass_key(i,k)),glass_random(glass_key(i+vec2i(1,0),k)),w.x),
               mix(glass_random(glass_key(i+vec2i(0,1),k)),glass_random(glass_key(i+vec2i(1),k)),w.x),w.y);
}
fn glass_grit(p: vec3f,seed: u32) -> f32 {
    let z = bitcast<u32>(i32(floor(p.z)));
    return mix(glass_noise(p.xy,seed^continuum_hash(z)),glass_noise(p.xy,seed^continuum_hash(z+1u)),
               smoothstep(0.,1.,fract(p.z)));
}
// Integrated stress direction (1,dy/dx). The broad bend, kink and fine
// deflection share a root. A daughter inherits the tangent at takeoff.
fn glass_path(x: f32, k: u32) -> vec2f {
    let phase = 6.28*glass_random(k+4u);
    let a = x*17.+phase;
    let b = x*53.+phase*1.8;
    let c = x*183.+phase*.7;
    return vec2f(.016*sin(a)+.005*abs(sin(b))+.0016*sin(c),
                 .272*cos(a)+.265*cos(b)*sign(sin(b))+.2928*cos(c));
}
fn glass_anchor(seed: u32) -> vec3f {
    let e = glass_impact(vec2f(.38),seed);
    let side = vec2f(-e.along.y,e.along.x);
    return vec3f(e.center + side*glass_path(0.,e.key).x*e.scale,0.);
}
// Returns signed distance to a bounded curve strip and its slope at the
// closest abscissa. Beyond a tip the distance grows, so bevels arrest too.
fn glass_segment(x: f32,y: f32,span: vec2f,k: u32,turn: f32) -> vec2f {
    let t = clamp(x,span.x,span.y);
    let path = glass_path(t,k);
    let bend = t-span.x;
    let slope = path.y+turn*(.38+3.4*bend);
    let delta = y-path.x-turn*bend*(.38+1.7*bend);
    return vec2f(sign(delta+1e-12)*length(vec2f(x-t,delta*inverseSqrt(1.+slope*slope))),slope);
}
// Oblique bedding exposes flow on a frontal cut as well as a flank. Keep the
// Z derivative negative even after warping, so the slab can locate a bed by depth.
fn glass_flow(p: vec3f,seed: u32) -> vec4f {
    let k0 = vec3f(2.3,-1.7,1.1);
    let k1 = vec3f(5.,3.8,-2.5);
    let phi = 6.28*glass_random(seed);
    let axis = normalize(vec3f(.58+.14*sin(phi),.64+.16*cos(phi),-.50));
    let fold = vec3f(10.8,-7.3,1.4);
    let a = dot(p,fold)+1.2*sin(dot(p,k0)-phi);
    return vec4f(dot(p,axis)+.092*sin(dot(p,k0)+phi)+.031*sin(dot(p,k1)-phi)+.022*sin(a),
                 axis+.092*cos(dot(p,k0)+phi)*k0+.031*cos(dot(p,k1)-phi)*k1+
                 .022*cos(a)*(fold+1.2*cos(dot(p,k0)-phi)*k0));
}
// A plume has an independent envelope and internal folds. The slow eddy turns
// the long smoke axis locally; no layer index, repeat length or global stripe direction.
fn veil_plume(p: vec3f,seed: u32) -> vec3f {
    let eddy = glass_grit(p*1.65,seed+984u);
    let angle = 5.2*(eddy-.5);
    let turn = vec2f(cos(angle),sin(angle));
    let warp = vec3f(eddy,glass_grit(p*2.1,seed+92u),glass_grit(p*1.4,seed+311u))-.5;
    let q = p+.34*warp;
    // Shear through the volume in fixed rest coordinates. Rotate the warp
    // displacement, never the absolute position, so the scale holds over 10 m.
    let a = dot(p,normalize(vec3f(.43,.28,-.86)));
    let w = vec3f(a*2.6, q.y*7.2+2.4*dot(warp.xz,turn),q.x*4.7+.9*warp.y);
    let fold = glass_grit(w,seed+457u);
    let curl = glass_grit(w*2.3+vec3f(2.4*fold,-1.6*eddy,.4),seed+81u);
    let density = .69*fold+.31*curl;
    let pocket = smoothstep(.27,.69,glass_grit(q*2.9,seed+182u));
    return vec3f(density,pocket,curl);
}
fn veil_density(rest: vec3f,seed: u32,fp: f32) -> vec2f {
    // Offset the mineral volume 210 mm from the fracture chart. The block
    // cuts one folded pocket with a clear margin on its polished face.
    let p = rest+vec3f(0,.21,0);
    let plume = veil_plume(p,seed);
    let smoke = plume.y*smoothstep(.34,.75,plume.x);
    // A single entrained ash contact fades out along strike. Integrate a
    // submillimetre thread across the footprint before it reaches display.
    let delta = plume.x-.575;
    if plume.z<.51 || abs(delta)>.14 || fp>=.012 { return vec2f(smoke,0); }
    // Convert density to metres along the local isosurface normal. A weak
    // density gradient otherwise stretches a thin ash thread into a gold blot.
    let e = vec2f(.0005,0);
    let grad = vec3f(veil_plume(p+e.xyy,seed).x,veil_plume(p+e.yxy,seed).x,
                     veil_plume(p+e.yyx,seed).x)-plume.xxx;
    let distance_m = delta*.0005/max(length(grad),1e-7);
    let aa = max(.00004,fp*.5);
    let w_m = .00039;
    let thread = saturate((min(distance_m+aa,w_m)-max(distance_m-aa,-w_m))/(2.*aa));
    return vec2f(smoke,thread*plume.y*smoothstep(.51,.74,plume.z)*(1.-smoothstep(.006,.012,fp)));
}
const QUENCHED_VEIN = 0u;
const HACKLY_RIND = 1u;
const BRECCIA_COLLAR = 2u;
struct GlassHistory {
    sd: f32, tangent: vec3f, key: u32, wear: f32, grad: vec3f, height: f32, healed: f32, ash: f32,
    // xyz points out across the surviving rind; w is metres outside the opening.
    wall: vec4f,
    boundary: u32,
}
fn glass_history(p: vec3f,fp: f32,ctl: vec4f,seed: u32) -> GlassHistory {
    let anchor = glass_anchor(seed);
    let d = p-anchor;
    // Pull the rock history through a continuous 3D deformation. Include
    // the Jacobian when transporting the fracture direction and basin slope.
    let ku = vec3f(.91,1.24,-.63);
    let kv = vec3f(-1.64,.53,.88);
    let phi0 = 6.28*glass_random(seed+6u);
    let u0 = dot(d,ku)+phi0;
    let v0 = dot(d,kv)-phi0;
    let chart = vec2f(p.x+.37*p.z,p.y-.43*p.z)+
                vec2f(.33*(sin(u0)-sin(phi0)),.28*(sin(v0)+sin(phi0)));
    let jx = vec3f(1,0,.37)+.33*cos(u0)*ku;
    let jy = vec3f(0,1,-.43)+.28*cos(v0)*kv;
    let e = glass_impact(chart,seed);
    let k = e.key;
    let side = vec2f(-e.along.y,e.along.x);
    let offset = (chart-e.center)/e.scale;
    let x = dot(offset,e.along);
    let y = dot(offset,side);
    let gx = e.along.x*jx+e.along.y*jy;
    let gy = side.x*jx+side.y*jy;
    let extent = mix(.48,1.,ctl.w);
    let span = e.span*extent;
    let stem = glass_segment(x,y,vec2f(-span,span*.94),k,0.);
    let fork = glass_segment(x,y,vec2f(-span*.51,span*.48),k,1.);
    let twig = glass_segment(x,y,vec2f(span*.07,span*.81),k,-.63);
    var seg = stem;
    // Half widths are in metres. A 3–8 mm stem survives a hero pixel;
    // daughters arrest in submillimetre tips at the same rest position.
    var width = .0015+.0025*glass_random(k+5u);
    if abs(fork.x)<abs(seg.x) { seg=fork; width*=.64; }
    if abs(twig.x)<abs(seg.x) { seg=twig; width*=.48; }
    width *= (.25+.75*(1.-smoothstep(.52,1.,abs(x)/span)))*
             (.78+.22*sin(79.*x+sin(211.*y)));
    // Hackle daughters split off at different points on the compressive
    // flank. Their brittle turns inherit the stress line before arresting.
    for (var j=0u;j<4u;j++) {
        let salt = k+j*31u;
        let start = mix(-.86,.51,glass_random(salt+42u))*span;
        let end = start+span*(.26+.70*glass_random(salt+43u));
        let branch = glass_segment(x,y,vec2f(start,end),k,-(.28+1.06*glass_random(salt+44u)));
        if abs(branch.x)<abs(seg.x) {
            seg=branch;
            width = (.00028+.00074*glass_random(salt+45u))*(1.-.68*smoothstep(start,end,x));
        }
    }
    // Infill accumulates in pinched, granular pockets. Along a healed plane
    // two displaced lips carry different widths and only occasionally meet.
    let fabric = glass_noise(vec2f(x*46.,y*96.),k);
    let grit = glass_noise(chart*290.,k+1u);
    width *= (.21+1.36*fabric)*clamp(e.scale,.7,1.8);
    var sd = seg.x*e.scale/max(length(gy-gx*seg.y)*inverseSqrt(1.+seg.y*seg.y),.3);
    let feather = max(.00009,fp*.55);
    var healed = (1.-smoothstep(width*.18,width+feather,abs(sd)))*width/(width+.33*fp)
                 *(.15+.85*smoothstep(.20,.69,fabric+.15*(grit-.5)));
    let plane = gy-gx*seg.y;
    let local_t = gx+gy*seg.y;
    var tangent = normalize(local_t-plane*dot(plane,local_t)/max(dot(plane,plane),1e-6));
    // A finite older shear can traverse several younger basins. Its trace is
    // visible only where the joint opened enough to admit mineral-rich fluid.
    let old_chart = vec2f(.93*chart.x+.37*chart.y,-.37*chart.x+.93*chart.y);
    let old_cell = vec2i(floor(old_chart/vec2f(4.7,1.13)));
    let old_key = glass_key(old_cell,seed+1221u);
    let old_q = old_chart-(vec2f(old_cell)+vec2f(.5,.31+.38*glass_random(old_key)))*vec2f(4.7,1.13);
    let tip = 1.-smoothstep(1.45,2.18,abs(old_q.x));
    let old_path = glass_path(old_q.x*.18,old_key);
    let joint = old_q.y-6.4*old_path.x-.057*abs(old_q.x)+.032*sin(3.8*old_q.x);
    let exposure = tip*smoothstep(.22,.75,glass_noise(vec2f(old_q.x*.95,0),old_key));
    let infill = (.002+.008*glass_noise(old_chart*11.,old_key))*exposure;
    if abs(joint)<abs(sd) && exposure>.015 {
        sd = joint;
        let slope = old_path.y*1.152+.057*sign(old_q.x)-.1216*cos(3.8*old_q.x);
        tangent = normalize(vec3f(.93-.37*slope,.37+.93*slope,0));
        healed = max(healed,exposure*infill/(infill+.45*fp)*
                     (1.-smoothstep(.25*infill,infill+feather,abs(joint))));
    }
    // One chipped flank on the inside of a tensile split. Different radii and
    // a one-sided gate break the ellipse at its lip.
    let axes = vec2f(e.span*1.13,.12+.052*glass_random(k+6u))*mix(.72,1.32,ctl.w);
    let q = (vec2f(x,y)-vec2f(.009,-.032))/axes;
    let shell = max(0.,1.-dot(q,q));
    let sector = smoothstep(-.84,.12,q.y+.46*q.x);
    let dsector = 6.*clamp((q.y+.46*q.x+.84)/.96,0.,1.)*(1.-clamp((q.y+.46*q.x+.84)/.96,0.,1.))/.96;
    let basis = shell*shell*shell*sector;
    let ds = -2.*(q.x*gx/axes.x+q.y*gy/axes.y);
    var grad = -.012*(3.*shell*shell*sector*ds+shell*shell*shell*dsector*(gy/axes.y+.46*gx/axes.x));
    var height = -.012*basis;
    let ledge = clamp((q.y+.28*q.x+.16)/.09,0.,1.);
    let edge_step = .003*ledge*ledge*(3.-2.*ledge);
    grad += edge_step*2.*shell*ds + shell*shell*.003*6.*ledge*(1.-ledge)/.09*(gy/axes.y+.28*gx/axes.x);
    height += shell*shell*edge_step;
    let breccia = glass_noise(vec2f(14.*x-9.*y,51.*y+3.*x),k+3u);
    let wear = smoothstep(.0008,.048,basis)*smoothstep(.15,.72,breccia+.21*grit);
    // Dark facet remnants interrupt the abraded halo on the fractured flank.
    grad *= .63;
    height *= .63*e.scale;
    let ash = .10+.70*breccia+.20*grit;
    // Broad shell tilt survives minification. Step widths and scar heights
    // are in metres; the far reflector still changes direction at an old slip.
    let joint_width = .037;
    let lift = .0025*exposure*exp(-.5*joint*joint/(joint_width*joint_width));
    grad -= lift*joint/(joint_width*joint_width)*(-.37*jx+.93*jy);
    height += lift;
    // Short cooling cracks in the brecciated flank outnumber the long
    // tensile splits. Irregular pockets retain exposed glass between them.
    let fine = chart/.094+vec2f(.18*sin(chart.y*28.),.16*sin(chart.x*34.));
    let fk = glass_key(vec2i(floor(fine)),seed+97u);
    let angle = 2.7*(glass_random(fk)-.5);
    let fx = vec2f(cos(angle),sin(angle));
    let fy = vec2f(-fx.y,fx.x);
    let local = (fract(fine)-.5)*.094;
    let t = dot(local,fx);
    let qy = dot(local,fy);
    let run = .018+.022*glass_random(fk+1u);
    let deflect = .0022*abs(sin(136.*t+angle))+.0012*sin(284.*t+angle);
    let split = qy-deflect;
    let arm = qy-deflect-.51*(t+.011);
    let dd = select(split,arm,t>-.011 && t<.013 && abs(arm)<abs(split));
    let local_width = (.00032+.00084*glass_random(fk+2u))*
                      (1.-smoothstep(run*.48,run,abs(t)))*smoothstep(.06,.48,wear+exp(-abs(sd)/.027)*.48);
    if abs(dd)<abs(sd) && local_width>.00008 {
        sd = dd;
        tangent = normalize(fx.x*jx+fx.y*jy);
        healed = max(healed,local_width/(local_width+.34*fp)*
                     (1.-smoothstep(.12*local_width,local_width+feather,abs(dd)))*(.28+.72*grit));
    }
    var wall = vec4f(0,0,1,1e5);
    var boundary = HACKLY_RIND;
    if ctl.y>=2. {
        // The old shear, tensile stem and attached daughters all expose the
        // same glass interior. Keep the smooth wall of the widest open crack.
        let branch_n = normalize(plane);
        let branch_d = seg.x*e.scale/(length(plane)*inverseSqrt(1.+seg.y*seg.y));
        let stem_n = normalize(gy-gx*stem.y);
        let stem_d = stem.x*e.scale/(length(gy-gx*stem.y)*inverseSqrt(1.+stem.y*stem.y));
        let ends = 1.-smoothstep(.52,.98,abs(x)/span);
        // A blow releases one flank in proportion to the intact basin and
        // its lever arm. Narrow seed histories leave only a fissure visible.
        let throw_m = e.scale*ends*(.008+.20*glass_random(k+60u))*shell;
        let chip_m = (.008*breccia+.002*grit-.005)*ends*min(1.,throw_m/.015);
        let stem_edge = max(-stem_d-.012*ends,stem_d-throw_m)-chip_m;
        wall = vec4f(select(-stem_n,stem_n,stem_d>.5*(throw_m-.012*ends)),stem_edge);
        sd = stem_d;
        tangent = normalize(gx+gy*stem.y);
        // Fault centers are shared across finishes. In the vesicular finish
        // the quenched daughters retain a much smaller cold aperture.
        let branch_w = select(width*(2.3+2.*fabric),clamp(width,.00048,.0022),ctl.y==3.);
        let branch_edge = abs(branch_d)-branch_w;
        if branch_edge<wall.w {
            wall = vec4f(sign(branch_d)*branch_n,branch_edge);
            sd = branch_d;
            tangent = normalize(local_t);
            boundary = QUENCHED_VEIN;
        }
        // Cooling shear cuts across younger blows. A wider, one-sided step
        // follows the opening along strike and pinches shut at the joint tips.
        let slope = old_path.y*1.152+.057*sign(old_q.x)-.1216*cos(3.8*old_q.x);
        let shear_n = (-.37-.93*slope)*jx+(.93-.37*slope)*jy;
        let shear_d = joint/max(.1,length(shear_n));
        let left = (.009+.043*breccia)*exposure;
        let right = (.030+.23*glass_random(old_key+51u))*exposure;
        let shear_edge = max(-shear_d-left,shear_d-right);
        if exposure>.005 && shear_edge<wall.w {
            wall = vec4f(select(-1.,1.,shear_d>.5*(right-left))*normalize(shear_n),shear_edge);
            sd = shear_d;
            tangent = normalize((.93-.37*slope)*jx+(.37+.93*slope)*jy);
            boundary = HACKLY_RIND;
        }
        // A quarry blow can unzip the seed's principal weakness beyond the
        // small impact basin. Its kinks pivot about the actual tensile root.
        let root = glass_impact(vec2f(.38),seed);
        let side0 = vec2f(-root.along.y,root.along.x);
        let offset0 = chart-anchor.xy;
        let strike = dot(offset0,root.along);
        let a0 = root.along.x*jx+root.along.y*jy;
        let b0 = side0.x*jx+side0.y*jy;
        let kink = .29*(abs(strike-.16)-.16)-.19*(abs(strike+.27)-.27);
        let tilt = .29*sign(strike-.16)-.19*sign(strike+.27);
        let bank_n = b0-tilt*a0;
        let bank_d = (dot(offset0,side0)-kink)/max(.1,length(bank_n));
        let reach = 1.-smoothstep(.48,1.18,abs(strike));
        let slip = glass_random(seed+277u);
        // The moving side takes a wedge of crust with it. Small throws
        // stay hairline; a large throw releases a hand-wide mirror flank.
        let land = smoothstep(.18,.77,glass_noise(vec2f(strike*2.3,p.z*.91),root.key+3u));
        let lip0 = reach*(.002+.009*land);
        let lip1 = reach*(.003+slip*slip*(.09+.39*land));
        let chip = reach*(.008*(breccia-.5)+.002*(grit-.5));
        let root_edge = max(-bank_d-lip0,bank_d-lip1)-chip;
        if reach>.005 && root_edge<wall.w {
            wall = vec4f(select(-1.,1.,bank_d>.5*(lip1-lip0))*normalize(bank_n),root_edge);
            sd = bank_d;
            tangent = normalize(a0+tilt*b0);
            boundary = BRECCIA_COLLAR;
        }
    }
    return GlassHistory(sd,tangent,select(0u,k,sd>0. && wear>.02),wear,grad,height,healed,ash,wall,boundary);
}

// The two nearest nuclei define an actual 3D bisector. Its intersection with
// the surface turns around corners; a thin section and a boulder see the same joint.
struct GlassCell { q: vec3f, key: u32, other: u32, edge: f32, across: vec3f }
fn glass_cell(p: vec3f,seed: u32) -> GlassCell {
    let pitch = .218;
    let cell = vec3i(floor(p/pitch));
    let local = fract(p/pitch)-.5;
    var best = 1e6;
    var second = 1e6;
    var q = vec3f(0);
    var q2 = vec3f(0);
    var key = 0u;
    var other = 0u;
    for (var z=-1;z<=1;z++) {
        for (var y=-1;y<=1;y++) {
            for (var x=-1;x<=1;x++) {
                let off = vec3i(x,y,z);
                let i = bitcast<vec3u>(cell+off);
                let k = continuum_hash(seed^(i.x*73856093u)^(i.y*19349663u)^(i.z*83492791u));
                let jitter = vec3f(vec3u(k&1023u,(k>>10u)&1023u,(k>>20u)&1023u))/1023.-.5;
                let delta = local-vec3f(off)-.73*jitter;
                let d = dot(delta,delta);
                if d < best {
                    second=best; q2=q; other=key;
                    best=d; q=delta; key=k;
                } else if d < second {
                    second=d; q2=delta; other=k;
                }
            }
        }
    }
    let ab = q-q2;
    let inv = inverseSqrt(dot(ab,ab));
    return GlassCell(q*pitch,key,other,.5*pitch*(second-best)*inv,ab*inv);
}

// Sectioning a trapped bubble leaves a shallow pit. Keep each spherical void
// inside its 3.8 mm cell so its bowl and slope reach zero before a cell changes.
fn basalt_pore(p: vec3f,fp: f32,seed: u32) -> vec4f {
    let pitch = .0038;
    let grid = p/pitch;
    let cell = bitcast<vec3u>(vec3i(floor(grid)));
    let k = continuum_hash(seed^cell.x^continuum_hash(cell.y^continuum_hash(cell.z)));
    let radius = .00030+.00088*glass_random(k+9u);
    let jitter = vec3f(glass_random(k+11u),glass_random(k+12u),glass_random(k+13u))-.5;
    let delta = (fract(grid)-.5)*pitch-(pitch-2.*radius)*jitter;
    let bowl = max(0.,1.-dot(delta,delta)/(radius*radius));
    let resolved = continuum_band_gain(fp,.26/radius,.65/radius);
    // Differentiate the rounded bowl in metres, fading pigment and slope
    // together as a pore shrinks below the footprint.
    return resolved*vec4f(.72*bowl*delta/radius,bowl*bowl);
}

struct BasaltVesicle { slope: vec3f, height: f32, variance: f32 }
fn basalt_vesicle(p: vec3f, n: vec3f, fp: f32, seed: u32, pitch: f32,
                  radii: vec2f, axis: vec3f, depth_ratio: f32) -> BasaltVesicle {
    let gain = continuum_band_gain(fp,.32/radii.y,.70/radii.y);
    // Push the spherical slope covariance through the ellipsoid transform.
    // The inverse determinant accounts for the compressed occupied volume.
    let squeeze = 1.43;
    let axis_n = dot(n,axis);
    let projected = (2.+(squeeze*squeeze-1.)*(1.-axis_n*axis_n))/(2.*squeeze);
    let mean_r3 = .25*(radii.y+radii.x)*(dot(radii,radii));
    let trace = (1024.*3.14159265/945.)*depth_ratio*depth_ratio*mean_r3*projected/(pitch*pitch*pitch);
    let variance = trace*(1.-gain*gain);
    if gain==0. { return BasaltVesicle(vec3f(0),0.,variance); }
    let grid = p/pitch;
    let cell = bitcast<vec3u>(vec3i(floor(grid)));
    let key = continuum_hash(seed^(cell.x*73856093u)^(cell.y*19349663u)^(cell.z*83492791u));
    let r = mix(radii.x,radii.y,glass_random(key+7u));
    let jitter = vec3f(vec3u(key&1023u,(key>>10u)&1023u,(key>>20u)&1023u))/1023.-.5;
    let q = ((fract(grid)-.5)*pitch-(pitch-2.*r)*jitter)/r;
    let elliptical = q+(squeeze-1.)*dot(q,axis)*axis;
    let derivative = elliptical+(squeeze-1.)*dot(elliptical,axis)*axis;
    let bowl = max(0.,1.-dot(elliptical,elliptical));
    return BasaltVesicle(4.*gain*depth_ratio*bowl*derivative,-gain*depth_ratio*r*bowl*bowl,variance);
}

fn basalt_step_integral(x: f32) -> f32 {
    let t = saturate(x);
    return t*t*t*(1.-.5*t)+max(x-1.,0.);
}
// Box-integrate an eroded terrace in the projected pixel. The negative
// side lies down in the glass.
fn basalt_step(edge: f32, center: f32, width: f32, depth: f32, aa: f32) -> vec2f {
    let d = edge-center;
    if d<=-.5*width-aa { return vec2f(-depth,0.); }
    if d>=.5*width+aa { return vec2f(0.); }
    let sample_interval = .5+(d+vec2f(-aa,aa))/width;
    let h = width*(basalt_step_integral(sample_interval.y)-basalt_step_integral(sample_interval.x))/(2.*aa);
    let slope = smoothstep(0.,1.,sample_interval.y)-smoothstep(0.,1.,sample_interval.x);
    return vec2f(-depth*(1.-h),depth*slope/(2.*aa));
}

struct BasaltLip { profile: vec2f, fragments: f32, glaze: f32, width: f32 }
fn basalt_clast(p: vec3f, seed: u32) -> f32 {
    // An angular chip occupies a bounded oblique cell. Its silhouette
    // comes from cleavage planes and falls away before a cell boundary.
    let grid = vec3f(.8*p.x+.6*p.z,p.y,.8*p.z-.6*p.x)/.019;
    let i = bitcast<vec3u>(vec3i(floor(grid)));
    let key = continuum_hash(seed^(i.x*73856093u)^(i.y*19349663u)^(i.z*83492791u));
    let jitter = vec3f(vec3u(key&1023u,(key>>10u)&1023u,(key>>20u)&1023u))/1023.-.5;
    let q = abs(fract(grid)-.5-.23*jitter);
    let wedge = q.x+q.y*.91+q.z*1.28;
    return 1.-smoothstep(.22,.33,wedge);
}
fn basalt_lip(h: GlassHistory, p: vec3f, aa: f32, seed: u32) -> BasaltLip {
    let edge = h.wall.w;
    let dist = abs(edge);
    switch h.boundary {
        case QUENCHED_VEIN: {
            let glaze = exp(-dist/(.0015+aa))*.0015/(.0015+aa);
            return BasaltLip(basalt_step(edge,.0006,.0032,.0012,aa),0.,glaze,.004);
        }
        case HACKLY_RIND: {
            // Two staggered brittle steps leave a tread between the breaks.
            let tread = .006+.009*h.ash;
            let lip = basalt_step(edge,.0014,.004,.0032,aa);
            let riser = basalt_step(edge,tread,.0038,.0025,aa);
            let fragments = .34*exp(-abs(edge-tread*.62)/(.006+aa))*.006/(.006+aa);
            return BasaltLip(lip+riser,fragments,0.,tread+.005);
        }
        default: {
            // Only the old root can mobilize angular clasts around its lip.
            let collar = .012+.022*h.ash;
            let occupancy = exp(-dist/(collar*.39+aa))*(collar*.39)/(collar*.39+aa);
            let gain = continuum_band_gain(aa*2.,36.,86.);
            var chips = 0.;
            if gain>0. && occupancy>.025 { chips = basalt_clast(p,seed+372u)*gain; }
            let lip = basalt_step(edge,-.001,.006,.004+.002*chips,aa);
            let collar_step = basalt_step(edge,collar*(.30+.47*chips),.0055,.004,aa);
            return BasaltLip(lip+collar_step,occupancy*(.12+.88*chips),0.,collar);
        }
    }
}

fn glass_macro(p: vec3f,n: vec3f,fp: MaterialFootprint,ctl: vec4f,seed: u32) -> ContinuumMacroState {
    if ctl.y>=2. {
        // A single volume owns the host and every opening. Looking around a
        // beveled corner cannot switch fracture histories as the normal turns.
        let h = glass_history(p,fp.width_m,ctl,seed);
        let edge = h.wall.w;
        let across = h.wall.xyz;
        let footprint = length(vec2f(dot(fp.dx_m,across),dot(fp.dy_m,across)));
        let aa = max(.00022,.5*footprint);
        let exposed = 1.-smoothstep(-aa,aa,edge);
        // Coarse crystals survive on the host. Smaller vesicles pit the
        // surface only at resolving pitches; their rough lobe survives at distance.
        let fabric = glass_grit(p*32.,seed+801u);
        // Aphanitic groundmass carries scattered short feldspar laths. Two
        // oblique cuts of different pitch break the grid of a single noise band.
        let grain_p = vec3f(.8*p.x+.6*p.z,p.y,.8*p.z-.6*p.x);
        let across_grain = grain_p.yzx+vec3f(.37*grain_p.x,-.22*grain_p.y,.41*grain_p.z);
        let grain = glass_grit(grain_p*vec3f(250.,680.,465.),seed+802u);
        let fine = glass_grit(across_grain*860.,seed+803u);
        let gain = continuum_band_gain(fp.width_m,150.,650.);
        let grains = .5+(grain-.5)*gain;
        let crystal = smoothstep(.54,.81,grains+.23*(fine-.5)*continuum_band_gain(fp.width_m,370.,890.));
        let pore = basalt_pore(p,fp.width_m,seed);
        // Most grains are near the host value. Reserve the small warm
        // excursion for sparse crystal tips so the host stays continuous.
        let basalt = (vec3f(.019,.021,.023)+.005*fabric+.003*grains+
                      vec3f(.006,.005,.003)*crystal)*(1.-.14*pore.w);
        if ctl.y==3. {
            // Stagger the two sizes in volume so a bevel cuts different
            // profiles of the same vesicles, with no normal-driven handoff.
            let cavity = basalt_vesicle(p,n,fp.width_m,seed+411u,.052,vec2f(.0145,.0225),
                                       normalize(vec3f(.65,-.18,.65)),.195);
            let small = basalt_vesicle(p+vec3f(.016,.021,-.014),n,fp.width_m,seed+511u,.032,
                                      vec2f(.0075,.0135),normalize(vec3f(-.23,.81,.49)),.16);
            let lip = basalt_lip(h,p,aa,seed);
            let crust = 1.-exposed;
            // Trapped gas varies with the slow cooling fabric. The dense
            // crust between pockets still carries the original tiny pores.
            let gas = glass_grit(p*9.3,seed+716u);
            let porosity = .27+.73*smoothstep(.27,.68,gas);
            let relief = porosity*(cavity.height+small.height);
            // Curl the vitreous skin near the opening. The oblique fold
            // rotates the softbox return while the glass stays nearly black.
            let flow = glass_flow(p,seed);
            let fold = 86.*flow.x;
            let band = continuum_band_gain(fp.width_m,12.,27.);
            let curl = band*.00029;
            let glass_grad = curl*86.*sin(fold)*flow.yzw;
            let glass = vec3f(.0055,.008,.011)+band*(.5+.5*cos(fold))*vec3f(.001,.0018,.0027);
            let color = mix(basalt,glass,exposed)+lip.fragments*vec3f(.028,.023,.017)
                        +lip.glaze*vec3f(.007,.012,.017);
            let rough_host = .66+.10*fabric+.035*grains-.023*crystal;
            let rough_glass = .049+.023*h.ash+.028*lip.glaze;
            let rough = mix(rough_host,rough_glass,exposed)+lip.fragments*.16;
            let gas_weight = crust*porosity;
            let variance = gas_weight*gas_weight*(cavity.variance+small.variance);
            let grad = h.grad*mix(.5,1.35,exposed)+across*lip.profile.y
                     +gas_weight*(cavity.slope+small.slope)+crust*pore.xyz
                     +exposed*glass_grad;
            let height = h.height+lip.profile.x+crust*relief-exposed*curl*cos(fold);
            let flow_axis = normalize(cross(flow.yzw,vec3f(.2,.1,1.)));
            return ContinuumMacroState(h.sd,h.tangent,0u,flow_axis,h.wear,color,
                continuum_fold_residual_variance(rough,variance),exposed,normalize(n-(grad-n*dot(n,grad))),height);
        }
        // Lower glass lies behind a 3–12 mm bevel. Its slope, chipped
        // breccia and narrow quenched selvage all follow the same lip.
        let bevel = .003+.009*h.ash;
        let u = saturate(edge/bevel);
        let lip = 4.*u*(1.-u)*bevel/(bevel+aa);
        let selvage = exposed*exp(-abs(edge+.0016)/(.0014+aa))*.0014/(.0014+aa);
        let chips = lip*smoothstep(.29,.72,.6*fabric+.4*grains);
        let glass = vec3f(.006,.008,.010);
        let color = mix(basalt,glass,exposed)+chips*vec3f(.016,.013,.009)+selvage*vec3f(.006,.009,.010);
        let rough = mix(.585+.055*fabric+.055*grains-.035*crystal+.023*pore.w,.049+.015*h.ash,exposed)-.10*chips+.065*selvage;
        // The struck shell retains a conchoidal hollow. The basalt side
        // climbs out over its chipped lip, with a filtered grain-scale tilt.
        let grain_tilt = vec3f(.8,-.37,.6)*(grain-.5)*.10*gain;
        let grad = h.grad*mix(.50,1.35,exposed)+across*lip*(.44+.39*chips)
                   +(1.-exposed)*(grain_tilt+pore.xyz);
        return ContinuumMacroState(h.sd,h.tangent,h.key,h.tangent,h.wear,color,rough,exposed,
            normalize(n-(grad-n*dot(n,grad))),h.height-(1.-u*u*(3.-2.*u))*.42*bevel);
    }
    // Use fixed rest charts, blending only their *results*. Projecting into
    // a frame that rotates with n would slide veins under a moving highlight.
    let axes = array(vec3f(1,0,0),vec3f(0,1,0),vec3f(0,0,1));
    var weights = continuum_tri_weights(n,8.);
    weights *= smoothstep(vec3f(.015),vec3f(.055),weights);
    weights /= dot(weights,vec3f(1));
    var grad = vec3f(0);
    var height = 0.;
    var healed = 0.;
    var wear = 0.;
    var ash = 0.;
    var sd = 1e5;
    var nearest = 1e5;
    var tangent = vec3f(1,0,0);
    var plate = 0u;
    for (var i=0u;i<3u;i++) {
        if weights[i]==0. { continue; }
        let basis = mat3x3f(axes[(i+1u)%3u],axes[(i+2u)%3u],axes[i]);
        let h = glass_history(transpose(basis)*p,fp.width_m,ctl,seed^((2u-i)*7919u));
        grad += weights[i]*(basis*h.grad);
        height += weights[i]*h.height;
        healed += weights[i]*h.healed;
        wear += weights[i]*h.wear;
        ash += weights[i]*h.ash;
        if abs(h.sd)/weights[i] < nearest {
            nearest = abs(h.sd)/weights[i];
            sd = h.sd; tangent = basis*h.tangent; plate = h.key;
        }
    }
    var cell = glass_cell(p,seed);
    cell.edge /= length(cell.across);
    cell.across = normalize(cell.across);
    let k = cell.key;
    let phi = 6.283185*glass_random(seed+325u);
    let wave = dot(p,vec3f(13.,-8.,17.))+phi;
    // Impact flanks own about one sixth of the outcrop. Thresholding the
    // continuous inclusion field leaves about 36% smoky fabric and 49% quiet glass.
    let cloud = glass_grit(p*5.8,seed+53u);
    let medium = smoothstep(.535,.607,cloud);
    let fracture = max(medium,smoothstep(.04,.22,wear));
    // Two nonparallel shell fronts meet at a shallow angle. Modulating the
    // first front by a slower crossing wave keeps metre-wide highlights from
    // breaking into parallel stripes on an otherwise quiet polished section.
    let bend_axis = vec3f(-6.,9.,-2.);
    let cross_phase = dot(p,bend_axis)+phi;
    let front = wave+2.7*sin(cross_phase);
    let front_grad = vec3f(13,-8,17)+2.7*cos(cross_phase)*bend_axis;
    let depth = .00036+.00066*fracture;
    height -= depth*cos(front);
    grad += depth*sin(front)*front_grad + (.018+.09*wear)*cell.q;
    let glass = vec3f(.006,.008,.010);
    let haze = .5+.5*sin(wave+.9*sin(dot(p,vec3f(18.,9.,-11.))));
    var base = glass + medium*haze*haze*vec3f(.005,.006,.008);
    base = mix(base,vec3f(.028,.029,.030),wear*(.34+.5*ash));
    var r = mix(mix(.077,.042,ctl.z)+.058*medium,.24+.19*ash,wear);

    // Only permeable joints fill with silica. Use an unordered pair key:
    // two sides of a facet must agree on the path, its fork and its aperture.
    let joint = continuum_hash(min(k,cell.other)^continuum_hash(max(k,cell.other)));
    let across = select(-cell.across,cell.across,k<cell.other);
    let signed_edge = select(cell.edge,-cell.edge,k<cell.other);
    let frame_j = continuum_surface_frame(across);
    let t = dot(p,frame_j[0]);
    let v = dot(p,frame_j[1]);
    let fabric = glass_noise(vec2f(t*37.,v*29.),joint+8u);
    let bend = sin(53.*t+29.*v+phi)+.55*abs(sin(121.*t-48.*v))+1.4*(fabric-.5);
    let opening = signed_edge-.0045*bend;
    let run = fract(3.7*t+glass_random(joint+71u))-.5;
    let fork = opening-.029*run;
    let daughter = run>0. && run<.41 && abs(fork)<abs(opening);
    let dist = select(opening,fork,daughter);
    let width = select(.0008+.0012*glass_random(joint+8u),.00015+.0007*(1.-run/.41),daughter)
                *(.30+1.10*fabric)*clamp(length(cross(n,across)),.16,1.);
    let sigma = max(.00007,length(vec2f(dot(fp.dx_m,across),dot(fp.dy_m,across))));
    let aa = .5*sigma;
    // Box integration preserves subpixel mineral coverage down to the 0.3 mm fork.
    let coverage = clamp((min(dist+aa,width)-max(dist-aa,-width))/sigma,0.,1.);
    let mineralized = f32(glass_random(joint+4u)<.79)*smoothstep(-.48,.28,sin(27.*t+16.*v+phi));
    let infill = coverage*mineralized*(.13+.64*fabric*fabric)*(.64+.36*haze);
    if infill>.01 && abs(dist)<abs(sd) { sd=dist; tangent=frame_j[0]; }
    healed = max(healed,infill*(1.-.72*wear));
    // Centimetre spalls admit only a hair of silica. Their broken,
    // staggered lips join the main veins on a hand specimen. Integrate
    // their physical aperture so distant chips dissolve into the glass.
    if fp.min_axis_m<.017 {
        let chip = glass_cell(p*3.6,seed+439u);
        let pair = continuum_hash(chip.key^chip.other);
        let axis = select(-chip.across,chip.across,chip.key<chip.other);
        let signed_m = select(chip.edge,-chip.edge,chip.key<chip.other)/3.6;
        let uv = (transpose(continuum_surface_frame(axis))*p).xy;
        let quartz = glass_noise(uv*63.,pair);
        let d = signed_m+.0012*sin(dot(uv,vec2f(171.,115.)))+.0018*(quartz-.5);
        // A closed, grazing joint exposes a narrow lip. Scale the aperture by
        // its intersection angle so it cannot smear over a curved polished face.
        let w = (.00012+.00047*quartz)*smoothstep(.14,.43,quartz)*clamp(length(cross(n,axis)),.16,1.);
        let fw = max(.00004,length(vec2f(dot(fp.dx_m,axis),dot(fp.dy_m,axis))));
        let cover = saturate((min(d+.5*fw,w)-max(d-.5*fw,-w))/fw);
        let access = (.09+.58*medium+.18*exp(-abs(sd)/.027))*(1.-.76*wear)*
                     smoothstep(.18,.49,quartz)*f32(glass_random(pair+2u)<.64);
        healed = max(healed,cover*access*(.12+.58*quartz*quartz)*
                     continuum_band_gain(fp.min_axis_m,58.,105.));
    }
    let rim = exp(-cell.edge/.003)*mineralized;
    grad += .085*rim*across*continuum_band_gain(sigma,95.,390.);
    var phase = 0.;
    let flow = glass_flow(p,seed);
    let du = flow.yzw;
    let transport = normalize(vec3f(.90,.32,-.22));
    let flow_dir = normalize(transport-du*dot(transport,du)/dot(du,du));
    if ctl.y==1. {
        let plume = veil_density(p,seed,fp.width_m);
        phase = plume.x;
        // Smoke chiefly broadens the reflected card; the strongest graphite
        // pocket has a cool, dark core and only isolated ash threads carry warmth.
        base = mix(glass,vec3f(.036,.044,.054),phase)
               +plume.y*vec3f(.054,.039,.022);
        r = mix(.045+.035*(1.-ctl.z),.133,phase);
        healed *= .085+.16*phase;
    }
    let fill = healed*select(.92,.30,ctl.y==1.);
    // Silica carries dark host splinters. At 480 mm they break a chalky
    // stripe into mineral grains; each band returns to its mean as it shrinks.
    var mineral = .45+.42*ash;
    if fill>.001 && continuum_band_active(fp.min_axis_m,180.) {
        let fragments = glass_grit(p*485.,seed+935u);
        let grains = glass_grit(p*1560.,seed+238u);
        mineral += .90*(fragments-.5)*continuum_band_gain(fp.width_m,180.,490.)+
                    1.05*(grains-.5)*continuum_band_gain(fp.width_m,650.,1560.);
    }
    base = mix(base,vec3f(.38,.376,.360)*clamp(mineral,.08,1.4),fill);
    r = mix(r,.32,fill);
    return ContinuumMacroState(sd,tangent,plate,flow_dir,wear,base,r,phase,
        normalize(n-(grad-n*dot(n,grad))),height);
}

// Evaluate finite grooves in a fixed oblique rest chart. Each groove and its
// taper lie strictly inside their bin, including at maximum length (4 mm).
fn glass_polish_gradient(p: vec3f, fp: MaterialFootprint, m: ContinuumMacroState, seed: u32) -> vec4f {
    let a = normalize(vec3f(.92,.32,.22));
    let b = normalize(cross(vec3f(-.22,.14,1.),a));
    let uv = vec2f(dot(p,a),dot(p,b));
    // Stagger the polish tracks before locating a segment. Independent
    // endpoints in adjacent tracks must never reveal the spatial bins.
    let row = i32(floor(uv.y/.0014));
    let shifted = uv.x+.005*glass_random(continuum_hash(bitcast<u32>(row)^seed));
    let cell = vec2i(i32(floor(shifted/.005)),row);
    let key = glass_key(cell,seed);
    let radius = .00015+.00185*glass_random(key+1u);
    let width = .000026+.000071*glass_random(key+2u);
    let center_x = .0025+(2.*glass_random(key+4u)-1.)*(.00245-radius);
    let center_y = .0014*(.28+.44*glass_random(key));
    let q = vec2f(shifted,uv.y)-vec2f(cell)*vec2f(.005,.0014)-vec2f(center_x,center_y);
    let t = q.x/radius;
    let tilt = -.072+.20*glass_random(key+5u);
    let bend = tilt*q.x+.000035*t*t;
    let dy = q.y-bend;
    let env = max(0.,1.-t*t);
    let sigma = length(vec2f(dot(fp.dx_m,b),dot(fp.dy_m,b)));
    let g = continuum_band_gain(sigma,.35/width,.65/width);
    let depth = .000009*(.4+.6*glass_random(key+3u))*f32(glass_random(key+6u)<.60);
    let h = -depth*exp(-.5*dy*dy/(width*width));
    let slope = -h*env*env*dy/(width*width);
    var grad = g*(a*(-4.*h*env*t/radius-slope*(tilt+.00007*t/radius))+b*slope);
    let across = cross(m.macro_normal_ws,m.seam_tangent);
    // A varying tangent is a direction, not a coordinate. Dotting it with
    // absolute position amplified curvature into a false high-frequency comb.
    let along = dot(p,normalize(vec3f(.81,.57,-.19)));
    let bevel = m.d_seam_m-.00042*sin(along*1741.);
    let hair = exp(-.5*bevel*bevel/(.00016*.00016));
    grad += across*(.000019*hair*bevel/(.00016*.00016)) *
            continuum_band_gain(fp.width_m,1300.,4200.);
    // Integrated squared Gaussian derivative times finite taper occupancy.
    let trace = (1.-g*g)*depth*depth*.88623/width*(radius*.8127)/(.005*.0014);
    return vec4f(grad,trace);
}
fn continuum_obsidian_seeded(p: vec3f,n: vec3f,fp: MaterialFootprint,ctl: vec4f,seed: u32) -> ObsidianSurface {
    let m = glass_macro(p,n,fp,ctl,seed);
    let seam = exp(-abs(m.d_seam_m)/.013);
    // Quiet glass bends the card slightly; freshly broken faces keep Wallner relief.
    let weight0 = .045+.145*smoothstep(.072,.12,m.r_base)+.72*m.wear_mask*select(1.,1.-m.facies_mix,ctl.y>=2.);
    var weight1 = max(seam*.82,m.wear_mask*.74);
    var f0 = OBSIDIAN_F0;
    if ctl.y>=2. {
        // Recessed pores interrupt the coherent air/mineral interface. The
        // fresh glass preserves its full Fresnel return across the open face.
        f0 = mix(.020,OBSIDIAN_F0,m.facies_mix);
        // Keep the donor's coarse angular splinters near a slip. Spreading
        // that height over the whole host stamps the flat/raking cards with grit.
        weight1 = .10*(1.-m.facies_mix)+.73*seam+.45*m.wear_mask;
    }
    if ctl.y==3. {
        // Keep the low-angle glass return continuous when two candidate
        // cracks exchange which one owns the nearest lip.
        weight1 *= mix(1.,.13,m.facies_mix);
    }
    // Beyond the donor pitch the only remaining BSDF is the smooth isotropic
    // one. Transport needs no triplanar taps, PSD decomposition or micro hits.
    if fp.min_axis_m>=.256 {
        let t0 = continuum_unpack_texel(continuum_load(continuum_level_offset(0u,8u)),.5);
        let t1 = continuum_unpack_texel(continuum_load(continuum_level_offset(1u,8u)),.5);
        let w = continuum_tri_weights(n,4.);
        var tr = .00005183;
        for (var i=0u;i<3u;i++) {
            let b = continuum_box_basis(i,n);
            let a = vec2f(dot(b[0],n),dot(b[1],n));
            // tr(J^T Q J) = tr(Q) - a^T Q a, where a is n in the chart.
            let proj = vec3f(1.-a.x*a.x,-2.*a.x*a.y,1.-a.y*a.y);
            tr += w[i]*dot(proj,weight0*weight0*t0.second_mask.xyz+weight1*weight1*t1.second_mask.xyz);
        }
        return ObsidianSurface(m.albedo_mean*(1.+weight0*t0.pigment_phase.x+weight1*t1.pigment_phase.x),
                               m.macro_normal_ws,continuum_fold_residual_variance(m.r_base,tr),f0);
    }
    let ts = continuum_surface_frame(n);
    var grad = vec3f(0);
    var trace = 0.;
    var pigment = 0.;
    for (var bank=0u; bank<2u; bank++) {
        let weight = select(weight0,weight1,bank==1u);
        if weight<.001 { continue; }
        let t = continuum_tri_sample_meso(bank,p,n,fp,.001,.5,seed,m.plate_id,bank==1u,true);
        let moments = continuum_reconstruct_moments(t);
        grad += weight*(ts[0]*moments.mu.x+ts[1]*moments.mu.y);
        trace += weight*weight*(moments.covariance.x+moments.covariance.z);
        pigment += t.pigment_phase.x*weight;
    }
    // The expected unresolved scratch variance is the length/width/depth
    // average over the same bounded segment population as the close evaluator.
    var scratch_loss = .00005183;
    if continuum_band_active(fp.min_axis_m,250.) {
        let scratch = glass_polish_gradient(p,fp,m,seed);
        grad += scratch.xyz;
        let crossover = continuum_band_gain(fp.min_axis_m,250.,500.);
        scratch_loss = mix(scratch_loss,scratch.w,crossover);
    }
    // Dust and tiny quartz chips cling to the healed lip alone. Filtering the
    // pigment at the same crossover keeps the line from sparkling at distance.
    var mineral = 1.;
    if continuum_band_active(fp.min_axis_m,850.) && abs(m.d_seam_m)<.006 {
        let u = p*2600.;
        let salt = glass_grit(u,seed+199u);
        let lip = exp(-abs(m.d_seam_m)/.0022);
        mineral += (.9*salt-.45)*lip*continuum_band_gain(fp.width_m,850.,3200.);
        // Fine angular fragments sharpen the infill only within a few grain
        // diameters of the slip. Each band fades at its own projected pitch.
        if continuum_band_active(fp.min_axis_m,3200.) {
            let crystal = glass_grit(u*3.74+vec3f(salt*.7),seed+213u);
            let grit = smoothstep(.32,.62,crystal)-.5;
            mineral += .56*grit*lip*continuum_band_gain(fp.width_m,3200.,12500.);
        }
    }
    let normal = normalize(m.macro_normal_ws-(grad-n*dot(n,grad)));
    return ObsidianSurface(m.albedo_mean*(1.+pigment)*mineral,normal,
        continuum_fold_residual_variance(m.r_base,trace+scratch_loss),f0);
}

fn continuum_obsidian(p: vec3f,n: vec3f,fp: MaterialFootprint,ctl: vec4f) -> ObsidianSurface {
    return continuum_obsidian_seeded(p,n,fp,ctl,u32(ctl.x));
}
