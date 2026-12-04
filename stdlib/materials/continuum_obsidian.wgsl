// Bind ContinuumBank for reading and include continuum.wgsl before this file.
@group(1) @binding(7) var<storage,read> ContinuumBank: array<ContinuumRow>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }

// Uncoated volcanic glass: ((1.50 - 1)/(1.50 + 1)) squared.
const OBSIDIAN_F0 = .04;
struct ObsidianSurface { albedo: vec3f, normal: vec3f, roughness: f32 }
struct GlassImpact { center: vec2f, along: vec2f, span: f32, scale: f32, key: u32 }
const GLASS_BED_M = .235;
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
fn glass_level(layer: i32,seed: u32) -> f32 {
    let k = continuum_hash(bitcast<u32>(layer)^seed);
    return (f32(layer)+.20+.60*glass_random(k))*GLASS_BED_M;
}
struct GlassHistory {
    sd: f32, tangent: vec3f, key: u32, wear: f32, grad: vec3f, height: f32, healed: f32, ash: f32,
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
    return GlassHistory(sd,tangent,select(0u,k,sd>0. && wear>.02),wear,grad,height,healed,ash);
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

fn glass_macro(p: vec3f,n: vec3f,fp: MaterialFootprint,ctl: vec4f,seed: u32) -> ContinuumMacroState {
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
    // Basalt breaks more readily along its cooling fabric. Compress the
    // metric across bedding, then pull the bisector and its width back to metres.
    var cleavage = mat3x3f(vec3f(1,0,0),vec3f(0,1,0),vec3f(0,0,1));
    if ctl.y==2. {
        let a = normalize(vec3f(-.48,.79,.38));
        let b = normalize(cross(a,vec3f(0,0,1)));
        let basis = mat3x3f(a,b,cross(a,b));
        cleavage = mat3x3f(1.45*a,.72*b,basis[2])*transpose(basis);
    }
    var cell = glass_cell(cleavage*p,seed);
    let edge_normal = transpose(cleavage)*cell.across;
    cell.edge /= length(edge_normal);
    cell.across = normalize(edge_normal);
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
    if fp.min_axis_m<.017 && ctl.y!=2. {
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
        let layer = i32(floor(flow.x/GLASS_BED_M));
        let lk = continuum_hash(bitcast<u32>(layer)^seed);
        let d = flow.x-glass_level(layer,seed);
        let along = dot(p,transport);
        let smoke = glass_noise(vec2f(along*8.,p.z*4.),lk+12u);
        // A ~52 mm bed in a 235 mm interval exposes a silver interior beside
        // clear glass. Fine laminae follow the same warped isosurface.
        let w = .012+.029*smoke;
        let sigma_u = length(vec2f(dot(fp.dx_m,du),dot(fp.dy_m,du)));
        // A sharp leading margin trails into entrained smoke. Laminae
        // converge and disappear along strike as the local bed thins.
        let u = d/w;
        let feather = .5*sigma_u/w;
        phase = smoothstep(-1.18-feather,-.69+feather,u)*(1.-smoothstep(.30-feather,1.65+feather,u));
        let thread = .5+.5*cos(8.*u+3.*smoke+1.4*sin(along*18.));
        let lamina = mix(.5,thread,continuum_band_gain(sigma_u,1./w,1.5/w));
        let cloudiness = glass_noise(vec2f(along*22.,u*.9),lk+27u);
        let silver = (.32+.68*smoke)*(.40+.40*cloudiness+.25*lamina);
        base = mix(base,vec3f(.105,.125,.149)*silver,phase);
        r = mix(r,.125+.065*smoke,phase);
    }
    if ctl.y==2. {
        // Whole 12–35 cm cleavage faces expose basalt or fresh glass. Only
        // a step between unlike materials catches a rim; never outline cells.
        let mirror = f32(glass_random(k+73u)<.45);
        let neighbor = f32(glass_random(cell.other+73u)<.45);
        let blend = .5*(1.-smoothstep(0.,max(.0004,aa),cell.edge));
        phase = mix(mirror,neighbor,blend);
        let step_rim = abs(mirror-neighbor)*exp(-abs(cell.edge-.0018)/(.0014+aa))*.0014/(.0014+aa);
        let basalt = vec3f(.039,.040,.042)*(.90+.35*ash);
        base = mix(basalt,glass,phase);
        r = mix(.56+.12*ash,.051+.015*glass_random(k+25u),phase);
        grad = .34*(vec3f(glass_random(k+1u),glass_random(k+2u),glass_random(k+3u))-.5)
              +cell.across*step_rim*.78+mix(.50,.16,phase)*grad;
        r = mix(r,.20,step_rim*.65);
        healed *= .12+.20*phase;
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
    let weight0 = .045+.145*smoothstep(.072,.12,m.r_base)+.72*m.wear_mask*select(1.,1.-m.facies_mix,ctl.y==2.);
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
        continuum_fold_residual_variance(m.r_base,trace+scratch_loss));
}

fn continuum_obsidian(p: vec3f,n: vec3f,fp: MaterialFootprint,ctl: vec4f) -> ObsidianSurface {
    return continuum_obsidian_seeded(p,n,fp,ctl,u32(ctl.x));
}
