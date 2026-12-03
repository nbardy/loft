{{VIEW_SRC}}
{{NOISE}}

@group(3) @binding(0) var SurfaceColor: texture_2d<f32>;
@group(3) @binding(1) var SceneDepth: texture_depth_2d;
@group(3) @binding(2) var MoonDepth: texture_depth_2d;

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let uv = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
    return vec4f(2. * uv - 1., 0, 1);
}

fn sky(d: vec3f) -> vec3f {
    var q = vec3f(4.2*d.x+.7*d.z,4.7*d.y+4.3,12.*d.z+3.2);
    q.z += 1.65*grain3(q*.63);
    let clouds = .53*grain3(q)+.29*grain3(q*2.07)+.13*grain3(q*4.13)+.05*grain3(q*8.3);
    return sky_color(d,clouds);
}

fn pocket(p: vec3f, center: vec3f, inverse_width: vec3f) -> f32 {
    let q = (p-center)*inverse_width;
    return exp(-dot(q,q));
}

fn fen_density(p: vec3f) -> f32 {
    let r = length(p.xy);
    let rim = smoothstep(5.2,12.,r)*(1.-smoothstep(29.,41.,r));
    let billow = grain3(vec3f(p.x*.17+p.y*.07,p.y*.22,p.z*.41));
    let height = -.45+.78*billow+.32*sin(.31*p.x+.10*p.y);
    let band = exp(-sq((p.z-height)/(.40+.57*billow)));
    return rim*(.002*exp(-sq((p.z-.3)/1.6))+band*(.023+.15*smoothstep(.32,.69,billow)))
        *(1.-smoothstep(2.8,3.8,p.z));
}

fn bank(p: vec3f, center: vec3f, span: vec3f, seed: f32) -> f32 {
    let d = p-center;
    let u = dot(d.xy,vec2f(.92,.39));
    let v = dot(d.xy,vec2f(.39,-.92));
    let f = grain3(vec3f(u*1.3+v*.51+seed,v*2.36,d.z*2.4+seed));
    let height = d.z + .21*sin(2.1*u+seed) + .41*(f-.5);
    return exp(-sq(u/span.x)-sq(v/span.y)-sq(height/span.z))*(.26+1.26*smoothstep(.3,.70,f));
}

fn dais_density(p: vec3f) -> f32 {
    let coarse = grain3(p*vec3f(.58,.72,.83)+vec3f(2.7,1.6,5.2));
    let q = vec3f(.89*p.x+.49*p.y+1.23*p.z,1.25*p.y-.19*p.x,2.9*p.z)
        + vec3f(.72,-.57,1.65)*(coarse-.5);
    let detail = .63*grain3(q)+.27*grain3(q*2.04+vec3f(1,3,2))+.10*grain3(q*4.13);
    let body = smoothstep(.28,.675,detail);
    let wind = .27*sin(.94*p.x+.67*p.y)+.92*(coarse-.5)+.34*(detail-.5);
    let lip = pocket(p,vec3f(-1.6,-1.65,-.22),vec3f(.43,.87,1.55))+
        .83*pocket(p,vec3f(2.05,.24,-.15),vec3f(.65,.54,1.72));
    let sickle = pocket(p,vec3f(-1.69,-1.97,1.19),vec3f(.67,1.04,1.72));
    let rear = pocket(p,vec3f(-.36,.97,.79),vec3f(.42,.74,.94));
    let ground = exp(-sq((p.z+.20-wind)/(.22+.23*detail)));
    let fold = exp(-sq((p.z-1.15-wind-.12*p.x)/.27));
    let low_fog = (.20*body+.95*sq(body))*(lip*(.30+1.38*ground)+sickle*(.11+1.37*fold)+rear*(.22+.92*fold));

    let l = p-LAMP;
    let along = dot(l,vec3f(.37,-.929,0));
    let across = dot(l,vec3f(.929,.37,0));
    let front = .48+.18*across+.105*sin(4.6*across+1.3*l.z)+.17*(detail-.5);
    let crest = .095+.17*across+.09*sin(4.*across)+.22*(coarse-.5);
    let opening = smoothstep(.12,.37,length(vec2f(across,.69*l.z)));
    let curl = .18*sin(3.3*l.x+1.65*l.y)+.29*(coarse-.5)+.24*(detail-.5);
    let sheet = exp(-sq((l.z-.24*l.x+.13*l.y-curl)/.20));
    let ridge = .14*sin(4.2*l.x+2.6*l.y)+.18*(detail-.5);
    let filament = exp(-sq((l.z+.13+.26*l.x-ridge)/.085));
    let blown_mist = pocket(p,LAMP+vec3f(.04,-.10,.08),vec3f(.77,1.12,1.52));
    let wick_mist = blown_mist*(.032+.46*sheet+.68*filament)*(.14+1.55*body)*(.018+.982*opening);
    let curtain = exp(-sq((along-front)/(.067+.064*body))-sq((l.z-crest)/(.29+.09*abs(across)))-sq((across-.07)/1.22));
    let stream = exp(-sq((along-.72)/1.02)-sq(across/1.69)-sq((l.z-.08-.085*across-.15*(coarse-.5))/.60));
    let body_clearing = pocket(p,vec3f(.02,-1.43,1.22),vec3f(.38,.55,.65));
    let body_fog = low_fog+.42*stream*(.39+.98*body)*(.04+.96*opening);
    // Trim the body's optical depth by a quarter before adding the wick and banks.
    var extinction = .75*body_fog*(1.-.35*body_clearing)+wick_mist+1.25*curtain*opening*(.24+.93*body);
    extinction *= .76*(.012+.988*smoothstep(.15,.43,length(l)));
    extinction += .92*bank(p,vec3f(-1.55,-2.52,-.36),vec3f(1.72,.39,.18),2.8)
        + .89*bank(p,vec3f(2.26,-1.47,-.39),vec3f(1.54,.46,.17),8.2)
        + .72*bank(p,vec3f(-2.04,-2.19,.84),vec3f(1.22,.40,.16),.38);
    let clearing = pocket(p,vec3f(.50,-2.12,3.07),vec3f(.77,.69,1.77));
    let edge = 1.-smoothstep(4.,5.,max(abs(p.x),abs(p.y)));
    return extinction*(1.-.97*clearing)*edge*(1.-smoothstep(3.15,3.8,p.z));
}

fn phase(cosine: f32, g: f32) -> f32 {
    let d = 1.+g*g-2.*g*cosine;
    return (1.-g*g)/max(.0001,12.5663706*d*sqrt(d));
}

fn moon_exposure(p: vec3f) -> f32 {
    let q = moon_clip(p + MOON*.035);
    if any(abs(q.xy)>vec2f(.99)) { return 1.; }
    let xy = vec2i((q.xy*vec2f(.5,-.5)+.5)*vec2f(textureDimensions(MoonDepth)));
    return mix(.10,1.,step(q.z,textureLoad(MoonDepth,xy,0)));
}

fn interval(eye: vec3f, d: vec3f, lo: vec3f, hi: vec3f) -> vec2f {
    let reciprocal = 1./(d+vec3f(1e-8));
    let a = (lo-eye)*reciprocal;
    let b = (hi-eye)*reciprocal;
    let enter = min(a,b);
    let leave = max(a,b);
    return vec2f(max(0.,max(enter.x,max(enter.y,enter.z))),min(leave.x,min(leave.y,leave.z)));
}

struct Air { scatter: vec3f, transmission: f32 }

fn integrate_segment(initial: Air, eye: vec3f, d: vec3f, start: f32, stop: f32,
                     steps: u32, jitter: f32, local: bool) -> Air {
    if stop <= start { return initial; }
    let ds = (stop-start)/f32(steps);
    let moon = vec3f(1.32,2.41,3.06)*phase(dot(d,MOON),.36);
    // Sky scattered into the fen lifts its low fog while the hollows stay cool.
    let overcast = vec3f(.043,.078,.108);
    var air = initial;
    for(var k = 0u; k < steps; k++) {
        let p = eye+d*(start+(f32(k)+jitter)*ds);
        var density = fen_density(p);
        var incident = overcast+moon*.56;
        if local {
            density += dais_density(p);
            let delta = LAMP-p;
            let r2 = max(.0001,dot(delta,delta));
            let l = delta*inverseSqrt(r2);
            let intensity = lantern_bays(-l)*phase(dot(d,l),.63)/(r2+.012);
            incident = overcast+moon*moon_exposure(p)*.80+
                vec3f(3.25,.98,.136)*intensity*exp(-.42*sqrt(r2));
        }
        let attenuation = exp(-1.04*density*ds);
        air.scatter += (1.-attenuation)*air.transmission*incident;
        air.transmission *= attenuation;
    }
    return air;
}

@fragment fn integrate_air(@builtin(position) screen_p: vec4f) -> @location(0) vec4f {
    let size = vec2f(textureDimensions(SceneDepth));
    let xy = vec2i(screen_p.xy);
    let depth = textureLoad(SceneDepth,xy,0);
    let lens = Lens[0];
    let uv = screen_p.xy/size*vec2f(2,-2)+vec2f(-1,1);
    let d = normalize(lens.forward.xyz + lens.forward.w*(uv.x*lens.right.xyz+uv.y*lens.up.xyz));
    let z = NEAR*FAR/(FAR-depth*(FAR-NEAR));
    let end = z/max(.01,dot(d,lens.forward.xyz));
    var source = textureLoad(SurfaceColor,xy,0);
    if depth >= 1. { source = vec4f(sky(d),0); }

    let eye = lens.eye.xyz;
    let far = interval(eye,d,vec3f(-42,-42,-1),vec3f(42,42,3.8));
    let near_box = interval(eye,d,vec3f(-5,-5,-1),vec3f(5,5,3.8));
    let stop = min(end,far.y);
    let jitter = mix(.29,.71,rnd(u32(xy.x)+u32(xy.y)*174569u));
    var air = Air(vec3f(0),1.);
    if near_box.x < min(stop,near_box.y) {
        let a = max(near_box.x,far.x);
        let b = min(near_box.y,stop);
        let axis = dot(LAMP-eye,d);
        let d2 = dot(LAMP-eye,LAMP-eye)-axis*axis;
        let radius = sqrt(max(0.,1.54-d2));
        let core = clamp(vec2f(axis-radius,axis+radius),vec2f(a),vec2f(b));
        air = integrate_segment(air,eye,d,far.x,a,10u,jitter,false);
        air = integrate_segment(air,eye,d,a,core.x,8u,jitter,true);
        air = integrate_segment(air,eye,d,core.x,core.y,14u,jitter,true);
        air = integrate_segment(air,eye,d,core.y,b,8u,jitter,true);
        air = integrate_segment(air,eye,d,b,stop,14u,jitter,false);
    } else {
        air = integrate_segment(air,eye,d,far.x,stop,22u,jitter,false);
    }
    return vec4f(source.rgb*air.transmission+air.scatter,source.a*air.transmission);
}
