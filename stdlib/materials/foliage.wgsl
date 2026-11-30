// Shared linear-RGB optics. No frame uniforms, textures, RNG state or derivatives.
// All vectors share a space. V and L point away from the sheet. The surface is
// prepared for one outgoing direction (camera or previous path vertex).
const LEAF_F0 = 0.038;
const LEAF_INV_PI = 0.31830988618;
const LEAF_COAT_ROUGHNESS = 0.12;

struct LeafMaterial {
    albedo_top: vec3f, albedo_bottom: vec3f, trans_tint: vec3f,
    roughness_top: f32, roughness_bottom: f32, coat_weight_top: f32,
    translucency: f32, normal_blend: f32,
}
struct LeafSurface {
    n_geom: vec3f, n_macro: vec3f, rho_d: vec3f, tau_d: vec3f,
    roughness: f32, coat_weight: f32, blade_thinness: f32, n_dot_v: f32,
}
// Loft callback signatures use the same records as native WGSL callers.
alias loft_type_LeafMaterial = LeafMaterial;
alias loft_type_LeafSurface = LeafSurface;

fn broadleaf_material() -> LeafMaterial {
    return LeafMaterial(vec3f(0.035,0.19,0.068), vec3f(0.112,0.265,0.155),
        vec3f(0.58,0.89,0.21), 0.32,0.75,0.35,0.52,0.56);
}

// UV crosses the blade / runs petiole to tip. half_width_ratio is local
// half-width divided by blade length, so the vein angle is in tissue space.
// footprint is the phase variation in cycles per pixel: fwidth(leaf_vein_phase)
// in raster, or the corresponding ray differential. Output is (slopes, mm).
fn leaf_vein_phase(uv: vec2f, half_width_ratio: f32) -> f32 {
    let x = abs(uv.x * 2.0 - 1.0);
    let axial = uv.y - half_width_ratio*x*(1.11061 + 0.68*x);
    // Opposing secondaries emerge at staggered points on the midrib.
    let stagger = smoothstep(-0.08,0.08,uv.x-0.5);
    return 7.6*axial + 0.18*sin(9.7*axial)+0.12*sin(19.0*axial+0.7)
        + stagger*(0.12+0.12*sin(14.0*axial))+0.09*x*sin(21.0*uv.y);
}
fn leaf_blade(uv: vec2f, half_width_ratio: f32, footprint: f32) -> vec3f {
    let x = uv.x * 2.0 - 1.0;
    let t = saturate(uv.y);
    let radius = 0.055 * (1.0 - 0.76*t);
    let rib = exp(-abs(x)/radius);
    let phase = leaf_vein_phase(uv, half_width_ratio);
    let wave = 6.2831853*phase;
    let bell = 0.5 + 0.5*cos(wave);
    let resolve = 1.0 - smoothstep(0.15,0.65,footprint);
    let shoulder = smoothstep(0.015,0.075,abs(x))*(1.0-smoothstep(0.80,1.0,abs(x)));
    // Lateral bundles taper into the marginal network. Their distal
    // branches and cross veins enclose the repeating mesophyll areoles.
    let taper = 1.0-0.83*smoothstep(0.15,1.0,abs(x));
    let lat = shoulder*mix(0.124,pow(bell,mix(16.0,32.0,abs(x))),resolve)*taper;
    let bay = fract(phase+0.5)-0.5;
    let branches = 7.1*abs(x)+2.5*uv.y+0.33*sin(10.0*uv.y+4.4*x)
        + bay*(1.3+0.5*sin(2.9*phase))+0.11*sin(7.0*bay+phase);
    let cell_wave = 0.5+0.5*cos(6.2831853*branches);
    let fine = pow(cell_wave,9.0)*shoulder*(1.0-smoothstep(0.25,0.49,abs(bay)));
    let cross_rib = pow(0.5+0.5*cos(6.2831853*(3.0*bay+0.31*sin(2.9*branches))),13.0);
    let filigree = (0.058*fine+0.026*cross_rib*shoulder)*resolve;
    let flank = shoulder*0.23*sin(wave)*pow(bell,6.0)*resolve*taper;
    let cell = (0.028*sin(2.0*wave+7.0*x)+0.025*sin(6.2831853*branches))*resolve;
    // A continuous thickness gradient makes the near-rib tissue more opaque
    // before reaching the dark vascular bundle itself.
    let lamina = mix(0.16,0.085,t)+0.062*(1.0-abs(x))*(1.0-0.4*t)
        +0.020*sin(3.5*phase+0.8*sin(9.0*x))*resolve;
    return vec3f(sign(x)*(-0.23*(1.0-rib)+flank)+0.3*cell, -flank+cell,
        lamina+0.80*rib+0.32*lat+filigree);
}

// n_raw is the anatomical top normal. The other two axes point along
// increasing blade u/v, including on a mirrored UV island. A thickness map
// can supply blade.z and a normal map can replace the two procedural slopes.
fn build_leaf_surface(mat: LeafMaterial, n_raw: vec3f, across: vec3f, along: vec3f,
    n_proxy_shell: vec3f, front_facing: bool, blade: vec3f, instance_jitter: f32, V: vec3f) -> LeafSurface {
    let face = select(-1.0,1.0,front_facing);
    let n = face*normalize(n_raw + across*blade.x + along*blade.y);
    // The proxy is supplied in the same anatomical hemisphere as n_raw.
    let shell = face*normalize(n_proxy_shell);
    let blended = mix(n,shell,saturate(mat.normal_blend));
    let macro_n = select(n,blended/max(length(blended),1e-6),dot(blended,blended)>1e-10);
    let jitter = clamp(instance_jitter,-1.0,1.0);
    let albedo = saturate(select(mat.albedo_bottom,mat.albedo_top,front_facing)
        * (vec3f(1)+jitter*vec3f(0.12,0.08,-0.10)));
    let mm = max(blade.z,0.0);
    let thin = 1.0-smoothstep(0.15,0.55,mm);
    let t_mask = saturate(mat.translucency)*thin;
    let rho = albedo*(1.0-0.5*t_mask);
    // PROSPECT-inspired RGB Beer-Lambert approximation. mm and inverse mm.
    let tint = saturate(mat.trans_tint)*exp(-vec3f(4.2,1.35,6.8)*mm);
    let tau = min(tint*t_mask,vec3f(1)-rho);
    let rough = clamp(select(mat.roughness_bottom,mat.roughness_top,front_facing)+0.06*jitter,0.08,0.98);
    return LeafSurface(n,macro_n,rho,tau,rough,select(0.05,saturate(mat.coat_weight_top),front_facing),
        thin,saturate(dot(n,V)));
}

fn multi_bounce_ao(ao: f32, rho_d: vec3f) -> vec3f {
    let x = saturate(ao);
    let a = 2.0404*rho_d-0.3324;
    let b = -4.7951*rho_d+0.6417;
    let c = 2.7552*rho_d+0.6903;
    return saturate(max(vec3f(x),((a*x+b)*x+c)*x));
}

fn leaf_fresnel(mu: f32) -> f32 {
    return LEAF_F0+(1.0-LEAF_F0)*pow(1.0-saturate(mu),5.0);
}
fn leaf_body_budget(f: f32, coat: f32) -> f32 { return (1.0-f)*(1.0-coat*f); }

// D, Smith lambda terms and the visible-normal PDF use the same alpha.
fn leaf_ggx_d(nh: f32, a2: f32) -> f32 {
    let q = (1.0-nh*nh)+nh*nh*a2;
    return LEAF_INV_PI*a2/(q*q);
}
fn leaf_smith_root(mu: f32, a2: f32) -> f32 { return sqrt(a2+(1.0-a2)*mu*mu); }
fn leaf_ggx(nh: f32, nv: f32, nl: f32, rough: f32) -> vec2f {
    let a2 = rough*rough*rough*rough;
    let d = leaf_ggx_d(nh,a2);
    let rv = leaf_smith_root(nv,a2);
    // First component is BRDF * incident cosine without Fresnel. Second
    // component is the VNDF reflection PDF after the half-vector Jacobian.
    return vec2f(d*0.5*nl/max(nl*rv+nv*leaf_smith_root(nl,a2),1e-12), 0.5*d/(nv+rv));
}

// Over the full sphere integral max(n.l+w,0) dOmega = pi*(1+w)^2;
// clipping the wrapped lobe at the anatomical horizon only removes energy.
fn leaf_wrap(mu: f32, w: f32) -> f32 { return LEAF_INV_PI*max(mu+w,0.0)/((1.0+w)*(1.0+w)); }

fn eval_leaf_direct_light(s: LeafSurface, V: vec3f, L: vec3f, light_radiance: vec3f) -> vec3f {
    let nv = saturate(dot(s.n_geom,V));
    let nl = clamp(dot(s.n_geom,L),-1.0,1.0);
    let macro_l = dot(s.n_macro,L);
    let fv = leaf_fresnel(nv);
    let budget = leaf_body_budget(fv,s.coat_weight);
    if nl > 0.0 && nv > 0.0 {
        let h = normalize(V+L);
        let nh = saturate(dot(s.n_geom,h));
        let f = leaf_fresnel(dot(V,h));
        // Cap directional lobe energies at the available view-side cuticle
        // budget. This bound also holds for white reflectors and tilted proxies.
        let coat = s.coat_weight*fv;
        let spec = min(f,fv)*((1.0-coat)*leaf_ggx(nh,nv,nl,s.roughness).x
            + s.coat_weight*leaf_ggx(nh,nv,nl,LEAF_COAT_ROUGHNESS).x);
        let kd = min(budget,leaf_body_budget(f,s.coat_weight));
        return light_radiance*(vec3f(spec)+s.rho_d*kd*leaf_wrap(macro_l,0.25));
    }
    let t_enter = 1.0-leaf_fresnel(-nl);
    let forward = pow(saturate(dot(V,-normalize(L+0.45*s.n_geom))),4.0);
    // A convex mixture. 1/(2*pi) bounds the integral of the distorted
    // forward peak over the incident back hemisphere for every view.
    let back = mix(leaf_wrap(-macro_l,0.35),0.5*LEAF_INV_PI*forward,0.35);
    return light_radiance*s.tau_d*(budget*t_enter*back);
}

// sky inputs are diffuse irradiance / pi at +/- n_macro. The front sample is
// also a low-frequency environment reflection estimate for the waxy cuticle.
fn eval_leaf_ibl(s: LeafSurface, sky_front: vec3f, sky_back: vec3f, ao: f32) -> vec3f {
    let budget = leaf_body_budget(leaf_fresnel(s.n_dot_v),s.coat_weight);
    return budget*(sky_front*s.rho_d*multi_bounce_ao(ao,s.rho_d)+sky_back*s.tau_d)
        + (1.0-budget)*sky_front;
}

struct LeafBsdfSample { wi: vec3f, throughput_mul: vec3f, pdf: f32, is_transmission: bool }

fn leaf_basis(n: vec3f) -> mat3x3f {
    let up = select(vec3f(0,0,1),vec3f(0,1,0),abs(n.z)>0.9);
    let t = normalize(cross(up,n));
    return mat3x3f(t,cross(n,t),n);
}

// Heitz's isotropic GGX visible-normal sampler in the local tangent frame.
fn leaf_sample_vndf(v: vec3f, rough: f32, u: vec2f) -> vec3f {
    let alpha = rough*rough;
    let vh = normalize(vec3f(alpha*v.xy,v.z));
    let len2 = dot(vh.xy,vh.xy);
    let t1 = select(vec3f(1,0,0),vec3f(-vh.y,vh.x,0)/sqrt(max(len2,1e-20)),len2>0.0);
    let p = sqrt(u.x)*vec2f(cos(6.2831853*u.y),sin(6.2831853*u.y));
    let py = mix(sqrt(max(0.0,1.0-p.x*p.x)),p.y,0.5*(1.0+vh.z));
    let h = t1*p.x+cross(vh,t1)*py+vh*sqrt(max(0.0,1.0-p.x*p.x-py*py));
    return normalize(vec3f(alpha*h.xy,max(h.z,0.0)));
}

fn leaf_probabilities(s: LeafSurface, nv: f32) -> vec4f {
    let f = leaf_fresnel(nv);
    let coat = s.coat_weight*f;
    let body = leaf_body_budget(f,s.coat_weight);
    let lum = vec3f(0.2126,0.7152,0.0722);
    let r = dot(s.rho_d,lum);
    let t = dot(s.tau_d,lum);
    // Store both body probabilities explicitly. Subtraction at a near-opaque
    // vein would round a small positive transmission PDF all the way to zero.
    let denom = max(r+t,1e-30);
    return vec4f((1.0-coat)*f,coat,body*select(1.0,r/denom,r+t>0.0),body*t/denom);
}

fn leaf_bsdf_pdf(s: LeafSurface, wo: vec3f, wi: vec3f) -> f32 {
    let nv = saturate(dot(s.n_geom,wo));
    if nv <= 0.0 { return 0.0; }
    let nl = dot(s.n_geom,wi);
    let p = leaf_probabilities(s,nv);
    if nl <= 0.0 { return p.w*(-nl)*LEAF_INV_PI; }
    let nh = saturate(dot(s.n_geom,normalize(wo+wi)));
    return p.x*leaf_ggx(nh,nv,nl,s.roughness).y
        + p.y*leaf_ggx(nh,nv,nl,LEAF_COAT_ROUGHNESS).y + p.z*nl*LEAF_INV_PI;
}

// u_lobe and the two u_dir variates are independent uniform [0,1). A PDF of
// zero is a terminated path (a VNDF reflection below the geometric horizon).
// Non-null weights include all overlapping lobes and their mixture PDF for MIS.
fn sample_leaf_bsdf(s: LeafSurface, wo: vec3f, u_lobe: f32, u_dir: vec2f) -> LeafBsdfSample {
    let basis = leaf_basis(s.n_geom);
    let v = transpose(basis)*wo;
    if v.z <= 0.0 { return LeafBsdfSample(s.n_geom,vec3f(0),0.0,false); }
    let p = leaf_probabilities(s,v.z);
    var wi: vec3f;
    if u_lobe < p.x+p.y {
        let rough = select(s.roughness,LEAF_COAT_ROUGHNESS,u_lobe>=p.x);
        wi = basis*reflect(-v,leaf_sample_vndf(v,rough,u_dir));
        if dot(wi,s.n_geom)<=0.0 { return LeafBsdfSample(wi,vec3f(0),0.0,false); }
    } else {
        let z = sqrt(1.0-u_dir.x);
        let xy = sqrt(u_dir.x)*vec2f(cos(6.2831853*u_dir.y),sin(6.2831853*u_dir.y));
        wi = basis*vec3f(xy,select(z,-z,p.w>0.0 && 1.0-u_lobe<=p.w));
    }
    let pdf = leaf_bsdf_pdf(s,wo,wi);
    return LeafBsdfSample(wi,eval_leaf_direct_light(s,wo,wi,vec3f(1))/max(pdf,1e-30),pdf,dot(wi,s.n_geom)<0.0);
}

// Fragment adapter for two-sided sheet or lock UVs. u crosses the blade,
// v runs root to tip. Bind COLOR to foliage_chlorophyll_color and SHADE to
// foliage_shade in draw(). Volume callbacks can call both Loft functions directly.
struct FrondSurface { albedo: vec3f, thickness: f32, wetness: f32 }

fn frond_surface(uv: vec2f, variation: f32, moisture: f32) -> FrondSurface {
    let across = abs(2.0 * uv.x - 1.0);
    let vein = 1.0 - smoothstep(0.02, 0.16, across);
    let tip = smoothstep(0.68, 0.98, uv.y);
    let phase = dot(uv, vec2f(4.0, 13.0)) + variation;
    // Fade unresolved beads to their mean coverage as the blade recedes.
    let beads = mix(0.24, smoothstep(0.53, 0.91, cos(6.2831853 * phase)),
                    1.0 - smoothstep(0.18, 0.50, fwidth(phase)));
    let wetness = clamp(moisture, 0.0, 1.0) * max(vein, tip) * beads;
    let weathering = mix(0.45 * variation, variation, across);
    let albedo = {{COLOR}}(uv.y, weathering, moisture);
    let thickness = mix(0.0016, 0.00016, uv.y) + 0.00055 * vein;
    return FrondSurface(albedo, thickness, wetness);
}

fn frond_light(s: FrondSurface, n: vec3f, v: vec3f, l: vec3f, light: vec3f, sky: vec3f) -> vec3f {
    return {{SHADE}}(n, v, l, s.albedo, s.thickness, s.wetness, light, sky);
}
