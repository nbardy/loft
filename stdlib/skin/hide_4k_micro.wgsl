// SPDX-License-Identifier: Apache-2.0
//@import "micro_breakup.wgsl"
// Parched, cracked, desiccated Uruk hide in rest mm. dp contains the two
// pixel vectors pulled back to rest space. The columns of frame are the
// surface gradients of rest XYZ. detail.gradient stays in rest space until
// material layers are composed; variance_trace is in the posed tangent plane.
struct Hide4K {
    detail: SM_Breakup,
    alpha: vec2f,       // wet ridge, dusty trough (GGX slope widths)
    wet: f32,
    ridge: f32,
    bruise: f32,
    blood: f32,
    healed: f32,
    abrasion: f32,
    ash: f32,
    crack_trench: f32,  // [0,1] 2-scale desiccation fissure occupancy
    plate_edge: f32,    // [0,1] upturned curled dry leather plate rim
    crack_grad: vec3f,  // rest-space gradient of desiccation cracks for paint coupling
    plate_id: f32,      // [0,1] per-plate phase for coupled clay flaking
}

// A compact depression (positive depth) or raised fibrotic keloid nodule
// (negative depth). For t = r^2/R^2, P = (11t/3 - 1)(1-t)^3 has zero volume
// integral. The per-axis integral of its squared derivative is 1.25470.
fn hide_pits(p: vec3f, fp_major: f32, metric: f32, pitch: f32, radius: f32,
             depth: f32, density: f32, seed: u32) -> SM_Breakup {
    let k = sm_band_keep(fp_major,.22*radius,.76*radius);
    var d: SM_Breakup;
    let power = 1.25470*metric*density*(.8*radius)*depth*depth/(pitch*pitch*pitch);
    d.variance_trace = power*(1.-k*k);
    if k<=0. { return d; }

    let q = p/pitch;
    let cell = bitcast<vec3u>(vec3i(floor(q)));
    let f = fract(q);
    for (var i=0u; i<8u; i++) {
        let offset = (vec3u(i)>>vec3u(0,1,2))&vec3u(1u);
        let key = (cell+offset)*vec3u(0x8da6b343u,0xd8163841u,0xcb1ab31fu);
        let h = hash_u(key.x^key.y^key.z^seed);
        if f32(h>>24u)>=256.*density { continue; }
        let jitter = vec3f((vec3u(h)>>vec3u(0,8,16))&vec3u(255u))/255.-.5;
        let r = radius*(.6+.4*rnd(h+19u));
        let u = (f-vec3f(offset)-.78*jitter)*(pitch/r);
        let t = dot(u,u);
        let w = max(0.,1.-t);
        let a = k*depth*w*w/3.;
        d.height_mm += a*(11.*t-3.)*w;
        d.gradient += a*(40.-88.*t)*u/r;
    }
    return d;
}

// Signed distance and its gradient define the bed of an expression crease.
// The Gaussian broadens only across the fold, preserving its cross-section.
fn hide_crease(distance_mm: vec4f, dp: mat2x3f, width: f32, depth: f32) -> vec4f {
    let pixel = transpose(dp)*distance_mm.yzw;
    let s2 = width*width+dot(pixel,pixel)/12.;
    let h = -depth*width*inverseSqrt(s2)*exp(-.5*distance_mm.x*distance_mm.x/s2);
    return vec4f(h,-h*distance_mm.x*distance_mm.yzw/s2);
}

// Exact single-pass 2x2x2 octant-centered 3D Voronoi tracking the three
// nearest sites. Shifting the stencil by -0.5 places f in [0.5, 1.5)^3;
// bounded jitter [0.28, 0.72] keeps every crack bisector (e < 0.26*pitch)
// inside the 8-cell stencil at 3.4x lower ALU cost than a 27-cell sweep.
struct HideVoronoi {
    e1: f32,
    n1: vec3f,
    e2: f32,
    n2: vec3f,
    plate_rnd: f32,
    plate_tilt: vec3f,
}

fn hide_voronoi(q: vec3f, pitch: f32, seed: u32) -> HideVoronoi {
    let s = q/pitch;
    let base = vec3i(floor(s-.5));
    let f = s-vec3f(base);
    var d1 = 1e9;
    var d2 = 1e9;
    var d3 = 1e9;
    var r1 = vec3f(0);
    var r2 = vec3f(0);
    var r3 = vec3f(0);
    var h1 = 0u;
    let prime = vec3u(0x8da6b343u,0xd8163841u,0xcb1ab31fu);
    for (var i=0u; i<8u; i++) {
        let o = vec3i(i32(i&1u),i32((i>>1u)&1u),i32((i>>2u)&1u));
        let cell = bitcast<vec3u>(base+o)*prime;
        let h = hash_u(cell.x^cell.y^cell.z^seed);
        let j = vec3f((vec3u(h)>>vec3u(0u,8u,16u))&vec3u(255u))*(.44/255.)+.28;
        let r = vec3f(o)+j-f;
        let d = dot(r,r);
        if d<d1 {
            d3 = d2; r3 = r2;
            d2 = d1; r2 = r1;
            d1 = d;  r1 = r; h1 = h;
        } else if d<d2 {
            d3 = d2; r3 = r2;
            d2 = d;  r2 = r;
        } else if d<d3 {
            d3 = d;  r3 = r;
        }
    }
    let v12 = r2-r1;
    let u12 = v12*inverseSqrt(max(1e-8,dot(v12,v12)));
    let e1 = max(0.,dot(.5*(r1+r2),u12))*pitch;
    let v13 = r3-r1;
    let u13 = v13*inverseSqrt(max(1e-8,dot(v13,v13)));
    let e2 = max(0.,dot(.5*(r1+r3),u13))*pitch;
    let tilt = vec3f(rnd(h1+43u),rnd(h1+59u),rnd(h1+71u))*2.-1.;
    return HideVoronoi(e1,-u12,e2,-u13,rnd(h1+31u),tilt);
}

// Physical desiccation crack cross-section: recessed trench at e=0 climbing
// onto an upturned curled dry leather plate rim at e=sqrt(2)*w_curl.
// Zero derivative at e=0 keeps normals C1 continuous across every bisector.
struct HideCrackEdge {
    height: f32,
    grad: vec3f,
    trench: f32,
    lip: f32,
    variance: f32,
    e_mm: f32,
}

fn hide_crack_edge(e_q: f32, n_q: vec3f, j_t: mat3x3f, dp: mat2x3f,
                   w_trench: f32, depth: f32, w_curl: f32, curl_h: f32,
                   pitch: f32) -> HideCrackEdge {
    let np = j_t*n_q;
    let inv_n = inverseSqrt(max(.25,dot(np,np)));
    let e = e_q*inv_n;
    let n = np*inv_n;
    let span = transpose(dp)*n;
    let px_var = dot(span,span)/12.;

    let st2 = w_trench*w_trench+px_var;
    let rt = w_trench*inverseSqrt(st2);
    let trench = rt*exp(-.5*e*e/st2);
    let h_t = -depth*trench;
    let g_t = (depth*trench*e/st2)*n;
    let v_t = .88623*depth*depth/(w_trench*pitch)*(1.-rt*rt*rt);

    let sc2 = w_curl*w_curl+px_var;
    let rc = w_curl*inverseSqrt(sc2);
    let inv_sc2 = 1./sc2;
    let u2 = e*e*inv_sc2;
    let ex = exp(-.5*u2);
    let rc3 = rc*rc*rc;
    // Compact window tapers curl smoothly to exact 0 inside 0.26*pitch
    // so the 8-cell Voronoi stencil is C1 continuous with zero cell seams.
    let win = smoothstep(.26*pitch,.16*pitch,e);
    let h_c = curl_h*rc3*u2*ex*win;
    let g_c = (curl_h*rc3*e*inv_sc2*(2.-u2)*ex*win)*n;
    let v_c = 1.15*curl_h*curl_h/(w_curl*pitch)*(1.-rc3);
    let lip = saturate(1.36*u2*ex*rc)*win;
    return HideCrackEdge(h_t+h_c,g_t+g_c,trench,lip,v_t+v_c,e);
}

// scar and fold are signed heights and gradients in rest mm.
// oil_zone locates sweat; tension elongates pores & cracks along skin pull.
fn hide_4k_micro(p: vec3f, dp: mat2x3f, frame: mat3x3f, oil_zone: f32, tension: f32,
                 scar: vec4f, fold: vec4f, seed: u32) -> Hide4K {
    let fp_major = sm_fp_major(dp);
    let metric = vec3f(dot(frame[0],frame[0]),dot(frame[1],frame[1]),dot(frame[2],frame[2]));
    let metric_sum = dot(metric,vec3f(1));
    let stretch = mix(vec3f(1),vec3f(1.26,.72,1.),tension);
    let stretched_fp = sm_fp_major(mat2x3f(dp[0]*stretch,dp[1]*stretch));
    let stretched_metric = dot(metric,stretch*stretch);

    // Bold 20-60 mm macro regions drive bruised-slate / blackened / raw-red
    // cheek mottling AND localize parched cracking so quiet flesh breathes.
    let macro48 = bcc_noise(p/46.,seed+307u).x;
    let macro24 = bcc_noise(p/23.,seed+101u).x;
    let broad = bcc_noise(p/14.5,seed).x;
    let grain = bcc_noise(p/5.2,seed+3u);
    let k = sm_band_keep(fp_major,1.6,7.4);
    let mass = k*grain.x;
    let cluster = smoothstep(-.41,.47,mass+.36*broad);
    let loose = .52+.48*tension;

    // Anisotropic facial flow + 2-octave organic warp turns Voronoi bisectors
    // into weathered longitudinal hide fractures (never geometric reptile scales).
    let brow_flow = smoothstep(302.,342.,p.y);
    let aniso = mix(vec3f(1.28,.76,1.),vec3f(.78,1.34,1.),brow_flow);
    let wx1 = bcc_noise(p/16.,seed+201u);
    let wy1 = bcc_noise(p/16.,seed+211u);
    let wz1 = bcc_noise(p/16.,seed+223u);
    let k_w2 = sm_band_keep(fp_major,1.1,4.8);
    var wx2 = vec4f(0);
    var wy2 = vec4f(0);
    var wz2 = vec4f(0);
    if k_w2>0. {
        wx2 = bcc_noise(p/4.6,seed+233u);
        wy2 = bcc_noise(p/4.6,seed+241u);
        wz2 = bcc_noise(p/4.6,seed+251u);
    }
    let warped = p+3.35*vec3f(wx1.x,wy1.x,wz1.x)+(.92*k_w2)*vec3f(wx2.x,wy2.x,wz2.x);
    let q = warped*aniso;
    let j_t = mat3x3f(
        (vec3f(1,0,0)+(3.35/16.)*wx1.yzw+(.92*k_w2/4.6)*wx2.yzw)*aniso.x,
        (vec3f(0,1,0)+(3.35/16.)*wy1.yzw+(.92*k_w2/4.6)*wy2.yzw)*aniso.y,
        (vec3f(0,0,1)+(3.35/16.)*wz1.yzw+(.92*k_w2/4.6)*wz2.yzw)*aniso.z
    );

    // Patchy desiccation + tearing continuity mask: intact oily/bruised flesh
    // stays thick fibrous leather (~50-60% of face) while genuinely parched
    // zones open into localized, branching desiccation tears (ZERO uniform grid!).
    let dry_macro = bcc_noise(p/34.,seed+281u).x;
    let dry_mid = bcc_noise(p/11.5,seed+263u).x;
    let tear_break = smoothstep(-.05,.50,bcc_noise(p/4.8,seed+289u).x+.40*dry_mid);
    let dry_patch = smoothstep(-.05,.52,.56*dry_macro+.44*dry_mid+.28*tension-.44*oil_zone);
    let crack_active = dry_patch*tear_break;
    let parch = saturate(.26+.64*dry_patch+.16*broad-.26*oil_zone);
    // Gate the secondary Voronoi bisector (e2) independently so fissures
    // branch and terminate organically instead of closing into reptile tiles.
    let e2_gate = smoothstep(.32,.80,crack_active)*smoothstep(-.08,.48,bcc_noise(p/7.3,seed+293u).x);

    var d: SM_Breakup;
    // Scale 1: 3-9 mm localized dried desiccated hide splits (pitch 6.6 mm).
    let k_c1 = sm_band_keep(fp_major,1.6,8.4);
    let w_t1 = mix(.11,.24,dry_patch*tear_break);
    let depth1 = (.44*crack_active)*loose;
    let w_c1 = 2.45*w_t1;
    let curl1 = (.16*crack_active)*loose;
    var trench1 = 0.;
    var lip1 = 0.;
    var crack_grad = vec3f(0);
    var plate_id = .5;
    var plate_rnd = .5;
    if k_c1>0. && (crack_active>.01 || p.y>288.) {
        let v1 = hide_voronoi(q,6.6,seed+269u);
        let c1a = hide_crack_edge(v1.e1,v1.n1,j_t,dp,w_t1,depth1*k_c1,w_c1,curl1*k_c1,6.6);
        let c1b = hide_crack_edge(v1.e2,v1.n2,j_t,dp,w_t1,depth1*e2_gate*k_c1,w_c1,curl1*e2_gate*k_c1,6.6);
        let raw_t1 = (1.-(1.-c1a.trench)*(1.-e2_gate*c1b.trench))*k_c1;
        trench1 = raw_t1*crack_active;
        let b_lip = e2_gate*c1b.lip;
        lip1 = saturate(c1a.lip+b_lip-.45*c1a.lip*b_lip)*(1.-.84*raw_t1)*crack_active*k_c1;
        let plate_mask = smoothstep(.45*w_t1,2.4*w_t1,min(c1a.e_mm,c1b.e_mm));
        plate_rnd = v1.plate_rnd;
        plate_id = mix(.5,v1.plate_rnd,plate_mask);
        let tilt_g = .048*loose*crack_active*k_c1*plate_mask*v1.plate_tilt;
        d.height_mm += c1a.height+c1b.height;
        d.gradient += c1a.grad+c1b.grad+tilt_g;
        d.variance_trace += c1a.variance+c1b.variance;
        crack_grad += c1a.grad+c1b.grad;
    } else if crack_active>.01 {
        d.variance_trace += 1.2*(.88623*depth1*depth1/(w_t1*6.6)+1.15*curl1*curl1/(w_c1*6.6));
    }

    // Scale 2: 0.8-2.2 mm fine parched micro-fissures inside truly dry cores.
    let k_c2 = sm_band_keep(stretched_fp,.34,1.82);
    let sub_gain = crack_active*(.34+.66*lip1+.30*plate_rnd)*(1.-.68*trench1);
    let w_t2 = mix(.045,.092,dry_patch);
    let depth2 = (.17*sub_gain)*loose;
    let w_c2 = 2.35*w_t2;
    let curl2 = (.075*sub_gain)*loose;
    var trench2 = 0.;
    var lip2 = 0.;
    if k_c2>0. && sub_gain>.06 {
        let q2 = q*stretch;
        let j_t2 = mat3x3f(j_t[0]*stretch.x,j_t[1]*stretch.y,j_t[2]*stretch.z);
        let v2 = hide_voronoi(q2,1.65,seed+277u);
        let e2_g2 = smoothstep(.28,.75,sub_gain)*e2_gate;
        let c2a = hide_crack_edge(v2.e1,v2.n1,j_t2,dp,w_t2,depth2*k_c2,w_c2,curl2*k_c2,1.65);
        let c2b = hide_crack_edge(v2.e2,v2.n2,j_t2,dp,w_t2,depth2*e2_g2*k_c2,w_c2,curl2*e2_g2*k_c2,1.65);
        let raw_t2 = (1.-(1.-c2a.trench)*(1.-e2_g2*c2b.trench))*k_c2;
        trench2 = raw_t2*sub_gain;
        let b_lip2 = e2_g2*c2b.lip;
        lip2 = saturate(c2a.lip+b_lip2-.45*c2a.lip*b_lip2)*(1.-.84*raw_t2)*sub_gain*k_c2;
        d.height_mm += c2a.height+c2b.height;
        d.gradient += c2a.grad+c2b.grad;
        d.variance_trace += c2a.variance+c2b.variance;
        crack_grad += .45*(c2a.grad+c2b.grad);
    } else if sub_gain>.06 {
        d.variance_trace += 1.1*(.88623*depth2*depth2/(w_t2*1.65)+1.15*curl2*curl2/(w_c2*1.65));
    }

    let crack_trench = saturate(trench1+.54*trench2*(1.-.45*trench1));
    let plate_edge = saturate(lip1+.50*lip2)*(1.-.82*crack_trench);

    // Continuous 2-octave domain-warped ridged leather crinkle across 100% of bare
    // hide so areas outside desiccation splits NEVER drop to soft blurry mud.
    let langer_scale = mix(vec3f(.26,.94,.45),vec3f(.90,.28,.45),brow_flow);
    let langer_metric = dot(metric,langer_scale*langer_scale);
    let k_lang = sm_band_keep(fp_major,.30,2.5);
    let lw = .24*loose*(1.-.28*crack_active);
    let var_lang = .584715*langer_metric*(lw*1.48)*(lw*1.48)*(1.+.48*.48*2.15*2.15);
    d.variance_trace += var_lang*(1.-k_lang*k_lang);
    var crinkle_valley = 0.;
    if k_lang>0. {
        let p_lang = p*langer_scale;
        let lf1 = bcc_noise(p_lang*1.48+.42*grain.yzw,seed+331u);
        let lf2 = bcc_noise(p_lang*3.15+.28*lf1.yzw,seed+347u);
        // Smooth ridged leather valleys between puffy gnarled foam-latex pads.
        let r1 = sqrt(lf1.x*lf1.x+.036);
        let r2 = sqrt(lf2.x*lf2.x+.042);
        let dr1 = -lf1.x/r1;
        let dr2 = -lf2.x/r2;
        let fold_w = lw*k_lang;
        d.height_mm += fold_w*(.65*lf1.x-.55*(r1-.24)+.48*(.32-r2));
        d.gradient += fold_w*((.65+.55*dr1)*1.48*lf1.yzw+.48*3.15*dr2*lf2.yzw)*langer_scale;
        crinkle_valley = k_lang*saturate(.55-.95*r1+.55*(.30-r2));
    }

    // Raised knotted keloid scars (negative depth lifts center with recessed
    // fibrotic margin) + dense deep Weta foam-latex pores across 100% of bare hide.
    let keloid_zone = smoothstep(-.14,.50,macro24+.36*broad+.45*abs(scar.x));
    let welts = hide_pits(p,fp_major,metric_sum,12.2,5.1,-.78*loose*keloid_zone,.44,seed+109u);
    let knots = hide_pits(p,fp_major,metric_sum,5.6,2.75,-.64*loose*(.44+.56*cluster),.66,seed+117u);
    let pores = hide_pits((p+.65*grain.yzw)*stretch,stretched_fp,stretched_metric,.90,.40,
                          .28*loose*(.62+.38*cluster)*(1.-.40*crack_trench),.68,seed+7u);
    let knot_lift = saturate(2.3*max(0.,welts.height_mm+knots.height_mm));
    d.height_mm += welts.height_mm+knots.height_mm+pores.height_mm+.40*loose*mass;
    d.gradient += welts.gradient+knots.gradient+pores.gradient*stretch+(.40/5.2)*loose*k*grain.yzw;
    d.variance_trace += welts.variance_trace+knots.variance_trace+pores.variance_trace
        + .584715*metric_sum*(.40/5.2)*(.40/5.2)*loose*loose*(1.-k*k);

    // Stronger 1.45 mm + 0.58 mm pebble leather grain so 4K macros stay tack-sharp.
    let scale = vec2f(1.45,.58);
    let amplitude = vec2f(.195,.088)*loose*(.62+.70*cluster);
    var raised = knot_lift;
    for (var i=0u; i<2u; i++) {
        let pitch = scale[i];
        let keep = sm_band_keep(stretched_fp,.34*pitch,1.33*pitch);
        let slope = amplitude[i]/pitch;
        d.variance_trace += .584715*stretched_metric*slope*slope*(1.-keep*keep);
        if keep>0. {
            let nodule = bcc_noise(p*stretch/pitch,seed+13u+i);
            d.height_mm += keep*amplitude[i]*nodule.x;
            d.gradient += keep*slope*nodule.yzw*stretch;
            raised += keep*select(.82,.44,i==1u)*nodule.x;
        }
    }

    // Expression creases & pre-sculpted cheekbone scar with raised keloid bank.
    let scar_keep = sm_band_keep(fp_major,.68,3.3);
    let scar_edge = smoothstep(.18,1.35,abs(scar.x))*scar_keep;
    let healed = saturate(.65*knot_lift+.52*scar_edge);
    let injury = .115*scar_keep*scar+fold;
    d.height_mm += injury.x;
    d.gradient += injury.yzw;

    let trough = saturate(crack_trench+.45*crinkle_valley-3.2*pores.height_mm-.70*injury.x);
    let ridge = smoothstep(-.26,.44,.52*mass+.86*raised+.36*plate_edge-.84*trough);
    let vein = (1.-smoothstep(.018,.113+.05*fp_major,abs(grain.x+.22*broad)))
             *k*smoothstep(-.12,.56,-broad);

    // Bold 20-60 mm mottled hide breakup matching orc_34_uruk_hai_practical.jpg
    // & 01_daylight_front_clean_00m06s.png: smoky charcoal-iron base with
    // localized raw oxblood cheek mottling and bone-dry ash rims.
    let abrasion = smoothstep(.04,.54,.62*macro48+.50*macro24+.30*mass+.36*healed);
    let bruise = saturate(.48-.56*macro48-.40*macro24-.20*broad+.24*vein+.32*healed+.18*crack_trench);
    let dry_rim = smoothstep(.20,.74,plate_edge)*dry_patch*(1.-.72*oil_zone);
    let dirt = saturate(smoothstep(.08,.64,-.42*macro24+.48*parch+.36*plate_edge-.58*oil_zone)+.30*dry_rim);
    let blood = saturate(
        smoothstep(.20,.74,.46*oil_zone+.32*mass-.34*broad+.64*healed-.24)*(.32+.68*max(abrasion,healed))
        + .24*crack_trench*max(abrasion,healed)
    );

    // Fierce wet-greasy vs bone-dry material separation: sweat & oil gleam sharply
    // across intact nodular cheek/brow/nose leather while parched rims stay bone-dry matte.
    let sweat = smoothstep(.10,.56,.94*oil_zone+.38*ridge+.46*blood-.60*dirt);
    let wet = sweat*(1.-.75*dry_rim);
    let alpha = vec2f(mix(.35,.074,wet),mix(.52,.76,dirt));
    d.log_mel_blood = vec2f(.22*broad+.18*macro48-.12*plate_edge+.22*trough,
                            .35*mass+.54*vein+.66*blood+.38*healed+.34*abrasion);
    d.spec_mul = mix(.22,2.65,wet)*(1.-.72*dry_rim);
    return Hide4K(d,alpha,wet,ridge,bruise,blood,healed,abrasion,dirt,
                  crack_trench,plate_edge,crack_grad,plate_id);
}

// Photographic Weta Uruk-hai hide albedo matching 01_daylight_front_clean_00m06s.png
// & orc_34_uruk_hai_practical.jpg: smoky charcoal-slate & iron-ash hide with
// localized raw oxblood lesions and organic cracks (no pale spiderweb outlines).
fn hide_4k_albedo(h: Hide4K, spectral: vec3f) -> vec3f {
    let umber = spectral*vec3f(.42,.43,.46)+vec3f(.016,.017,.020);
    let slate = mix(vec3f(.082,.088,.095),vec3f(.021,.023,.026),h.bruise);
    let base = mix(umber,slate,.68+.28*h.bruise)*(.80+.38*h.ridge);
    // Restrained dusty ash on upturned edges (cut .34 -> .11 to kill spiderweb Voronoi decals).
    let dust_col = mix(vec3f(.105,.106,.104),vec3f(.130,.129,.126),h.plate_edge);
    let dusty = mix(base,dust_col,saturate(.24*h.ash+.11*h.plate_edge*(1.-.82*h.wet)));
    // Concentrated raw oxblood lesions on abraded/scarred zones only.
    let raw_red = vec3f(.122,.026,.020)*(.76+.44*h.ridge);
    let tissue = mix(dusty,raw_red,.44*smoothstep(.28,.84,h.abrasion)*(1.-.32*h.plate_edge));
    let keloid = mix(tissue,vec3f(.082,.048,.046),.30*h.healed);
    // Natural fissure depth blended organically into dark charcoal-slate hide.
    let trench_col = mix(vec3f(.013,.012,.013),vec3f(.036,.007,.007),h.wet);
    let cracked = mix(keloid,trench_col,.30*h.crack_trench);
    let clot = mix(vec3f(.015,.003,.004),vec3f(.050,.005,.005),h.wet);
    return mix(cracked,clot,.64*h.blood);
}
