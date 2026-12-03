// Deliot & Belcour (HPG 2023), Eqs. 2–6, 10 and 13–18. Spatial trials
// are partitioned among grids; interpolating whole LOD counts loses variance.
const GLINT_PI = 3.14159265359;
const GLINT_TAU = 6.28318530718;

struct GlintParams {
    roughness: f32,
    glint_log_density: f32,
    glint_roughness: f32,
    f0: vec3f,
}
alias loft_type_GlintParams = GlintParams;

fn glint_defaults() -> GlintParams {
    return GlintParams(0.55,19.0,0.075,vec3f(0.64,0.76,0.83));
}

fn glint_hash(k: u32) -> u32 {
    var h = (k^(k>>16u))*0x7feb352du;
    h = (h^(h>>15u))*0x846ca68bu;
    return h^(h>>16u);
}

fn glint_uniform(seed: u32) -> f32 {
    return (f32(glint_hash(seed)>>9u)+0.5)/8388608.0;
}

fn glint_count(n: f32, p: f32, seed: u32) -> f32 {
    if n <= 0.0 || p <= 0.0 { return 0.0; }
    if n > 1.0 && p >= 1.0 { return n; }
    // For a share below one facet, presence and alignment are two trials.
    // Their joint probability is n*p, including when all facets align.
    var hit = n*p;
    if n > 1.0 {
        // Series near zero keeps the probability of rare events representable.
        let log_failure = select(log(1.0-p),-p*(1.0+p*(0.5+p/3.0)),p<0.001);
        let x = n*log_failure;
        hit = select(1.0-exp(x),-x*(1.0+x*(0.5+x/6.0)),x> -0.001);
    }
    let u = glint_uniform(seed);
    // Soften the quantile edge symmetrically to avoid a binary jump when
    // an LOD share tends to zero. Its integral over uniform u remains hit.
    let band = 0.08*min(hit,1.0-hit);
    let gate = saturate(0.5+(hit-u)/max(2.0*band,1e-12));
    if gate <= 0.0 || n <= 1.0 { return gate; }
    let mean = (n-1.0)*p;
    let normal = sqrt(-2.0*log(glint_uniform(seed^0x68bc21ebu)))
                 * cos(GLINT_TAU*glint_uniform(seed^0x02e5be93u));
    let count = clamp(1.0+mean+normal*sqrt(mean*(1.0-p)),1.0,n);
    return gate*count;
}

fn glint_slope_count(n: f32, p: f32, seed: u32, slope: vec2f) -> f32 {
    let cell = vec2i(floor(slope));
    let f = fract(slope);
    var count = 0.0;
    for (var k = 0u; k < 4u; k++) {
        let corner = vec2i(i32(k&1u),i32(k>>1u));
        let c = bitcast<vec2u>(cell+corner);
        let w = mix(1.0-f,f,vec2f(corner));
        let key = seed^glint_hash(c.x*0x9e3779b9u)^glint_hash(c.y*0x85ebca6bu);
        count += w.x*w.y*glint_count(n,p,key);
    }
    return count;
}

fn glint_grid(uv: vec2f, n: f32, p: f32, slope: vec2f,
              level: f32, ratio_level: f32, orientation: f32, bins: f32) -> f32 {
    if n <= 0.0 { return 0.0; }
    let angle = GLINT_PI*orientation/bins;
    let axis = vec2f(cos(angle),sin(angle));
    let scale = exp2(0.5*vec2f(level+ratio_level,level-ratio_level));
    let xy = vec2f(dot(uv,axis),dot(uv,vec2f(-axis.y,axis.x)))/scale;
    // Triangular spatial lattice. Shared vertices keep cell edges continuous.
    let grid = vec2f(xy.x-xy.y*0.577350269,xy.y*1.154700538);
    let cell = vec2i(floor(grid));
    let f = fract(grid);
    let upper = f.x+f.y>1.0;
    let base = select(vec2i(0),vec2i(1),upper);
    let w = select(f,1.0-f,upper);
    let vertices = array<vec2i,3>(cell+base,cell+vec2i(1,0),cell+vec2i(0,1));
    let weights = select(vec3f(1.0-w.x-w.y,w.x,w.y),vec3f(1.0-w.x-w.y,w.y,w.x),upper);
    let grid_seed = glint_hash(bitcast<u32>(i32(level))*0x27d4eb2du
                ^ u32(ratio_level)*0x165667b1u ^ u32(orientation)*0x9e3779b9u);
    var count = 0.0;
    for (var k = 0u; k < 3u; k++) {
        let c = bitcast<vec2u>(vertices[k]);
        let seed = grid_seed^glint_hash(c.x*0xd1b54a35u)^glint_hash(c.y*0x94d049bbu);
        count += weights[k]*glint_slope_count(n,p,seed,slope);
    }
    return count;
}

fn glint_distribution(h: vec3f, uv: vec2f, dx: vec2f, dy: vec2f,
                      alpha: f32, density: f32, micro_roughness: f32) -> vec2f {
    let shape = dot(h.xy,h.xy)/(alpha*alpha)+h.z*h.z;
    let relative_d = 1.0/(shape*shape);
    let peak = 1.0/(GLINT_PI*alpha*alpha);
    let d = peak*relative_d;
    let area = max(abs(dx.x*dy.y-dx.y*dy.x),exp2(-40.0));
    let n = max(1.0,area*density);
    let reflectivity = micro_roughness*micro_roughness;
    let fade = smoothstep(12.0,64.0,n*reflectivity);
    if fade >= 1.0 { return vec2f(d,fade); }

    // Eigenvalues of J*J^T, with the minor axis recovered via the
    // determinant. This remains stable when the footprint is very thin.
    let xx = dot(vec2f(dx.x,dy.x),vec2f(dx.x,dy.x));
    let yy = dot(vec2f(dx.y,dy.y),vec2f(dx.y,dy.y));
    let xy = dx.x*dx.y+dy.x*dy.y;
    let major2 = 0.5*(xx+yy+length(vec2f(xx-yy,2.0*xy)));
    let anisotropy = clamp(log2(max(major2/area,1.0)),0.0,6.0);
    let phi = 0.5*atan2(2.0*xy,select(xx-yy,1.0,xx==yy && xy==0.0));
    let orientation = fract(phi/GLINT_PI);
    let log_area = log2(area);
    let level = floor(log_area);
    let a = area/exp2(level)-1.0; // interpolate area in linear units per Eq. 10
    let r = fract(anisotropy);
    let slope = h.xy/(max(h.z,0.002)*micro_roughness);
    let p = reflectivity*relative_d;
    var count = 0.0;
    for (var s = 0u; s < 2u; s++) {
        let spatial = select(1.0-a,a,s==1u);
        for (var j = 0u; j < 2u; j++) {
            let ratio_level = floor(anisotropy)+f32(j);
            let trials = n*spatial*select(1.0-r,r,j==1u);
            if trials <= 0.0 { continue; }
            // At r=1 all orientations collapse onto the same isotropic grid.
            let bins = exp2(ratio_level);
            let angle_index = orientation*bins;
            let angle_cell = floor(angle_index);
            let blend = fract(angle_index);
            if ratio_level == 0.0 {
                count += glint_grid(uv,trials,p,slope,level+f32(s),ratio_level,0.0,1.0);
            } else {
                let next = (angle_cell+1.0)%bins;
                count += glint_grid(uv,trials*(1.0-blend),p,slope,level+f32(s),ratio_level,angle_cell,bins);
                count += glint_grid(uv,trials*blend,p,slope,level+f32(s),ratio_level,next,bins);
            }
        }
    }
    return vec2f(mix(peak*count/(n*reflectivity),d,fade),fade);
}

fn glint_smith(w: vec3f, alpha: f32) -> f32 {
    return length(vec3f(alpha*w.xy,w.z));
}

// White single-scatter directional albedo. Integrate the same Smith GGX
// used below with the Dupuy–Benyoub visible-normal spherical-cap proposal.
fn glint_directional_albedo(v: vec3f, alpha: f32, gv: f32) -> f32 {
    let stretched = normalize(vec3f(alpha*v.xy,v.z));
    var sum = 0.0;
    for (var i = 0u; i < 64u; i++) {
        let phi = GLINT_TAU*fract((f32(i)+0.5)*0.618033989);
        let u = (f32(i)+0.5)/64.0;
        let z = 1.0-u*(1.0+stretched.z);
        let cap = vec3f(vec2f(cos(phi),sin(phi))*sqrt(max(0.0,1.0-z*z)),z)+stretched;
        let h = normalize(vec3f(alpha*cap.xy,max(cap.z,1e-8)));
        let l = reflect(-v,h);
        if l.z > 0.0 {
            sum += l.z*(v.z+gv)/(l.z*gv+v.z*glint_smith(l,alpha));
        }
    }
    return sum/64.0;
}

fn eval_glint_ggx(wo: vec3f, wi: vec3f, uv: vec2f, duv_dx: vec2f, duv_dy: vec2f,
                  roughness: f32, glint_log_density: f32, glint_roughness: f32, f0: vec3f) -> vec3f {
    if min(wo.z,wi.z) <= 0.0 { return vec3f(0.0); }
    let h = normalize(wo+wi);
    let r = saturate(roughness);
    let alpha = max(0.001,r*r);
    let density = exp2(clamp(glint_log_density,-20.0,48.0));
    let micro = clamp(glint_roughness,0.004,1.0);
    let d = glint_distribution(h,uv,duv_dx,duv_dy,alpha,density,micro);
    let gv = glint_smith(wo,alpha);
    let visibility = 0.5/(gv*wi.z+glint_smith(wi,alpha)*wo.z);
    let f = mix(saturate(f0),vec3f(1.0),pow(saturate(1.0-dot(wo,h)),5.0));
    var energy = vec3f(1.0);
    if d.y > 0.0 {
        // Filament/Turquin compensation enters with the continuous fallback.
        let e = glint_directional_albedo(vec3f(length(wo.xy),0,wo.z),alpha,gv);
        energy += d.y*saturate(f0)*(1.0/max(e,1e-5)-1.0);
    }
    return f*(visibility*d.x)*energy;
}

fn glint_eval(p: GlintParams, wo: vec3f, wi: vec3f, uv: vec2f, footprint_m: f32) -> vec3f {
    let width = abs(footprint_m);
    return eval_glint_ggx(wo,wi,uv,vec2f(width,0),vec2f(0,width),
                          p.roughness,p.glint_log_density,p.glint_roughness,p.f0);
}
