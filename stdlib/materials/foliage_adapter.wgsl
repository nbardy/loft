// Compatibility with existing two-slot foliage fragments and typed callbacks.
alias LeafMaterial = SlabMaterial;
alias LeafSurface = SlabSurface;
alias LeafBsdfSample = SlabSample;
alias loft_type_LeafMaterial = LeafMaterial;
alias loft_type_LeafSurface = LeafSurface;
fn build_leaf_surface(m:LeafMaterial,n:vec3f,a:vec3f,b:vec3f,shell:vec3f,front:bool,
    blade:vec3f,j:f32,v:vec3f)->LeafSurface {
    return thin_slab(m,n,a,b,shell,front,blade,j,v,vec3f(4.2,1.35,6.8));
}
fn eval_leaf_direct_light(s:LeafSurface,v:vec3f,l:vec3f,e:vec3f)->vec3f { return slab_direct(s,v,l,e); }
fn eval_leaf_ibl(s:LeafSurface,front:vec3f,back:vec3f,ao:f32)->vec3f { return slab_ibl(s,front,back,ao); }
fn leaf_bsdf_pdf(s:LeafSurface,v:vec3f,l:vec3f)->f32 { return slab_pdf(s,v,l); }
fn sample_leaf_bsdf(s:LeafSurface,v:vec3f,u:f32,uv:vec2f)->LeafBsdfSample { return sample_slab_bsdf(s,v,u,uv); }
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

// n is the view-facing, perturbed anatomical normal in world space.
fn botanical_slab(m:BotanicalMaps,n:vec3f,front:bool,v:vec3f)->SlabSurface {
    var body=broadleaf_material();
    body.albedo_top=m.albedo;body.albedo_bottom=m.albedo;
    // Chlorophyll-rich lamina transmits a narrow green band, while dry
    // tissue retains the longer wavelengths of the russet pigment.
    let green=smoothstep(-.08,.22,(m.albedo.g-m.albedo.r)/max(m.albedo.g+m.albedo.r,.001));
    body.trans_tint=mix(vec3f(.58,.24,.065),vec3f(.415,.66,.103),green);
    body.translucency=.64;
    body.roughness_top=m.roughness;body.roughness_bottom=m.roughness;
    let axis=select(-n,n,front);
    return thin_slab(body,axis,vec3f(0),vec3f(0),axis,front,vec3f(0,0,m.thickness*.78),0,v,vec3f(4.2,1.35,6.8));
}
