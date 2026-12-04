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
        case 0u: { return FabricRecipe(40.,.0144,.000007,.23,.02,
            vec3f(.47,.40,.31),vec3f(.39,.32,.24),vec3f(.09,.075,.058),.37,2.65); }
        // Flax bast bundles vary in girth and stay much rougher than silk.
        case 1u: { return FabricRecipe(32.,.03072,.000105,.74,.58,
            vec3f(.40,.337,.256),vec3f(.285,.225,.157),vec3f(.27,.235,.183),.59,1.15); }
        // Warp-faced 3/1 twill. White weft is most visible at the discrete tie-downs.
        case 2u: { return FabricRecipe(32.,.02432,.000062,.59,.15,
            vec3f(.018,.054,.138),vec3f(.415,.468,.50),vec3f(.20,.30,.43),.57,1.38); }
        // Dye is in the cut pile. A separate fiber scattering lobe supplies the rim.
        case 3u: { return FabricRecipe(40.,.0128,.000019,.62,.12,
            vec3f(.046,.0021,.0072),vec3f(.029,.0012,.0037),vec3f(.87,.036,.15),.27,1.05); }
        // Opposing runs expose warm and dark plied yarn along each chevron.
        default: { return FabricRecipe(32.,.0768,.00028,.79,.31,
            vec3f(.42,.192,.033),vec3f(.013,.051,.074),vec3f(.47,.30,.131),.54,1.30); }
    }
}

fn fabric_rand(k: u32) -> f32 { return f32(continuum_hash(k)>>8u)/16777216.; }

struct FabricYarn { height: f32, warp: f32, tint: f32, crown: f32 }

fn fabric_yarn(q: vec2f, id: u32, seed: u32, r: FabricRecipe, crushed: bool) -> FabricYarn {
    let tc = i32(r.threads);
    let cell = vec2i(floor(q+.5));
    let thread = vec2u((cell%tc+tc)%tc);
    let x = unpack4x8unorm(continuum_hash(thread.x+continuum_hash(seed)));
    let y = unpack4x8unorm(continuum_hash(thread.y+continuum_hash(seed ^ 0x65cf3acdu)));
    // Slubs grow and taper along the thread. The stronger flax bulges occupy only
    // short stretches of a yarn. All phases close at the donor torus boundary.
    let along = q.yx/r.threads;
    let envelopes = pow(.5+.5*cos(FABRIC_TAU*(along*vec2f(3.,2.)+vec2f(x.y,y.y))),vec2f(5.));
    let girth = r.slub*(vec2f(x.x,y.x)-.43+1.05*envelopes*vec2f(x.z,y.z));
    let center = .10*r.slub*sin(FABRIC_TAU*(along*vec2f(2.,3.)+vec2f(x.w,y.w)));
    let across = (q-vec2f(cell)-center)/min(vec2f(.488),vec2f(.419)+.16*girth);
    let crown = pow(max(vec2f(0),1.-across*across),vec2f(1.4));
    var top_warp: bool;
    switch id {
        case 0u: { top_warp = (thread.y+2u*thread.x)%5u != 0u; }
        case 1u: { top_warp = (thread.x+thread.y)%2u==0u; }
        case 2u: { top_warp = (thread.y+4u-thread.x%4u)%4u!=0u; }
        case 3u: { top_warp = (thread.x+thread.y)%2u==0u; }
        default: {
            let run = thread.x%16u;
            let shift = min(run,15u-run);
            top_warp = (thread.y+shift)%4u<2u;
        }
    }
    let h = crown*select(vec2f(.28,1.),vec2f(1.,.28),top_warp)*(1.+.73*girth);
    let warp = smoothstep(-.13,.13,h.x-h.y);
    let pile = mix(h.y,h.x,warp);
    // Relief and sheen change as pile is laid over. Warp/weft stay registered.
    let tint = mix(y.x,x.x,warp)-.5+.29*(pile-.51);
    return FabricYarn(pile*r.relief*select(1.,.57,crushed),warp,tint,pile);
}

fn fabric_anchor(seed: u32) -> vec2f {
    return .041*(vec2f(fabric_rand(seed+89u),fabric_rand(seed+971u))-.5);
}

// This makes the shaded folds and the studio's actual curved sheet share one
// history. x/y are metres, result is (height, dheight/dx, dheight/dy).
fn fabric_drape(q: vec2f, id: u32, seed: u32) -> vec3f {
    let phase = 6.2831853*fabric_rand(seed+41u);
    let bias = .18*(fabric_rand(seed+117u)-.5);
    let k = array(vec2f(33.,9.),vec2f(77.,-15.),vec2f(133.,-29.));
    let amplitudes = array(vec3f(.023,.010,.0044),vec3f(.015,.0045,.0019),
                           vec3f(.018,.006,.0017),vec3f(.021,.0075,.0047),
                           vec3f(.012,.0028,.0011));
    let a = amplitudes[id];
    let bow = 3.6*q.y*q.y+bias*q.y;
    let dk = vec2f(0.,7.2*q.y+bias);
    let collar = 1.-.28*tanh(10.*q.y);
    let th = tanh(10.*q.y);
    let dcollar = -2.8*(1.-th*th);
    var result = vec3f(0.);
    for (var i=0u;i<3u;i++) {
        let b = (dot(q,k[i])+k[i].x*bow)+phase*(1.+.39*f32(i));
        let c = cos(b);
        result += a[i]*vec3f(collar*c, -collar*sin(b)*(k[i]+k[i].x*dk)+vec2f(0.,dcollar*c));
    }
    // The outer cloth curls forward as it leaves the support.
    let edge = q.y+.13*q.x;
    let hem = edge+.091;
    let curl = .026*exp(-90.*hem*hem);
    return result + vec3f(curl,-180.*(edge+.091)*curl*vec2f(.13,1.));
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
    let jac = chart.jacobian;
    let dx = jac*(transpose(basis)*footprint.dx_m).xy;
    let dy = jac*(transpose(basis)*footprint.dy_m).xy;
    let width = max(length(vec2f(dx.x,dy.x)),length(vec2f(dx.y,dy.y)));
    let lod = clamp(log2(max(1.,width*256./r.span)),0.,8.);
    let uv = chart.uv/r.span;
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
    let color = mix(r.weft,r.warp,mix(tex.pigment_phase.a,.5,1.-chart.strength));
    let local_warp = normalize(vec2f(-jac[1].x,jac[0].x));
    let m = continuum_reconstruct_moments(continuum_pullback(tex,jac));
    let thread_pitch = r.span/r.threads;
    // Integer waves per thread and tile keep both filament phases periodic, including
    // the back seam of the studio ball. These are twisted ply slopes, distinct from
    // the yarn-crossing slopes already represented by the moment pyramid.
    let twist = select(3.,2.,id==4u);
    let phases_per_thread = vec2f(select(5.,3.,id==4u),twist);
    let f_warp = phases_per_thread/thread_pitch;
    let f_weft = f_warp.yx;
    let bw = length(vec2f(dot(dx,f_warp),dot(dy,f_warp)));
    let bv = length(vec2f(dot(dx,f_weft),dot(dy,f_weft)));
    let gain = vec2f(1.-smoothstep(.42,.88,bw),1.-smoothstep(.42,.88,bv))*chart.strength;
    let mask = tex.pigment_phase.a;
    let amplitude = select(.024,.062,id==4u)*mix(1.,.56,w);
    let warp_slope = amplitude*normalize(f_warp);
    let weft_slope = amplitude*normalize(f_weft);
    let warp_ws = transpose(jac)*warp_slope;
    let weft_ws = transpose(jac)*weft_slope;
    let phase = FABRIC_TAU*fabric_rand(seed+79u);
    var slope = vec2f(0.);
    var fiber_tint = 0.;
    if any(gain>vec2f(0.)) {
        let turn = FABRIC_TAU*vec2f(dot(chart.uv,f_warp),dot(chart.uv,f_weft))+phase;
        slope = mask*gain.x*warp_ws*cos(turn.x)+(1.-mask)*gain.y*weft_ws*cos(turn.y);
        fiber_tint = dot(sin(turn)*gain,vec2f(mask,1.-mask));
    }
    // A directional sine has half its squared slope in variance. Only the
    // missing filament energy joins the already-filtered meso moment ledger.
    let loss = .5*dot(vec2f(mask*dot(warp_ws,warp_ws),(1.-mask)*dot(weft_ws,weft_ws)),1.-gain*gain);
    let roughness = clamp(continuum_fold_residual_variance(m.r_eff,loss),.12,1.);
    let n = normalize(basis*vec3f(-m.mu*chart.strength-slope,1.));
    let warp = normalize(basis*vec3f(local_warp,0.));
    let albedo = saturate(color*(1.+.52*tex.pigment_phase.rgb+.085*fiber_tint)*mix(1.,1.19,w));
    let stretch = mix(1.,r.stretch,chart.strength*(1.-.28*w));
    let sheen = r.sheen*mix(1.,.69,w)*mix(.84,1.12,tex.second_mask.w);
    return FabricSurface(albedo,n,warp,roughness,stretch,sheen,r.sheen_width);
}
