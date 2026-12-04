// The same two solids and camera as the historical Film Studio plate.
struct SpecimenSite { base: f32, rest: vec3f, scale: f32, seed: u32 }
fn specimen_site(p: vec3f,seed: u32,slab: bool) -> SpecimenSite {
    if slab { return SpecimenSite(p.z,p,.32,seed); }
    let sphere = p-vec3f(-.115,.105,-.022);
    let a = length(sphere)-.105;
    let q = p-vec3f(.127,.082,.025);
    let b = vec3f(.96*q.x-.28*q.z,q.y,.28*q.x+.96*q.z);
    let tilted = vec3f(b.x,.975*b.y-.222*b.z,.222*b.y+.975*b.z);
    let block = rounded_block(tilted,vec3f(.077,.065,.064),.017);
    // These separated specimens have disjoint carved neighbourhoods.
    if a<block { return SpecimenSite(a,sphere,.128,seed+471u); }
    return SpecimenSite(block,tilted,.133,seed);
}
fn specimen_distance(p: vec3f,seed: u32,slab: bool,cut_on: bool) -> f32 {
    let s = specimen_site(p,seed,slab);
    if !cut_on || s.base>.0004 { return s.base; }
    return fracture_step(s.base,1.,fracture_cut(s.rest,s.scale,s.seed).height);
}
fn specimen_hit(o: vec3f,d: vec3f,end: f32,seed: u32,slab: bool,cut_on: bool) -> f32 {
    var t = 0.;
    for (var i=0u;i<256u && t<end;i++) {
        let h = specimen_distance(o+t*d,seed,slab,cut_on);
        if h<.000012 { return t; }
        t += h;
    }
    return end;
}
fn specimen_field(p: vec3f,seed: u32,slab: bool) -> f32 {
    let s = specimen_site(p,seed,slab);
    return s.base+fracture_cut(s.rest,s.scale,s.seed).height;
}
fn specimen_ng(p: vec3f,seed: u32,slab: bool) -> vec3f {
    let e = vec2f(.000045,0);
    let g = vec3f(specimen_field(p+e.xyy,seed,slab)-specimen_field(p-e.xyy,seed,slab),
                  specimen_field(p+e.yxy,seed,slab)-specimen_field(p-e.yxy,seed,slab),
                  specimen_field(p+e.yyx,seed,slab)-specimen_field(p-e.yyx,seed,slab));
    return normalize(g);
}
fn specimen_visible(p: vec3f,n: vec3f,l: vec3f,seed: u32,slab: bool) -> bool {
    return dot(n,l)>0. && specimen_hit(p+.00010*n,l,.70,seed,slab,true)>=.70;
}
fn block_rotation() -> mat3x3f {
    return mat3x3f(vec3f(.96,-.222*.28,.975*.28),vec3f(0,.975,.222),
                   vec3f(-.28,-.222*.96,.975*.96));
}
fn carved_sample(px: vec2f,cam: vec4f,ctl: vec4f,channel: u32) -> vec3f {
    let seed = u32(ctl.x);
    let size = vec2f(frame.size.xy);
    let uv = (px-.5*size)*vec2f(1,-1)/size.x;
    let slab = cam.y==0.;
    let v = normalize(select(vec3f(.16,.44,1),vec3f(.13,-.14,1),slab));
    let right = normalize(cross(vec3f(0,1,0),v));
    let up = cross(v,right);
    let span = select(.56,.001*cam.x,slab);
    var slab_center = vec3f(.027,.019,0);
    if slab && {{LOCKED}}()>.5 {
        // The rest-space root has t=0, c=0 at z=0. Pin the optical axis
        // to its actual recessed hit, which stays fixed throughout the dolly.
        let bits = continuum_hash(seed);
        let a = 1.95*(f32(bits&1023u)/1023.-.5);
        let phi = 6.28318*f32((bits>>10u)&1023u)/1023.;
        let along = vec2f(cos(a),sin(a));
        let xy = .32*sin(phi)*(-.32*along+.313*vec2f(-along.y,along.x));
        let start = vec3f(xy,.12);
        slab_center = start-vec3f(0,0,specimen_hit(start,vec3f(0,0,-1),.4,seed,true,true));
    }
    let gate = span*(right*uv.x+up*uv.y);
    // At metre-wide fields the oblique film plane can cross the slab.
    // Slide each origin along its own optical ray to keep it in air.
    let retreat = select(.85,max(.85,(.12-slab_center.z-gate.z)/v.z),slab);
    let origin = select(vec3f(0,.104,0),slab_center,slab)+v*retreat+gate;
    var o = origin;
    var dir = -v;
    var throughput = 1.;
    var light = vec3f(0);
    var cone = .5*span/size.x;
    for (var bounce=0u;bounce<3u;bounce++) {
        var end = select(2.,8.,slab);
        var floor_hit = false;
        if !slab && dir.y < -.00001 {
            let floor_t = -o.y/dir.y;
            if floor_t>0. && floor_t<end { end = floor_t; floor_hit = true; }
        }
        let t = specimen_hit(o,dir,end,seed,slab,true);
        if t>=end {
            if bounce==0u && channel==8u {
                return vec3f(f32(specimen_hit(o,dir,end,seed,slab,false)<end));
            }
            if channel>0u { return vec3f(0); }
            if bounce==0u && floor_hit {
                let floor_p = o+t*dir;
                let key = normalize(vec3f(-.56,1.,.63));
                var shadow = 1.;
                for (var j=1u;j<=10u;j++) {
                    let dist = .006*f32(j*j);
                    shadow = min(shadow,saturate(3.5*specimen_distance(floor_p+dist*key,seed,slab,true)/dist));
                }
                return background(uv)*(.48+.52*shadow)*(.62+.38*smoothstep(0.,.098,bodies(floor_p,1.)));
            }
            return light+throughput*select(studio_light(dir,.12,cam.z>.5,false),background(uv),floor_hit);
        }
        let p = o+t*dir;
        let site = specimen_site(p,seed,slab);
        let n = specimen_ng(p,seed,slab);
        let depth = max(0.,-site.base);
        var basis = mat3x3f(vec3f(1,0,0),vec3f(0,1,0),vec3f(0,0,1));
        if !slab && site.seed==seed { basis = block_rotation(); }
        let fp = continuum_fp_from_cone(cone,basis*n,-(basis*dir));
        let s = {{SPECIMEN_SURFACE}}(site.rest,basis*n,basis*vec3f(0,-1,0),fp,ctl,site.seed,site.scale,depth);
        let ns = normalize(transpose(basis)*s.normal);
        let key = normalize(select(vec3f(-.55,.76,.67),vec3f(-.92,.29,.17),cam.z>.5));
        let visible = specimen_visible(p,n,key,seed,slab);
        if channel>0u {
            switch channel {
                case 1u: { return vec3f(depth/.096); }
                case 2u: { return .5+.5*n; }
                case 3u: {
                    var cause = vec3f(0.);
                    if depth>.00025 { cause[fracture_cut(site.rest,site.scale,site.seed).cause] = 1.; }
                    return cause;
                }
                case 4u: { return vec3f(f32(visible)); }
                case 5u: { return vec3f(1); }
                case 6u: { return s.albedo; }
                case 7u: { return vec3f(s.roughness); }
                case 8u: { return vec3f(0); }
                default: {
                    // Lit-facing receiver whose ray re-enters this specimen.
                    let l = normalize(vec3f(-.91,.23,.35));
                    let st = specimen_hit(p+.00010*n,l,.12,seed,slab,true);
                    if st>=.12 || dot(n,l)<=0. || depth<.00025 { return vec3f(0); }
                    return vec3f(f32(specimen_site(p+.00010*n+l*st,seed,slab).seed==site.seed));
                }
            }
        }
        let refl = reflect(dir,ns);
        let f = s.f0+(1.-s.f0)*pow(1.-saturate(dot(ns,-dir)),5.);
        light += throughput*(1.-f)*s.albedo*(.62+1.9*max(dot(ns,key),0.)*f32(visible));
        throughput *= f;
        o = p+.00010*n;
        let next = specimen_hit(o,refl,select(1.,8.,slab),seed,slab,true);
        if next>=select(1.,8.,slab) {
            var lamps = studio_light(refl,s.roughness,cam.z>.5,false);
            if !slab && cam.z==0. && refl.z>.04 {
                let dist = (.40-p.z)/refl.z;
                let pos = abs((p+dist*refl).xy-vec2f(.329,.117));
                let pen = .004+dist*s.roughness*s.roughness*1.7;
                let mask = 1.-smoothstep(vec2f(.044,.070)-pen,vec2f(.044,.070)+pen,pos);
                lamps += vec3f(10.,10.4,10.7)*mask.x*mask.y;
            }
            return light+throughput*lamps;
        }
        dir = refl;
        cone = continuum_advance_cone(cone,next,0.,s.roughness);
    }
    return light;
}
fn carved_photo(px: vec2f,cam: vec4f,ctl: vec4f) -> vec4f {
    let taps = array(vec2f(-.375,-.125),vec2f(.125,-.375),vec2f(-.125,.375),vec2f(.375,.125));
    var sum = vec3f(0);
    let channel = u32(round({{VOLUME_CONTROLS}}().y));
    for (var i=0u;i<4u;i++) { sum += .25*carved_sample(px+taps[i],cam,ctl,channel); }
    if {{AUDIT}}()>.5 {
        let bad = any((bitcast<vec3u>(sum)&vec3u(0x7f800000u))==vec3u(0x7f800000u));
        return vec4f(select(vec3f(0),vec3f(1,0,1),bad),1);
    }
    if channel==0u { sum = display(sum); }
    return vec4f(sum,1);
}
