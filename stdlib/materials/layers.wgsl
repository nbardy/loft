// Shared linear-RGB optics. No frame uniforms, textures, RNG state or derivatives.
// All vectors share a space. V and L point away from the sheet. The surface is
// prepared for one outgoing direction (camera or previous path vertex).
const LEAF_F0 = 0.038;
const LEAF_INV_PI = 0.31830988618;
const LEAF_COAT_ROUGHNESS = 0.12;

struct SlabMaterial {
    albedo_top: vec3f, albedo_bottom: vec3f, trans_tint: vec3f,
    roughness_top: f32, roughness_bottom: f32, coat_weight_top: f32,
    translucency: f32, normal_blend: f32,
}
struct SlabSurface {
    n_geom: vec3f, n_macro: vec3f, rho_d: vec3f, tau_d: vec3f,
    roughness: f32, coat_weight: f32, blade_thinness: f32, n_dot_v: f32,
}
// Loft callback signatures use the same records as native WGSL callers.
alias loft_type_SlabMaterial = SlabMaterial;
alias loft_type_SlabSurface = SlabSurface;

// n_raw is the anatomical top normal. The other two axes point along
// increasing blade u/v, including on a mirrored UV island. A thickness map
// can supply blade.z and a normal map can replace the two procedural slopes.
fn thin_slab(mat: SlabMaterial, n_raw: vec3f, across: vec3f, along: vec3f,
    n_proxy_shell: vec3f, front_facing: bool, blade: vec3f, instance_jitter: f32, V: vec3f, extinction_mm: vec3f) -> SlabSurface {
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
    let tint = saturate(mat.trans_tint)*exp(-max(extinction_mm,vec3f(0))*mm);
    let tau = min(tint*t_mask,vec3f(1)-rho);
    let rough = clamp(select(mat.roughness_bottom,mat.roughness_top,front_facing)+0.06*jitter,0.08,0.98);
    return SlabSurface(n,macro_n,rho,tau,rough,select(0.05,saturate(mat.coat_weight_top),front_facing),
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

fn slab_direct(s: SlabSurface, V: vec3f, L: vec3f, light_radiance: vec3f) -> vec3f {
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
fn slab_ibl(s: SlabSurface, sky_front: vec3f, sky_back: vec3f, ao: f32) -> vec3f {
    let budget = leaf_body_budget(leaf_fresnel(s.n_dot_v),s.coat_weight);
    return budget*(sky_front*s.rho_d*multi_bounce_ao(ao,s.rho_d)+sky_back*s.tau_d)
        + (1.0-budget)*sky_front;
}

struct SlabSample { wi: vec3f, throughput_mul: vec3f, pdf: f32, is_transmission: bool }
alias loft_type_SlabSample = SlabSample;

fn leaf_basis(n: vec3f) -> mat3x3f {
    let up = select(vec3f(0,0,1),vec3f(0,1,0),abs(n.z)>0.9);
    let t = normalize(cross(up,n));
    return mat3x3f(t,cross(n,t),n);
}

// Heitz's isotropic GGX visible-normal sampler in the local tangent frame.
fn leaf_sample_vndf(v: vec3f, rough: f32, u: vec2f) -> vec3f {
    return leaf_sample_axes(v,vec2f(rough*rough),u);
}

fn leaf_sample_axes(v: vec3f, alpha: vec2f, u: vec2f) -> vec3f {
    let vh = normalize(vec3f(alpha*v.xy,v.z));
    let len2 = dot(vh.xy,vh.xy);
    let t1 = select(vec3f(1,0,0),vec3f(-vh.y,vh.x,0)/sqrt(max(len2,1e-20)),len2>0.0);
    let p = sqrt(u.x)*vec2f(cos(6.2831853*u.y),sin(6.2831853*u.y));
    let py = mix(sqrt(max(0.0,1.0-p.x*p.x)),p.y,0.5*(1.0+vh.z));
    let h = t1*p.x+cross(vh,t1)*py+vh*sqrt(max(0.0,1.0-p.x*p.x-py*py));
    return normalize(vec3f(alpha*h.xy,max(h.z,0.0)));
}

fn leaf_probabilities(s: SlabSurface, nv: f32) -> vec4f {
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

fn slab_pdf(s: SlabSurface, wo: vec3f, wi: vec3f) -> f32 {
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
fn sample_slab_bsdf(s: SlabSurface, wo: vec3f, u_lobe: f32, u_dir: vec2f) -> SlabSample {
    let basis = leaf_basis(s.n_geom);
    let v = transpose(basis)*wo;
    if v.z <= 0.0 { return SlabSample(s.n_geom,vec3f(0),0.0,false); }
    let p = leaf_probabilities(s,v.z);
    var wi: vec3f;
    if u_lobe < p.x+p.y {
        let rough = select(s.roughness,LEAF_COAT_ROUGHNESS,u_lobe>=p.x);
        wi = basis*reflect(-v,leaf_sample_vndf(v,rough,u_dir));
        if dot(wi,s.n_geom)<=0.0 { return SlabSample(wi,vec3f(0),0.0,false); }
    } else {
        let z = sqrt(1.0-u_dir.x);
        let xy = sqrt(u_dir.x)*vec2f(cos(6.2831853*u_dir.y),sin(6.2831853*u_dir.y));
        wi = basis*vec3f(xy,select(z,-z,p.w>0.0 && 1.0-u_lobe<=p.w));
    }
    let pdf = slab_pdf(s,wo,wi);
    return SlabSample(wi,slab_direct(s,wo,wi,vec3f(1))/max(pdf,1e-30),pdf,dot(wi,s.n_geom)<0.0);
}


// Integrated external/internal Fresnel reflectances of a water/air interface.
// Remove the lost cell-wall scatter only from the porous fraction of the body.
fn wet_porosity(albedo:vec3f,porosity:f32,pore_water:f32)->vec3f {
    let a=saturate(albedo);
    let matched=a*(1.0-saturate(porosity)*(0.040-0.0036)/max(a+0.04,vec3f(0.04)));
    let re=0.066; let ri=1.0-(1.0-re)/(1.333*1.333);
    return mix(a, re+(1.0-re)*(1.0-ri)*matched/(1.0-ri*matched),saturate(pore_water)*saturate(porosity));
}
fn toksvig_roughness(rough:f32,n_var:f32)->f32 {
    return clamp(sqrt(rough*rough+max(n_var,0.0)),0.055,1.0);
}
// x multiplies the body; y is the uncoloured GGX BRDF times incident cosine.
fn dielectric_film(n:vec3f,v:vec3f,l:vec3f,rough:f32,f0:f32,weight:f32)->vec2f {
    let h=(v+l)/max(length(v+l),1e-7);
    let f=saturate(weight)*(f0+(1.0-f0)*pow(1.0-saturate(dot(v,h)),5.0));
    let nv=saturate(dot(n,v)); let nl=saturate(dot(n,l));
    return vec2f(1.0-f,select(0.0,f*leaf_ggx(saturate(dot(n,h)),max(nv,0.001),nl,clamp(rough,0.055,1.0)).x,nl>0 && nv>0));
}
// Finite Kubelka–Munk layer on a black backing. thickness in metres.
fn porous_velvet(albedo:vec3f,index_match:f32,thickness:f32,fuzz:f32,n:vec3f,v:vec3f,l:vec3f)->vec3f {
    let r=clamp(albedo,vec3f(0.001),vec3f(0.98));
    let ks=(1-r)*(1-r)/(2*r);
    let scattering=mix(1.0,0.0036/0.040,saturate(index_match));
    let a=1+ks/scattering; let b=sqrt(a*a-1);
    let e=exp(-2*b*scattering*max(0.0,thickness)*340);
    let km=(1-e)/(a+b-(a-b)*e);
    let nv=saturate(dot(n,v)); let nl=saturate(dot(n,l));
    let h=(v+l)/max(length(v+l),1e-6); let nh=saturate(dot(n,h));
    let charlie=4.0*pow(max(0.0,1.0-nh*nh),1.0)*0.159155;
    let depth=exp(-12*max(0.0,thickness)*(1-nv));
    return km*depth*(1+fuzz*charlie*nl/max(4*(nl+nv-nl*nv),0.02));
}
// Area weights ordered substrate, stain, colonist. Sum is one.
fn strata_stack(slope:f32,cavity:f32,curvature:f32,wetness:f32,scour:f32,age:f32)->vec3f {
    let cover=saturate(age)*(1-saturate(scour))*saturate(wetness+0.36*cavity)*saturate(1.15-slope-0.12*curvature);
    let stain=(1-cover)*saturate(wetness*(0.14+0.62*cavity)*age);
    return vec3f(1-cover-stain,stain,cover);
}

// Unit-integral lobes share the same body budget as the slab. Transmission and
// reflection coefficients sum to at most one before directional attenuation.
fn lateral_slab(s:SlabSurface,v:vec3f,l:vec3f,t:f32)->vec3f {
    let thin=1-clamp(t,0,1);let mu=dot(s.n_geom,l);
    let extent=.65*thin;
    let pigment=mix(vec3f(1),exp(-vec3f(4.2,1.35,6.8)*t),1-smoothstep(-.06,.20,mu));
    let g=.72;let phase=(1-g*g)/(12.56637*pow(1+g*g-2*g*dot(-l,v),1.5));
    let rim=.55*thin*pow(1-s.n_dot_v,2);
    let body=leaf_body_budget(leaf_fresnel(s.n_dot_v),s.coat_weight);
    let spread=body*pigment*(s.rho_d*leaf_wrap(mu,extent)+s.tau_d*mix(leaf_wrap(-mu,extent),phase,rim));
    return mix(slab_direct(s,v,l,vec3f(1)),spread,.42*thin);
}
fn sample_lateral_slab(s:SlabSurface,v:vec3f,t:f32,u:f32,xi:vec2f)->SlabSample {
    var sample=sample_slab_bsdf(s,v,u,xi);
    if sample.pdf>0 {sample.throughput_mul=lateral_slab(s,v,sample.wi,t)/sample.pdf;}
    return sample;
}
