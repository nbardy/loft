const FOREST_SUN = vec3f(.815,.351,.461);

fn forest_sky(d: vec3f) -> vec3f {
    let open = smoothstep(-.24,.88,d.y);
    return mix(vec3f(.077,.104,.092),vec3f(.78,1.00,1.13),open);
}

fn sun_chart(p: vec3f) -> vec2f {
    return p.xz+(6.8-p.y)*(FOREST_SUN.xz/FOREST_SUN.y);
}

fn canopy_gap(p: vec3f) -> f32 {
    // Project onto a canopy plane so the same openings light the duff,
    // the branch and its collar. The transition is the sun's penumbra.
    let q = sun_chart(p);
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
    let haze = mix(vec3f(.087,.169,.187),vec3f(.137,.211,.223),smoothstep(-.32,.21,d.y));
    let interval = min(t,19.)/5.;
    var beam = 0.;
    let along = normalize(FOREST_SUN.xz);
    let across = vec2f(-along.y,along.x);
    // Two openings retain their projected width along the actual sun
    // direction. Scatter only along the visible air segment.
    for (var i=0u;i<5u;i++) {
        let step = (f32(i)+.5)*interval;
        let p = o+step*d;
        let q = sun_chart(p)-vec2f(14.6,5.25);
        let lateral = dot(q,across);
        let lengthwise = dot(q,along);
        let broad = 1.-smoothstep(.22,.91,abs(lateral));
        let slit = .42*(1.-smoothstep(.10,.35,abs(lateral-1.23)));
        let gap = (broad+slit)*(1.-smoothstep(1.1,4.4,abs(lengthwise)));
        let scatter = .057*exp(-.31*max(0.,p.y));
        beam += gap*scatter*interval*exp(-.063*step);
    }
    return mix(haze,c,tr)+beam*vec3f(.283,.184,.083);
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
        let z = -4.1-f32(row)*4.6;
        let spacing = 2.08+f32(row)*.71;
        let drift = f32(row)*1.37-.93;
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
            let trunk = .075+.37*r.w*r.w;
            // Let the foot ease out below the lowest live branches. A
            // second intersection uses the radius at the first crossing.
            let radius = trunk+.21;
            let det = b*b-a*(dot(q,q)-radius*radius);
            if det<=0. { continue; }
            let t0 = (-b-sqrt(det))/a;
            let p0 = o+d*t0;
            let v0 = normalize(p0.xz-center-lean*p0.y);
            let angle = atan2(v0.y,v0.x);
            let shoulders = saturate(.49+.36*sin(3.*angle+TURN*r.x)+.21*sin(5.*angle+TURN*r.y));
            let flare = (.055+.13*shoulders)*(1.-smoothstep(-.02,.47+.45*r.z,p0.y));
            let taper = .039*smoothstep(.9,14.,p0.y);
            let bark = .012*sin(9.*angle+1.2*p0.y)+.009*sin(17.*angle-.5*p0.y);
            let live_radius = trunk+flare-taper+bark;
            let front = b*b-a*(dot(q,q)-live_radius*live_radius);
            if front<=0. { continue; }
            let t = (-b-sqrt(front))/a;
            let p = o+t*d;
            if t<=0. || t>=hit.t || p.y<-.02 || p.y>15.+18.*r.z { continue; }
            let n = normalize(p.xz-center-lean*p.y);
            let u = atan2(n.y,n.x);
            let drift_u = u+.10*sin(1.38*p.y+TURN*r.z)+.052*sin(4.82*p.y);
            let grain = sin(drift_u*19.+TURN*r.x);
            let ridges = wood_noise(vec2f(drift_u*9.,1.1*p.y));
            let flank = .25+.84*saturate(dot(n,FOREST_SUN.xz));
            let splash = wood_noise(p.xz*1.21+p.y*vec2f(.49,.94));
            let root = smoothstep(0.,.58,p.y);
            let tint = mix(vec3f(.027,.049,.039),vec3f(.118,.082,.056),r.x);
            hit = ForestSet(t,tint*flank*max(.23,.70+.30*root+.24*grain+.55*ridges+.39*splash));
        }
    }
    return hit;
}

const FERN_ROOTS = array(vec4f(-1.74,.0,1.05,.75),vec4f(1.50,.0,.86,.85),
    vec4f(2.03,.0,-.41,.72),vec4f(-1.74,.0,-1.01,.71),vec4f(1.31,.0,-1.97,.59),
    vec4f(-2.35,.0,-2.43,.88),vec4f(2.41,.0,1.20,.96),vec4f(-2.1,.0,1.64,.91),
    vec4f(.06,.0,-2.70,.82),vec4f(2.26,.0,-3.60,.66),vec4f(-2.31,.0,-4.82,.89),
    vec4f(3.62,.0,-1.65,.84));

fn forest_ferns(o: vec3f,d: vec3f,limit: f32) -> ForestSet {
    var hit = ForestSet(limit,vec3f(0));
    for (var i=0u;i<12u;i++) {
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
