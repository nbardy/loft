// Include continuum.wgsl and supply continuum_load, as for other Continuum consumers.
// Cloth coordinates follow the textile in metres. U crosses the warp; V runs along it.
struct FabricRecipe {
    threads: f32, span: f32, relief: f32, roughness: f32, slub: f32,
    warp: vec3f, weft: vec3f, sheen: vec3f, sheen_width: f32, stretch: f32,
}
const FABRIC_TAU = 6.28318530718;

fn fabric_recipe(id: u32) -> FabricRecipe {
    switch id {
        // Long five-end floats line up smooth silk filaments. Little exposed weft.
        case 0u: { return FabricRecipe(40.,.0144,.000004,.222,.02,
            vec3f(.42,.376,.298),vec3f(.37,.325,.255),vec3f(.060,.052,.040),.36,2.85); }
        // Flax bast bundles vary in girth and stay much rougher than silk.
        case 1u: { return FabricRecipe(32.,.02048,.000035,.73,.91,
            vec3f(.37,.319,.247),vec3f(.30,.252,.195),vec3f(.23,.196,.149),.62,1.12); }
        // Warp-faced 3/1 twill. White weft is most visible at the discrete tie-downs.
        case 2u: { return FabricRecipe(32.,.01792,.000031,.62,.24,
            vec3f(.009,.030,.102),vec3f(.22,.245,.262),vec3f(.11,.16,.25),.60,1.38); }
        // Dye is in the cut pile. A separate fiber scattering lobe supplies the rim.
        case 3u: { return FabricRecipe(48.,.0096,.000010,.79,.14,
            vec3f(.050,.00043,.0072),vec3f(.032,.00031,.0040),vec3f(.995,.012,.16),.38,1.08); }
        // Opposing runs expose warm and dark plied yarn along each chevron.
        default: { return FabricRecipe(32.,.03456,.000093,.81,.37,
            vec3f(.275,.121,.022),vec3f(.008,.030,.053),vec3f(.29,.22,.14),.61,1.31); }
    }
}

fn fabric_rand(k: u32) -> f32 { return f32(continuum_hash(k)>>8u)/16777216.; }

struct FabricYarn { height: f32, warp: f32, tint: f32, crown: f32 }

fn fabric_yarn(q: vec2f, id: u32, seed: u32, r: FabricRecipe) -> FabricYarn {
    let tc = i32(r.threads);
    // Vary the spacing without reordering picks. This periodic map has a
    // positive derivative on both axes, including at the bank wrap.
    let angle = FABRIC_TAU*q/r.threads;
    let loom = q + select(.14,.46,id==1u)*sin(angle*vec2f(4.,3.)+
        FABRIC_TAU*vec2f(fabric_rand(seed+11u),fabric_rand(seed+19u)));
    let cell = vec2i(floor(loom+.5));
    let thread = vec2u((cell%tc+tc)%tc);
    let x = unpack4x8unorm(continuum_hash(thread.x+continuum_hash(seed)));
    let y = unpack4x8unorm(continuum_hash(thread.y+continuum_hash(seed ^ 0x65cf3acdu)));
    let local = loom-vec2f(cell);
    let along = q.yx/r.threads;
    // Two lengths of flax bulge share each yarn's seed. A slight centerline
    // drift follows those changes in girth and stays inside the yarn cell.
    let short_slub = pow(.5+.5*cos(FABRIC_TAU*(along*vec2f(5.,4.)+vec2f(x.y,y.y))),vec2f(5.));
    let long_slub = pow(.5+.5*cos(FABRIC_TAU*(along*vec2f(2.,3.)+vec2f(x.z,y.z))),vec2f(3.));
    let girth = r.slub*(.68*(vec2f(x.x,y.x)-.55)+.63*long_slub+.61*short_slub);
    let center = .061*r.slub*sin(FABRIC_TAU*(along*vec2f(3.,2.)+vec2f(x.w,y.w)));
    let radius = min(.498-abs(center),vec2f(.415)+.151*girth);
    let across = (local-center)/radius;
    let crown = pow(max(vec2f(0),1.-across*across),vec2f(1.65));
    var top_warp: bool;
    switch id {
        case 0u: { top_warp = (thread.y+2u*thread.x)%5u != 0u; }
        case 1u: { top_warp = (thread.x+thread.y)%2u==0u; }
        case 2u: { top_warp = (thread.y+4u-thread.x%4u)%4u!=0u; }
        case 3u: { top_warp = (thread.x+thread.y)%2u==0u; }
        default: {
            let run = thread.x%16u;
            // Break the run at each reversal, leaving a distinct chevron joint.
            let shift = select(run,17u-run,run>=8u);
            top_warp = (thread.y+shift)%4u<2u;
        }
    }
    // Contact-driven crimp vanishes smoothly at the opposite crown's edge.
    // This lets the same strand continue through adjacent overs and unders.
    let under = select(vec2f(1,0),vec2f(0,1),top_warp);
    let crimp = select(.93,.74,id==1u || id==4u);
    let lift = 1.-crimp*under*crown.yx*crown.yx;
    let h = crown*lift*(1.+.67*girth);
    let overlap = smoothstep(-.14,.14,h.x-h.y);
    var warp = overlap;
    var pile = mix(h.y,h.x,overlap);
    var tint = .28*(mix(y.x,x.x,warp)-.5)+.10*(pile-.5);
    switch id {
        case 0u: {
            warp = .90+.10*overlap;
            tint *= .24;
        }
        case 1u: {
            tint += .29*mix(girth.y,girth.x,overlap);
        }
        case 2u: {
            // The white weft is a cap on the single underpick, not a
            // rectangular color cell. Abrasion lightens the high indigo crown.
            let white_cap = smoothstep(.32,.74,h.y)*smoothstep(.05,.47,h.y-h.x)
                *(1.-smoothstep(.24,.49,abs(local.x)));
            let pick = unpack4x8unorm(continuum_hash(seed+131u*thread.x+thread.y));
            let faded_peak = .53+.39*pick.x;
            warp = 1.-select(faded_peak*white_cap,.045*(1.-overlap),top_warp);
            tint += .28*smoothstep(.42,1.0,h.x)*(.36+.64*long_slub.x);
        }
        case 3u: {
            let tuft = unpack4x8unorm(continuum_hash(seed+thread.x+continuum_hash(thread.y+73u)));
            let tip = (local-.24*(tuft.xy-.5))*vec2f(1.0,1.24);
            let core = pow(max(0.,1.-8.5*dot(tip,tip)),2.);
            // Cut ends sit at varied heights above a nearly hidden backing.
            pile = core*(.55+.69*tuft.z);
            warp = .52+.10*core*(tuft.w-.5);
            tint = .15*core*(tuft.z-.35);
        }
        default: {
            let axis = vec2f(1.25*q.x+1.625*q.y,1.625*q.x-1.25*q.y);
            // Two raised plies remain visible inside each diagonal float.
            let ply_phase = FABRIC_TAU*(axis+vec2f(x.y,y.y));
            let ply = .76*cos(ply_phase)+.24*cos(2.*ply_phase+.47);
            let visible_ply = mix(ply.y,ply.x,overlap);
            pile *= 1.+.37*visible_ply;
            tint += .30*visible_ply*min(1.,pile);
        }
    }
    return FabricYarn(pile*r.relief,warp,tint,pile);
}

fn fabric_donor(q: vec2f,id: u32,seed: u32,r: FabricRecipe) -> ContinuumTexel {
    let e = r.threads/1024.;
    let metres = e*r.span/r.threads;
    let y = fabric_yarn(q,id,seed,r);
    let u0 = fabric_yarn(q-vec2f(e,0),id,seed,r).height;
    let u1 = fabric_yarn(q+vec2f(e,0),id,seed,r).height;
    let v0 = fabric_yarn(q-vec2f(0,e),id,seed,r).height;
    let v1 = fabric_yarn(q+vec2f(0,e),id,seed,r).height;
    let slope = vec2f(u1-u0,v1-v0)/(2.*metres);
    return ContinuumTexel(vec4f(y.tint*vec3f(1.,.94,.86),y.warp),
        vec4f(slope,1000.*y.height,pow(r.roughness,4.)),
        vec4f(slope.x*slope.x,slope.x*slope.y,slope.y*slope.y,saturate(y.crown)));
}

fn fabric_compress(relaxed: ContinuumTexel) -> ContinuumTexel {
    // A scalar height change multiplies slope means by k and raw Q by k².
    // Keeping phase and coverage fixed preserves the yarn at every wear level.
    let k = .57;
    return ContinuumTexel(relaxed.pigment_phase,
        relaxed.slope_height_r4*vec4f(k,k,k,pow(.84,4.)),
        relaxed.second_mask*vec4f(k*k,k*k,k*k,1.));
}

fn fabric_anchor(seed: u32) -> vec2f {
    // The same illuminated shoulder stays registered through the full zoom.
    let loom_offset = vec2f(fabric_rand(seed+89u),fabric_rand(seed+971u))-.5;
    return vec2f(-.057,-.006)+.019*loom_offset;
}

// Five folds descend from offset support points. Spread and free span grow
// below the supports, so the narrow upper creases open into broad weighted bays.
// x/y are metres. Return the same height and gradient to rays and the rest chart.
fn fabric_drape(q: vec2f, id: u32, seed: u32) -> vec3f {
    let centers = array(-.56,-.105,-.021,.093,.55);
    let widths = array(.168,.057,.042,.055,.203);
    let heights = array(.058,.050,.069,.053,.081);
    let fall = array(-.23,.05,.33,.14,-.36);
    let bends = array(.29,.51,-.39,-.31,.44);
    let stiffness = array(.91,1.10,1.25,1.03,1.28);
    let give = array(1.08,.72,.79,1.13,.81);
    let y = tanh(3.2*q.y);
    let dy = 3.2*(1.-y*y);
    var result = vec3f(.023*q.x-.031*q.y,.023,-.031);
    for (var i=0u;i<5u;i++) {
        let jitter = unpack4x8unorm(continuum_hash(seed+467u*i));
        let center = centers[i]+select(.075,.034,i>0u && i<4u)*(jitter.x-.5)
            +fall[i]*q.y+bends[i]*q.y*y*.49;
        let d_center = fall[i]+bends[i]*(y+q.y*dy)*.49;
        let width_base = widths[i]*stiffness[id]*(.88+.28*jitter.y);
        let width = width_base*(1.-.30*y);
        let d_width = -.30*width_base*dy;
        let height_base = heights[i]*give[id]*(.79+.38*jitter.z);
        let height = height_base*(1.-.19*y);
        let d_height = -.19*height_base*dy;
        let u = (q.x-center)/width;
        let bell = exp(-u*u);
        let ridge = height*bell;
        let d_u = vec2f(1.,-d_center-u*d_width)/width;
        result += vec3f(ridge,-2.*u*ridge*d_u+vec2f(0.,d_height*bell));
    }
    // Outside the held centre, secondary folds relax into unequal, finite
    // gathers. Their taper is exactly zero inside the traced studio shell.
    if abs(q.x)>.152 {
        let centers = array(-.67,-.32,.34,.72);
        let widths = array(.059,.051,.067,.075);
        let heights = array(.045,.037,.066,.048);
        let fall = array(-.26,.32,.36,-.36);
        let bends = array(.31,.52,-.53,.38);
        let endpoints = array(-.05,.16,-.16,.23);
        let lengths = array(.41,.35,.34,.41);
        let opening = saturate((abs(q.x)-.152)/.086);
        let mask = opening*opening*(3.-2.*opening);
        let d_mask = vec2f(6.*opening*(1.-opening)*sign(q.x)/.086,0.);
        for (var i=0u;i<4u;i++) {
            let shift = .069*(fabric_rand(seed+827u+137u*i)-.5);
            let center = centers[i]+shift+fall[i]*q.y+bends[i]*.39*q.y*y;
            let dc = fall[i]+bends[i]*.39*(y+q.y*dy);
            let width_base = widths[i]*stiffness[id];
            let width = width_base*(.96-.23*y);
            let dw = -.23*width_base*dy;
            let u = (q.x-center)/width;
            let v = (q.y-endpoints[i])/lengths[i];
            let d_u = vec2f(1.,-dc-u*dw)/width;
            let d_v = vec2f(0.,1./lengths[i]);
            let height = heights[i]*give[id]*exp(-u*u-v*v);
            result += vec3f(mask*height,height*(d_mask-2.*mask*(u*d_u+v*d_v)));
        }
    }
    return result;
}

struct FabricChart {
    uv: vec2f,
    // Gradients of chart U and V expressed along the orthonormal surface axes.
    jacobian: mat2x2f,
    frame: mat3x3f,
    strength: f32,
}
struct FabricSurface {
    albedo: vec3f, normal: vec3f, warp: vec3f, roughness: f32,
    stretch: f32, sheen: vec3f, sheen_width: f32,
}

fn continuum_fabric(chart: FabricChart, rest: vec3f, footprint: MaterialFootprint,
                     controls: vec3f) -> FabricSurface {
    let id = u32(controls.x);
    let seed = u32(controls.y);
    let r = fabric_recipe(id);
    let basis = chart.frame;
    let scale = mat2x2f(vec2f(1,0),vec2f(0,select(1.,.83,id==1u)));
    let jac = scale*chart.jacobian;
    let dx = jac*(transpose(basis)*footprint.dx_m).xy;
    let dy = jac*(transpose(basis)*footprint.dy_m).xy;
    let width = max(length(vec2f(dx.x,dy.x)),length(vec2f(dx.y,dy.y)));
    let lod = clamp(log2(max(1.,width*256./r.span)),0.,8.);
    let material_m = scale*chart.uv;
    let uv = material_m/r.span;
    // Knees of the broad folds polish the exposed warp; across the roll,
    // irregular pressure changes both donors' contribution without sliding a pick.
    let k = vec3f(1.,-.34,.47);
    let w = controls.z*smoothstep(-.26,.86,cos(21.*dot(rest,k)+FABRIC_TAU*fabric_rand(seed+73u))
        +.27*sin(dot(rest,vec3f(51.,24.,17.))+4.*fabric_rand(seed+83u)));
    var tex: ContinuumTexel;
    if lod >= 8. {
        tex = continuum_mix(continuum_unpack_texel(continuum_load(continuum_level_offset(0u,8u)),1.),
                            continuum_unpack_texel(continuum_load(continuum_level_offset(1u,8u)),1.),w);
    } else {
        tex = continuum_mix(continuum_sample_trilinear(0u,uv,lod,1.),continuum_sample_trilinear(1u,uv,lod,1.),w);
    }
    // At sub-texel magnification evaluate the same donor, including both
    // banks, before packing. The resolved yarn cap then stays rounded at 6 mm.
    let texel_footprint = width*256./r.span;
    if texel_footprint<.85 {
        let q = fract(uv)*r.threads;
        let relaxed = fabric_donor(q,id,seed,r);
        let exact = continuum_mix(relaxed,fabric_compress(relaxed),w);
        tex = continuum_mix(exact,tex,smoothstep(.33,.85,texel_footprint));
    }
    let average_warp = continuum_mix(continuum_unpack_texel(continuum_load(continuum_level_offset(0u,8u)),1.),
        continuum_unpack_texel(continuum_load(continuum_level_offset(1u,8u)),1.),w).pigment_phase.a;
    let color = mix(r.weft,r.warp,mix(average_warp,tex.pigment_phase.a,chart.strength));
    let local_warp = normalize(vec2f(-jac[1].x,jac[0].x));
    let m = continuum_reconstruct_moments(continuum_pullback(tex,jac));
    let thread_pitch = r.span/r.threads;
    // Resolved twists and finer longitudinal fibrils contribute independent
    // slope variance. Integer tile frequencies close the shader-ball seam.
    let broad = array(vec2f(5.,3.),vec2f(4.,2.),vec2f(5.,3.),vec2f(6.,3.),vec2f(3.,2.));
    let fine = array(vec2f(12.,1.),vec2f(12.,1.5),vec2f(15.,1.),vec2f(15.,2.),vec2f(11.,1.5));
    let twist_slope = array(.028,.047,.045,.051,.092);
    let fine_slope = array(.018,.066,.039,.070,.089);
    let contrast = array(.048,.11,.090,.075,.17);
    let mask = vec2f(tex.pigment_phase.a,1.-tex.pigment_phase.a);
    let weight = mix(1.,.56,w);
    let phase = FABRIC_TAU*fabric_rand(seed+79u);
    var slope = vec2f(0.);
    var fiber_tint = 0.;
    var loss = 0.;
    for (var band=0u;band<2u;band++) {
        let f_warp = select(broad[id],fine[id],band==1u)/thread_pitch;
        let f_weft = f_warp.yx;
        let bw = length(vec2f(dot(dx,f_warp),dot(dy,f_warp)));
        let bv = length(vec2f(dot(dx,f_weft),dot(dy,f_weft)));
        let gain = (1.-smoothstep(vec2f(.40),vec2f(.88),vec2f(bw,bv)))*chart.strength;
        let amplitude = select(twist_slope[id],fine_slope[id],band==1u)*weight;
        let warp_ws = transpose(jac)*(amplitude*normalize(f_warp));
        let weft_ws = transpose(jac)*(amplitude*normalize(f_weft));
        if any(gain>vec2f(0.)) {
            // Reduce the periodic coordinates before taking high harmonic phases.
            let tile = fract(uv)*r.span;
            let turn = FABRIC_TAU*vec2f(dot(tile,f_warp),dot(tile,f_weft))
                +phase+f32(band)*vec2f(1.7,2.85);
            let shift = mask*gain*cos(turn);
            slope += shift.x*warp_ws+shift.y*weft_ws;
            fiber_tint += dot(sin(turn)*gain,mask)*select(1.,.44,band==1u);
        }
        loss += .5*dot(mask*vec2f(dot(warp_ws,warp_ws),dot(weft_ws,weft_ws)),1.-gain*gain);
    }
    let roughness = clamp(continuum_fold_residual_variance(m.r_eff,loss),.12,1.);
    let n = normalize(basis*vec3f(-m.mu*chart.strength-slope,1.));
    let warp = normalize(basis*vec3f(local_warp,0.));
    // Raised indigo crowns lose dye near pressure points on the folds.
    let fade = select(0.,w*.30*smoothstep(.04,.33,1.-abs(basis[2].z)),id==2u);
    let albedo = saturate(color*(1.+.52*tex.pigment_phase.rgb+contrast[id]*fiber_tint)
        *mix(vec3f(1.),vec3f(1.19+fade,1.19+fade,1.19+.72*fade),w));
    // The aligned satin floats leave a directional mean response even after
    // the individual crests disappear into the moment pyramid.
    let orientation = mix(1.-smoothstep(6.,8.,lod),1.,select(0.,.78,id==0u));
    let stretch = mix(1.,r.stretch,chart.strength*(1.-.28*w)*orientation);
    let sheen = saturate(r.sheen*mix(1.,.69,w)*mix(.87,1.15,tex.second_mask.w));
    return FabricSurface(albedo,n,warp,roughness,stretch,sheen,r.sheen_width);
}
