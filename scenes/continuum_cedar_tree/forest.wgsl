const FOREST_SUN = vec3f(.815,.351,.461);

fn forest_sky(d: vec3f) -> vec3f {
    let open = smoothstep(-.24,.88,d.y);
    return mix(vec3f(.077,.104,.092),vec3f(.78,1.00,1.13),open);
}

fn canopy_gap(p: vec3f) -> f32 {
    // Project onto a canopy plane so the same openings light the duff,
    // the branch and its collar. The transition is the sun's penumbra.
    let q = p.xz+(6.8-p.y)*(FOREST_SUN.xz/FOREST_SUN.y);
    let gaps = wood_noise(q*.72+vec2f(8.1,3.5))+.40*wood_noise(q*1.8+4.);
    // The broad opening tapers across the left-hand bark. Fine
    // penumbrae inside the opening give the dapple its local variation.
    let clearing = smoothstep(-.54,.76,p.x+.18*p.y+.27*p.z);
    return mix(.07,1.,clearing*(.46+.54*smoothstep(-.46,.29,gaps)));
}

fn forest_air(c: vec3f,o: vec3f,d: vec3f,t: f32) -> vec3f {
    // Integrate a shallow exponential ground mist over the camera segment.
    let y0 = max(0.,o.y);
    let y1 = max(0.,o.y+d.y*t);
    let dy = y1-y0;
    let avg = select(exp(-.47*(y0+y1)*.5),
        (exp(-.47*y0)-exp(-.47*y1))/(.47*select(dy,1.,abs(dy)<.01)),abs(dy)>=.01);
    let tr = exp(-t*(.015+.068*avg+.037*smoothstep(4.4,19.,t)));
    let forward = pow(max(0.,dot(d,normalize(vec3f(.51,.04,-1.)))),6.);
    let haze = vec3f(.111,.204,.229)+forward*vec3f(.085,.064,.031);
    return mix(haze,c,tr);
}

fn forest_floor(p: vec3f,ng: vec3f,fp: MaterialFootprint) -> CedarSurface {
    let s = duff(p,ng,fp);
    let bump = vec3f(wood_noise(p.xz*18.7),0,wood_noise(p.xz*21.9+7.));
    let detail = .22*(1.-smoothstep(.012,.044,fp.width_m));
    let carpet = smoothstep(-.62,.39,wood_noise(p.xz*1.14+8.));
    let litter = mix(vec3f(.071,.051,.032),vec3f(.105,.133,.066),carpet);
    return CedarSurface(mix(s.color,litter,.38),normalize(ng+bump*detail),.94);
}

struct ForestSet { t: f32, rgb: vec3f }

fn forest_stems(o: vec3f,d: vec3f,limit: f32) -> ForestSet {
    var hit = ForestSet(limit,vec3f(0));
    let horizontal = dot(d.xz,d.xz);
    if d.z>=-.0001 || horizontal<.0001 { return hit; }
    // Slightly leaning finite cylinders form a dark near stand and two
    // receding stands. A ray only checks the stems near its row crossing.
    for (var row=0;row<4;row++) {
        let z = -4.3-f32(row)*4.45;
        let spacing = 2.57+f32(row)*.74;
        let drift = f32(row)*1.12-.91;
        let plane_x = (o.x+d.x*(z-o.z)/d.z-drift)/spacing;
        let lane = i32(floor(plane_x+.5));
        for (var j=-2;j<=2;j++) {
            let key = hash_u(bitcast<u32>(lane+j)*104729u+u32(row)*19227u+913u);
            let r = unpack4x8unorm(key);
            let center = vec2f((f32(lane+j)+.68*(r.x-.5))*spacing+drift,z+2.9*(r.y-.5));
            let lean = vec2f(.10*(r.z-.5),.08*(r.x-.5));
            let q = o.xz-center-lean*o.y;
            let ray = d.xz-lean*d.y;
            let a = dot(ray,ray);
            let b = dot(q,ray);
            let trunk = .13+.47*r.w;
            // Let the foot ease out below the lowest live branches. A
            // second intersection uses the radius at the first crossing.
            let radius = trunk+.19;
            let det = b*b-a*(dot(q,q)-radius*radius);
            if det<=0. { continue; }
            let y = o.y+d.y*(-b-sqrt(det))/a;
            let flare = .19*(1.-smoothstep(-.02,.88,y));
            let taper = .041*smoothstep(.9,14.,y);
            let live_radius = trunk+flare-taper;
            let front = b*b-a*(dot(q,q)-live_radius*live_radius);
            if front<=0. { continue; }
            let t = (-b-sqrt(front))/a;
            let p = o+t*d;
            if t<=0. || t>=hit.t || p.y<-.02 || p.y>15.+18.*r.z { continue; }
            let n = normalize(p.xz-center-lean*p.y);
            let u = atan2(n.y,n.x);
            let grain = sin(u*17.+1.8*sin(2.5*p.y)+.65*sin(7.*p.y));
            let ridges = wood_noise(vec2f(u*8.+.94*sin(2.*p.y),1.8*p.y));
            let flank = .19+.50*saturate(dot(n,FOREST_SUN.xz));
            let splash = wood_noise(p.xz*1.34+p.y*vec2f(.49,.94));
            let tint = mix(vec3f(.036,.052,.043),vec3f(.102,.072,.050),r.x);
            hit = ForestSet(t,tint*flank*(.92+.14*grain+.28*ridges+.43*splash));
        }
    }
    return hit;
}

const FERN_ROOTS = array(vec4f(-1.74,.0,1.05,.75),vec4f(1.50,.0,.86,.85),
    vec4f(2.03,.0,-.41,.72),vec4f(-1.74,.0,-1.01,.71),vec4f(1.31,.0,-1.97,.59),
    vec4f(-2.35,.0,-2.43,.88));

fn forest_ferns(o: vec3f,d: vec3f,limit: f32) -> ForestSet {
    var hit = ForestSet(limit,vec3f(0));
    for (var i=0u;i<6u;i++) {
        let crown = FERN_ROOTS[i];
        let bound = crown.xyz+vec3f(0,.27,0)-o;
        let near = clamp(dot(d,bound),0.,hit.t);
        if length(bound-near*d)>crown.w+.11 { continue; }
        for (var j=0u;j<7u;j++) {
            let r = unpack4x8unorm(hash_u(31469u*i+7103u*j+137u));
            let a = TURN*(f32(j)+.6*r.x)/7.+1.27*f32(i);
            let across = vec3f(-sin(a),0,cos(a));
            let axis = normalize(vec3f(cos(a),.34+.97*r.y,sin(a)));
            let n = normalize(cross(across,axis));
            let denom = dot(n,d);
            if abs(denom)<.0001 { continue; }
            let t = dot(crown.xyz-o,n)/denom;
            if t<0. || t>=hit.t { continue; }
            let p = o+t*d;
            let len = crown.w*mix(.66,1.08,r.z);
            let q = (p-crown.xyz)/len;
            let s = dot(q,axis);
            let x = dot(q,across);
            if s<=0. || s>=1. || abs(x)>.18 { continue; }
            // Opposite leaflets rise toward the tip, with the strongest
            // pinnae inside the arch and shorter leaflets at either end.
            let envelope = .152*pow(sin(OP_PI*s),.82)*(1.15-.45*s);
            let pinna = fract((s-.76*abs(x))*13.7+select(.14,0.,x>0.));
            let vein = abs(pinna-.47);
            let leaflet = vein<.37*(1.-pow(saturate(abs(x)/max(.001,envelope)),1.10));
            let rachis = abs(x)<mix(.005,.001,s);
            if (abs(x)>envelope || !leaflet) && !rachis { continue; }
            let sun = canopy_gap(p);
            let trans = .78+1.02*abs(dot(n,FOREST_SUN))*sun;
            let green = mix(vec3f(.044,.085,.020),vec3f(.101,.172,.039),.38*r.w+.59*s);
            let tint = select(green*(1.-.23*vein),vec3f(.131,.146,.052),rachis);
            hit = ForestSet(t,tint*trans);
        }
    }
    return hit;
}
