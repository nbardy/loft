// Engine study fork of ../../camera/gas.wgsl: the bulb's radius and slope follow the shape (engineDelta, SHAPED from the block in gen/view.wgsl).
// Camera study fork of ../../orbital_burn/corona.wgsl: adds eyeChamber, the gas seen by the eye with two knobs.
var<private> coals:array<vec4f,16>;

// Cosine-weighted hemisphere via the projected disk. With weight 1/4
// at the centre and 1/8 on each spoke, r²=2/3 integrates the first two
// radial moments (1/2 and 1/3) exactly. xyz is a local direction, w its weight.
fn exitRay(i:u32)->vec4f {
    if i==6u {return vec4f(0.,0.,1.,.25);}
    let a=f32(i)*1.047197551;
    return vec4f(.816496581*vec2f(cos(a),sin(a)),.577350269,.125);
}

// Convex lathe in mesh.js. Trace the chord to the opposite wall or the
// end plate, whichever comes first. The radial gap is concave along a ray.
fn hvGap(p: vec3f) -> f32 {
    let u = (-p.z-1.354)/.845;
    var w = .433-u*(.075+.264*u);
    if SHAPED { w += engineDelta(-p.z).x; }
    return w-length(p.xy);
}
fn hvChord(p: vec3f,ray: vec3f) -> f32 {
    let cap = select(-2.127,-1.354,ray.z>0.);
    var hi: f32 = min(1.18,abs(cap-p.z)/max(abs(ray.z),1.e-6));
    var lo: f32 = 0.;
    var a = max(0.,hvGap(p));
    var b = hvGap(p+hi*ray);
    if(b>=0.) { return hi; }
    for (var i = 0; i<7; i++) {
        let s = .5*(lo+hi);
        let g = hvGap(p+s*ray);
        if(g>0.) { lo=s; a=g; }
        else { hi=s; b=g; }
    }
    return mix(lo,hi,a/max(a-b,1.e-7));
}

// Four corners of an xy cell at once. The integer lattice follows the
// gas, so the grain stays coherent as the camera orbits or time stops.
fn hvHash(seed: vec4f) -> vec4f {
    var x = fract(seed*.1031);
    x*=x+33.33;
    return fract(x*(x+x));
}
fn hvNoise(p: vec3f) -> f32 {
    var f: vec3f = fract(p);
    f=f*f*(3.-2.*f);
    let cell = dot(floor(p),vec3f(1.,57.,113.))+vec4f(0.,1.,57.,58.);
    let h = mix(hvHash(cell),hvHash(cell+113.),f.z);
    let r = mix(h.xz,h.yw,f.x);
    return mix(r.x,r.y,f.y);
}

fn hotChamber(p: vec3f,view: vec3f,t: f32) -> vec4f {
    let ray = -view;
    let depth = hvChord(p,ray);
    let ds = depth/16.;
    var radiance: vec3f = vec3f(0.);
    var trans: f32 = 1.;
    // Rolling convection cells shear in the direction of the exhaust.
    // Soft extinction keeps dark windows between the rising sheets.
    for (var j = 0; j<16; j++) {
        var q: vec3f = p+ray*((f32(j)+.5)*ds);
        let wall = smoothstep(0.,.062,hvGap(q));
        q.z+=1.75;
        let eddy = sin(q.yzx*17.+vec3f(.56,-.73,.43)*t);
        q+=.043*eddy+.016*sin(39.*q.zxy+eddy.yzx+.95*t);
        q.z+=.065*t;
        let fuel = hvNoise(q*6.1);
        let folds = hvNoise(q.zxy*16.3+eddy*.28);
        let flame = smoothstep(.39,.79,.65*fuel+.35*folds);
        // The narrow luminous reaction front follows the folds. Resolve
        // the short scales only where the mixture can burn.
        var ember: f32 = 0.;
        if(flame>.07){
            let ash = hvNoise(q*61.+1.3*eddy);
            let grain = hvNoise(q.yzx*147.+ash);
            let hot = .42*folds+.36*ash+.22*grain;
            ember=smoothstep(.49,.82,hot)*smoothstep(.07,.48,flame);
        }
        let density = wall*(.077+flame*flame*2.9+3.7*ember);
        let throughput = exp(-ds*density);
        let source = mix(vec3f(.32,.048,.011),vec3f(2.8,.73,.088),flame*folds)
                    +vec3f(7.,2.31,.48)*ember*ember;
        radiance+=trans*(1.-throughput)*source;
        trans*=throughput;
    }

    // Resolve the tiny incandescent kernels analytically at closest
    // approach. Sampling these at the gas step would make them blink out.
    // Estimate foreground absorption from their fraction of the chord.
    for (var i = 0; i<16; i++) {
        let coal = coals[i]; // Hull coordinates and instantaneous glow.
        let delta = coal.xyz-p;
        let s = dot(delta,ray);
        let radial = ray*s-delta;
        let r = .036+.055*coal.w;
        let d2 = dot(radial,radial)/(r*r);
        if(d2>5. || s<=0. || s>=depth || coal.w<=0.) { continue; }
        var q: vec3f = coal.xyz+radial;
        q.z+=1.75;
        let curl = sin(28.*q.yzx+vec3f(.8,.7,-1.)*t);
        q+=.018*curl;
        let cloud = hvNoise(26.*q);
        let grain = hvNoise(76.*q.zxy+.6*curl);
        let fleck = hvNoise(181.*q.yzx);
        let heat = .48*cloud+.32*grain+.2*fleck;
        let plume = exp(-1.6*d2)*smoothstep(.23,.79,heat);
        let flash = exp(-18.*d2)*(.42+heat)+plume*smoothstep(.57,.76,heat);
        let sparks = smoothstep(.76,.94,fleck)*smoothstep(.42,.68,grain)*exp(-.9*d2);
        let weight = coal.w*pow(trans,s/depth)*smoothstep(0.,.017,min(s,depth-s));
        radiance+=weight*(vec3f(4.7,1.39,.23)*plume
                         +vec3f(11.,6.,1.96)*(flash+1.15*sparks));
    }
    return vec4f(radiance,trans);
}

// Camera study: the gas as seen through the glass by the eye, with Lens row
// 12 = (density and glow scale, locality, cluster haze, 0). Locality 1 keeps the gas
// only near the swarm's 16 light clusters, so the space between embers clears.
fn nearCoals(q: vec3f) -> f32 {
    var s: f32 = 0.;
    for (var i = 0; i<16; i++) {
        let d = coals[i].xyz-q;
        s += coals[i].w*exp(-dot(d,d)/.0144);
    }
    return min(1.,s);
}
fn eyeChamber(p: vec3f,view: vec3f,t: f32) -> vec4f {
    let knob = Lens[12];
    let ray = -view;
    let depth = hvChord(p,ray);
    let ds = depth/16.;
    var radiance: vec3f = vec3f(0.);
    var trans: f32 = 1.;
    // Rolling convection cells shear in the direction of the exhaust.
    // Soft extinction keeps dark windows between the rising sheets.
    for (var j = 0; j<16; j++) {
        var q: vec3f = p+ray*((f32(j)+.5)*ds);
        let wall = smoothstep(0.,.062,hvGap(q))*knob.x*mix(1.,nearCoals(q),knob.y);
        q.z+=1.75;
        let eddy = sin(q.yzx*17.+vec3f(.56,-.73,.43)*t);
        q+=.043*eddy+.016*sin(39.*q.zxy+eddy.yzx+.95*t);
        q.z+=.065*t;
        let fuel = hvNoise(q*6.1);
        let folds = hvNoise(q.zxy*16.3+eddy*.28);
        let flame = smoothstep(.39,.79,.65*fuel+.35*folds);
        // The narrow luminous reaction front follows the folds. Resolve
        // the short scales only where the mixture can burn.
        var ember: f32 = 0.;
        if(flame>.07){
            let ash = hvNoise(q*61.+1.3*eddy);
            let grain = hvNoise(q.yzx*147.+ash);
            let hot = .42*folds+.36*ash+.22*grain;
            ember=smoothstep(.49,.82,hot)*smoothstep(.07,.48,flame);
        }
        let density = wall*(.077+flame*flame*2.9+3.7*ember);
        let throughput = exp(-ds*density);
        let source = mix(vec3f(.32,.048,.011),vec3f(2.8,.73,.088),flame*folds)
                    +vec3f(7.,2.31,.48)*ember*ember;
        radiance+=trans*(1.-throughput)*source;
        trans*=throughput;
    }

    // Resolve the tiny incandescent kernels analytically at closest
    // approach. Sampling these at the gas step would make them blink out.
    // Estimate foreground absorption from their fraction of the chord.
    for (var i = 0; i<16; i++) {
        let coal = coals[i]; // Hull coordinates and instantaneous glow.
        let delta = coal.xyz-p;
        let s = dot(delta,ray);
        let radial = ray*s-delta;
        let r = .036+.055*coal.w;
        let d2 = dot(radial,radial)/(r*r);
        if(d2>5. || s<=0. || s>=depth || coal.w<=0.) { continue; }
        var q: vec3f = coal.xyz+radial;
        q.z+=1.75;
        let curl = sin(28.*q.yzx+vec3f(.8,.7,-1.)*t);
        q+=.018*curl;
        let cloud = hvNoise(26.*q);
        let grain = hvNoise(76.*q.zxy+.6*curl);
        let fleck = hvNoise(181.*q.yzx);
        let heat = .48*cloud+.32*grain+.2*fleck;
        let plume = exp(-1.6*d2)*smoothstep(.23,.79,heat);
        let flash = exp(-18.*d2)*(.42+heat)+plume*smoothstep(.57,.76,heat);
        let sparks = smoothstep(.76,.94,fleck)*smoothstep(.42,.68,grain)*exp(-.9*d2);
        let weight = coal.w*pow(trans,s/depth)*smoothstep(0.,.017,min(s,depth-s))*knob.z;
        radiance+=weight*(vec3f(4.7,1.39,.23)*plume
                         +vec3f(11.,6.,1.96)*(flash+1.15*sparks));
    }
    return vec4f(radiance,trans);
}

// Continue the eye ray into a recessed burner. The pod already has a
// .053-unit sleeve ahead of its emitter. The tail mesh ends at the lip.
fn exhaustLight(p: vec3f,view: vec3f,paint: vec3f,pod: bool) -> vec3f {
    let center = select(vec3f(0.,0.,-2.252),vec3f(sign(p.x)*1.214,-.033,-.444),pod);
    let q = (p-center)/(select(.081,.15,pod));
    let axial = max(.001,-view.z);
    let recess = select(.325,.145,pod);
    // Project all luminous mesh layers into the same cavity. This keeps
    // the overlapping fan inserts from printing rings across the flame.
    let back = (recess-q.z)/axial;
    let d = -view.xy;
    let a = dot(d,d);
    let b = dot(q.xy,d);
    let c = max(0.,1.-dot(q.xy,q.xy));
    let wall = (sqrt(b*b+a*c)-b)/max(a,1.e-6);
    let travel = select(min(wall,back),back,a<1.e-6);
    let hit = q.xy+travel*d;
    let r = length(hit);
    let n = hit/max(.001,r);
    let seed = select(0.,4.*sign(p.x),pod);
    let soot = hvNoise(vec3f(hit*3.8,seed+1.7));
    let eddy = hvNoise(vec3f(hit*9.7,soot+seed));
    let load = .66*soot+.34*eddy;
    // A hot throat falls away into a cooler, unevenly heated lining.
    // Keep the deepest reflection on the far wall as the eye moves.
    let rr = r*(1.16-.35*load);
    let hot = exp(-5.8*rr*rr)*(.46+1.12*load);
    let flare = exp(-2.25*rr*rr)*(.35+1.32*load);
    let fire = vec3f(11.,6.8,2.6)*hot*hot+vec3f(4.1,1.12,.108)*flare;
    let lining = smoothstep(.58,.99,r);
    let glint = pow(max(0.,dot(n,d)),5.)*(.45+1.4*eddy);
    let reach = smoothstep(0.,recess,travel*axial);
    let metal = vec3f(.44,.10,.021)*(.36+load)+vec3f(4.8,1.62,.28)*glint;
    // A thin hot gas layer remains visible over the shadowed sidewall.
    let haze = exp(-3.*dot(q.xy,q.xy))*smoothstep(0.,.25,travel);
    let light = fire*(1.-.86*lining)+metal*lining*(.25+.75*reach)
              +vec3f(1.32,.33,.03)*haze;
    return light*(.98+.035*paint.r)*smoothstep(-.08,.16,-view.z)*select(power,1.,pod);
}
