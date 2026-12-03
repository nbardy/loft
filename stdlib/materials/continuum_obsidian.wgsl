// Bind ContinuumBank for reading and include continuum.wgsl before this file.
@group(1) @binding(7) var<storage,read> ContinuumBank: array<ContinuumRow>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }

// Uncoated volcanic glass: ((1.50 - 1)/(1.50 + 1)) squared.
const OBSIDIAN_F0 = .04;
struct ObsidianSurface { albedo: vec3f, normal: vec3f, roughness: f32 }
struct GlassImpact { center: vec2f, along: vec2f, span: f32, scale: f32, key: u32 }
const GLASS_X = vec3f(1.,0.,.37);
const GLASS_Y = vec3f(0.,1.,-.43);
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
// u(P) and its world gradient. The warp bound is .067*|k0|+.019*|k1|
// = .334. Shallow bedding permits folds in a polished XY section.
fn glass_flow(p: vec3f,seed: u32) -> vec4f {
    let k0 = vec3f(2.3,-1.7,1.1);
    let k1 = vec3f(5.,3.8,-2.5);
    let phi = 6.28*glass_random(seed);
    let axis = normalize(vec3f(-.105,.203,.973));
    return vec4f(dot(p,axis)+.067*sin(dot(p,k0)+phi)+.019*sin(dot(p,k1)-phi),
                 axis+.067*cos(dot(p,k0)+phi)*k0+.019*cos(dot(p,k1)-phi)*k1);
}
fn glass_level(layer: i32,seed: u32) -> f32 {
    let k = continuum_hash(bitcast<u32>(layer)^seed);
    return (f32(layer)+.14+.72*glass_random(k))*.37;
}
fn glass_macro(p: vec3f,n: vec3f,fp: f32,ctl: vec4f) -> ContinuumMacroState {
    let seed = u32(ctl.x);
    let anchor = glass_anchor(seed);
    let d = p-anchor;
    // Pull the rock history through a continuous 3D deformation. Include
    // the Jacobian when transporting the fracture direction and basin slope.
    let ku = vec3f(.91,1.24,-.63);
    let kv = vec3f(-1.64,.53,.88);
    let phi0 = 6.28*glass_random(seed+6u);
    let u0 = dot(d,ku)+phi0;
    let v0 = dot(d,kv)-phi0;
    let chart = vec2f(dot(p,GLASS_X),dot(p,GLASS_Y))+
                vec2f(.33*(sin(u0)-sin(phi0)),.28*(sin(v0)+sin(phi0)));
    let jx = GLASS_X+.33*cos(u0)*ku;
    let jy = GLASS_Y+.28*cos(v0)*kv;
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
    var width = .0012+.0018*glass_random(k+5u);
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
    let axes = vec2f(e.span*1.13,.12+.052*glass_random(k+6u))*mix(.64,1.16,ctl.w);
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
    let glass = vec3f(.006,.008,.010);
    var base = mix(glass,vec3f(.027,.027,.026),wear*(.34+.5*ash));
    var r = mix(mix(.085,.042,ctl.z),.27+.23*ash,wear);
    // Broad shell tilt survives minification. Step widths and scar heights
    // are in metres; the far reflector still changes direction at an old slip.
    let joint_width = .037;
    let lift = .0025*exposure*exp(-.5*joint*joint/(joint_width*joint_width));
    grad -= lift*joint/(joint_width*joint_width)*(-.37*jx+.93*jy);
    height += lift;
    var phase = 0.;
    let flow = glass_flow(p,seed);
    let u = flow.x;
    let du = flow.yzw;
    let transport = normalize(vec3f(.90,.32,-.22));
    let flow_dir = normalize(transport-du*dot(transport,du)/dot(du,du));
    if ctl.y == 1. {
        let layer = i32(floor(u/.37));
        let lk = continuum_hash(bitcast<u32>(layer)^seed);
        let level = glass_level(layer,seed);
        let d = abs(u-level);
        let flowing = dot(p,transport);
        let smoke = glass_noise(vec2f(flowing*2.1+p.z*.58,u*1.4),lk+12u);
        let w = (.007+.026*glass_random(lk+1u))*(.35+1.36*smoke)/length(du);
        phase = exp(-1.35*d*d/(w*w))*(.16+.84*smoothstep(.17,.65,smoke));
        let thread = smoke*smoke*exp(-abs(d-w*.72)/(.0014+.23*fp));
        base = mix(glass,vec3f(.112,.129,.149),phase*(.23+.65*glass_noise(p.xy*4.8+vec2f(p.z),seed))+.080*thread);
        r = mix(r,.118,phase*.85);
    }
    if ctl.y == 2. {
        // Angular glass spalls, 10–70 mm across, in an abraded matrix.
        let chip_chart = chart+vec2f(.016*sin(21.*p.y+7.*p.z),.023*sin(13.*p.x-17.*p.z));
        let tile = chip_chart/.089;
        let sk = glass_key(vec2i(floor(tile)),seed+723u);
        let a = (fract(tile)-.5)*.089;
        let ang = 6.28*glass_random(sk);
        let dir = vec2f(cos(ang),sin(ang));
        let b = vec2f(dot(a,dir),dot(a,vec2f(-dir.y,dir.x)));
        let bevel = max(max(abs(b.x)*.91,abs(b.y+.29*b.x)*(1.18+.65*glass_random(sk+2u))),.87*b.x-b.y);
        let radius = .005+.029*glass_random(sk+1u);
        let pocket = smoothstep(.22,.63,glass_noise(chart*7.,seed+11u)+.26*wear);
        phase = (1.-smoothstep(radius-.001,radius+.001+.35*fp,bevel))*
                pocket*radius/(radius+.3*fp);
        base = mix(vec3f(.034,.033,.031)*(.48+.74*breccia+.31*grit),glass,phase);
        r = mix(.52+.13*breccia,.069,phase);
        let along_chip = dir.x*jx+dir.y*jy;
        let cross_chip = -dir.y*jx+dir.x*jy;
        // The chipped glass changes inclination across a spoon-shaped face.
        // A rough lip on the advancing side catches a narrow rim of light.
        let rib = b.y/radius+.42*b.x*b.x/(radius*radius);
        let lip = exp(-40.*(rib+.23)*(rib+.23));
        r = mix(r,.29,phase*lip*.8);
        grad += phase*((.13+.21*b.x/radius)*along_chip+
                       (.24*b.y/radius+.18*lip)*cross_chip);

    }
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
    let fill = healed*select(.89,.27,ctl.y==1.);
    let mineral = .33+.65*grit+.27*ash;
    base = mix(base,vec3f(.32,.30,.268)*mineral,fill);
    r = mix(r,.35,fill);
    // Only the displaced side of the finite slip receives the alternate grain.
    let moved = sd>0. && wear>.02;
    return ContinuumMacroState(sd,tangent,select(0u,k,moved),flow_dir,wear,
        base,r,phase,normalize(n-(grad-n*dot(n,grad))),height);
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
    let across = normalize(cross(normalize(cross(GLASS_X,GLASS_Y)),m.seam_tangent));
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
fn continuum_obsidian(p: vec3f,n: vec3f,fp: MaterialFootprint,ctl: vec4f) -> ObsidianSurface {
    let m = glass_macro(p,n,fp.width_m,ctl);
    let seam = exp(-abs(m.d_seam_m)/.013);
    let weight0 = .014+.90*m.wear_mask;
    let weight1 = max(seam*.82,m.wear_mask*.74)+select(0.,.76*(1.-m.facies_mix),ctl.y==2.);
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
                               m.macro_normal_ws,continuum_fold_residual_variance(m.r_base,tr));
    }
    let ts = continuum_surface_frame(n);
    var grad = vec3f(0);
    var trace = 0.;
    var pigment = 0.;
    for (var bank=0u; bank<2u; bank++) {
        let weight = select(weight0,weight1,bank==1u);
        if weight<.001 { continue; }
        let t = continuum_tri_sample_meso(bank,p,n,fp,.001,.5,u32(ctl.x),m.plate_id,bank==1u,true);
        let moments = continuum_reconstruct_moments(t);
        grad += weight*(ts[0]*moments.mu.x+ts[1]*moments.mu.y);
        trace += weight*weight*(moments.covariance.x+moments.covariance.z);
        pigment += t.pigment_phase.x*weight;
    }
    // The expected unresolved scratch variance is the length/width/depth
    // average over the same bounded segment population as the close evaluator.
    var scratch_loss = .00005183;
    if continuum_band_active(fp.min_axis_m,250.) {
        let scratch = glass_polish_gradient(p,fp,m,u32(ctl.x));
        grad += scratch.xyz;
        let crossover = continuum_band_gain(fp.min_axis_m,250.,500.);
        scratch_loss = mix(scratch_loss,scratch.w,crossover);
    }
    // Dust and tiny quartz chips cling to the healed lip alone. Filtering the
    // pigment at the same crossover keeps the line from sparkling at distance.
    var mineral = 1.;
    if continuum_band_active(fp.min_axis_m,850.) && abs(m.d_seam_m)<.006 {
        let u = vec2f(dot(p,GLASS_X),dot(p,GLASS_Y))*2600.;
        let salt = glass_noise(u,u32(ctl.x)+199u);
        let lip = exp(-abs(m.d_seam_m)/.0022);
        mineral += (.9*salt-.45)*lip*continuum_band_gain(fp.width_m,850.,3200.);
        // Fine angular fragments sharpen the infill only within a few grain
        // diameters of the slip. Each band fades at its own projected pitch.
        if continuum_band_active(fp.min_axis_m,3200.) {
            let crystal = glass_noise(u*3.74+vec2f(salt*.7),u32(ctl.x)+213u);
            let grit = smoothstep(.32,.62,crystal)-.5;
            mineral += .56*grit*lip*continuum_band_gain(fp.width_m,3200.,12500.);
        }
    }
    let normal = normalize(m.macro_normal_ws-(grad-n*dot(n,grad)));
    return ObsidianSurface(m.albedo_mean*(1.+pigment)*mineral,normal,
        continuum_fold_residual_variance(m.r_base,trace+scratch_loss));
}
