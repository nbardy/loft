// Include value3.wgsl. Keeping sites in the middle half of each cell gives
// a covering radius R = 0.75 sqrt(2). A 3x3 search always finds the owner.
fn noise_site(cell: vec2i) -> vec2f {
    return 0.25+0.5*vec2f(lattice(vec3i(cell,32)),lattice(vec3i(cell,113)));
}
fn voronoi_edge(p: vec2f) -> f32 {
    let base = vec2i(floor(p));
    let t = fract(p);
    var best = 3.0;
    var owner = vec2i(0);
    var a = vec2f(0);
    for (var y=-1; y<=1; y++) {
        for (var x=-1; x<=1; x++) {
            let ij = vec2i(x,y);
            let v = vec2f(ij)+noise_site(base+ij)-t;
            if dot(v,v)<best { best=dot(v,v); owner=ij; a=v; }
        }
    }
    // A nearest face is <= R away (the cell lies in the owner's R-ball).
    // Sites beyond 3R cannot improve it. Outside this window all sites are
    // >= 3.25 away, which exceeds 3R even at a query-cell corner.
    var edge = 1.061;
    for (var y=-3; y<=3; y++) {
        for (var x=-3; x<=3; x++) {
            let ij = vec2i(x,y);
            if all(ij==owner) { continue; }
            let v = vec2f(ij)+noise_site(base+ij)-t;
            edge = min(edge,0.5*dot(v+a,normalize(v-a)));
        }
    }
    return max(0.0,edge);
}
// Soft Euclidean F1 (log-sum-exp), sharpness > 0. A C2 support taper
// gives a continuous neighborhood as the 5x5 window changes at cell faces.
fn voronoi_smooth(p: vec2f, sharpness: f32) -> f32 {
    let base = vec2i(floor(p));
    let t = fract(p);
    var nearest = 3.0;
    var sum = 0.0;
    for (var y=-2; y<=2; y++) {
        for (var x=-2; x<=2; x++) {
            let ij = vec2i(x,y);
            let d = length(vec2f(ij)+noise_site(base+ij)-t);
            let m = min(nearest,d);
            let support = 1.0-noise_fade_support(d);
            sum = sum*exp(sharpness*(m-nearest))+support*exp(sharpness*(m-d));
            nearest = m;
        }
    }
    return nearest-log(sum)/sharpness;
}
fn noise_fade_support(distance: f32) -> f32 {
    let t = clamp((distance-1.5)*2.0,0.0,1.0);
    return t*t*t*(10.0+t*(6.0*t-15.0));
}
// u = jitter, v = softness, both [0,1]. Returns a normalized scalar site
// attribute. Distinct hashes separate position from the carried attribute.
fn voronoise(p: vec2f, u: f32, v: f32) -> f32 {
    let base = vec2i(floor(p));
    let t = fract(p);
    let exponent = 1.0+63.0*pow(1.0-v,4.0);
    var sum = 0.0;
    var mass = 0.0;
    // Scale weights by the largest base before exponentiation. This keeps
    // the sharp corner (u=0,v=0) well conditioned on GPU float hardware.
    var peak = 0.0;
    for (var y=-2; y<=2; y++) {
        for (var x=-2; x<=2; x++) {
            let ij = vec2i(x,y);
            let cell = base+ij;
            let jitter = vec2f(lattice(vec3i(cell,32)),lattice(vec3i(cell,113)));
            let d = length(vec2f(ij)-t+u*jitter);
            let kernel = 1.0-smoothstep(0.0,1.41421356,d);
            if kernel>0.0 {
                let new_peak = max(peak,kernel);
                let scale = pow(peak/new_peak,exponent);
                let w = pow(kernel/new_peak,exponent);
                sum = sum*scale+w*lattice(vec3i(cell,211));
                mass = mass*scale+w;
                peak = new_peak;
            }
        }
    }
    return sum/mass;
}
