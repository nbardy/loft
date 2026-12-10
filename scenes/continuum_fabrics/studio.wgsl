{{CORE}}
{{FABRICS}}
{{DFG}}
{{OPENPBR}}
{{WOVEN}}
{{LIGHTING}}

@group(1) @binding(0) var<storage,read> ContinuumBank: array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus: array<ContinuumState>;
fn continuum_load(i: u32) -> ContinuumRow { return ContinuumBank[i]; }

const MISS = 0u;
const FLOOR = 1u;
const SHEET = 2u;
const BALL = 3u;
const PATCH = 4u;
const BALL_R = .067;
const BALL_CENTER = vec3f(.117,-.053,.018);
const FLOOR_Y = -.12;
const FAR = 40.;

struct Hit { t: f32, kind: u32 }
struct Surface {
    p: vec3f, ng: vec3f, cloth: FabricSurface, basis: mat3x3f, alpha: vec2f,
}
struct Path { light: vec3f, bounces: u32 }

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}

fn sheet_offset(specimen: f32) -> vec3f {
    return vec3f(select(-.085,0.,specimen==2.),.009,.018);
}

fn sheet_field(p: vec3f, setup: vec4f) -> f32 {
    let q = p-sheet_offset(setup.z);
    let fold = fabric_drape(q.xy,u32(setup.x),u32(setup.y));
    // The suspended edge gathers while the free hem spreads.
    let width = .111-.016*tanh(10.*q.y)+.006*sin(18.*q.y+.5);
    // The free edge sags between the sides and curls up toward one corner.
    let sag = (q.x+.030)/.061;
    let hem = q.y+.13*q.x-.013*exp(-sag*sag);
    let top = q.y+.12*q.x+.009*cos(24.*q.x);
    // Central sheet is a 0.9 mm shell. The distance to the heightfield is
    // conservatively scaled by its analytic gradient bound over the ray box.
    // Bounding the Gaussian derivative by sqrt(2/e) gives a field Lipschitz
    // bound below 6.8 there, including seed jitter and the fabric stiffnesses.
    return max((abs(q.z-fold.x)-.00045)*.13,
               max((abs(q.x)-width)*.96,max((-.106-hem)*.82,(top-.114)*.96)));
}

fn ray_box(o: vec3f,d: vec3f,extent: vec3f) -> vec2f {
    let sign_d = select(vec3f(-1),vec3f(1),d>=vec3f(0));
    let inv = sign_d/max(abs(d),vec3f(1e-7));
    let a = (-extent-o)*inv;
    let b = (extent-o)*inv;
    let lo = min(a,b);
    let hi = max(a,b);
    return vec2f(max(lo.x,max(lo.y,lo.z)),min(hi.x,min(hi.y,hi.z)));
}

fn trace(o: vec3f,d: vec3f,setup: vec4f) -> Hit {
    var h = Hit(FAR,MISS);
    // The orthographic zoom has an unbounded primary textile chart. Give it
    // the same lamps as the 3D specimens without a floor cutting across it.
    if setup.z==0. { return h; }
    if d.y < -1e-5 {
        let t = (FLOOR_Y-o.y)/d.y;
        if t>0. && t<h.t { h = Hit(t,FLOOR); }
    }
    if setup.z==1. {
        let s = o-BALL_CENTER;
        let along = dot(s,d);
        let discr = along*along-dot(s,s)+BALL_R*BALL_R;
        if discr>0. {
            let t = -along-sqrt(discr);
            if t>.00003 && t<h.t { h = Hit(t,BALL); }
        }
    }
    let limits = ray_box(o-sheet_offset(setup.z),d,vec3f(.140,.133,.182));
    let end = min(h.t,limits.y);
    var t = max(.00002,limits.x);
    for (var i=0u;i<150u && t<end;i++) {
        let distance = sheet_field(o+t*d,setup);
        if distance < .000025 { return Hit(t,SHEET); }
        t += max(.000025,distance);
    }
    return h;
}

fn origin(s: Surface,d: vec3f) -> vec3f {
    return s.p + s.ng*select(-.00022,.00022,dot(s.ng,d)>=0.);
}

fn fabric_chart(p: vec3f,d: vec3f,kind: u32,setup: vec4f) -> FabricChart {
    if kind==BALL {
        let n = normalize(p-BALL_CENTER);
        let r = fabric_recipe(u32(setup.x));
        let horizontal = length(n.xz);
        let direction = select(vec2f(0.,1.),n.xz/max(horizontal,1e-5),horizontal>1e-5);
        let longitude = atan2(direction.x,direction.y);
        let period = max(1.,round(FABRIC_TAU*BALL_R/r.span))*r.span;
        let lat = asin(clamp(n.y,-1.,1.));
        let t = vec3f(direction.y,0,-direction.x);
        let b = cross(n,t);
        // Latitude converges at the poles. Broadening and then fading the
        // yarn relief there avoids squeezing resolved stripes into a point.
        let scale = period/(FABRIC_TAU*BALL_R*max(horizontal,.10));
        return FabricChart(vec2f(longitude*period/FABRIC_TAU,lat*BALL_R),
            mat2x2f(vec2f(scale,0),vec2f(0,1)),mat3x3f(t,b,n),smoothstep(.045,.24,horizontal));
    }
    let q = p-sheet_offset(select(setup.z,2.,kind==PATCH));
    let fold = fabric_drape(q.xy,u32(setup.x),u32(setup.y));
    let front = normalize(vec3f(-fold.yz,1.));
    let n = select(-front,front,dot(front,d)<0.);
    let t = normalize(vec3f(1.,0.,fold.y));
    let b = cross(n,t);
    return FabricChart(q.xy,mat2x2f(t.xy,b.xy),mat3x3f(t,b,n),1.);
}

fn get_surface(p: vec3f,d: vec3f,kind: u32,width: f32,setup: vec4f) -> Surface {
    if kind==FLOOR {
        let n = vec3f(0,1,0);
        let t = vec3f(1,0,0);
        let material = FabricSurface(vec3f(.061,.072,.084),n,t,.82,1.,vec3f(0),.6);
        return Surface(p,n,material,openpbr_frame(n,t),vec2f(.82*.82));
    }
    let chart = fabric_chart(p,d,kind,setup);
    let n = chart.frame[2];
    let fp = continuum_fp_from_cone(width,n,-d);
    let material = continuum_fabric(chart,p,fp,setup.xyw);
    let basis = openpbr_frame(material.normal,material.warp);
    let a = material.roughness*material.roughness;
    return Surface(p,n,material,basis,max(vec2f(.012),a*vec2f(material.stretch,1./material.stretch)));
}

fn rig_box(i: u32,rake: bool) -> Softbox {
    if !rake { return softbox(i); }
    var axis: vec3f;
    var aperture: vec2f;
    var intensity: vec3f;
    switch i {
        case 0u: { axis = vec3f(-.86,.18,.47); aperture = vec2f(.115,.49); intensity = vec3f(35.,29.,28.); }
        case 1u: { axis = vec3f(.90,.25,.32); aperture = vec2f(.12,.53); intensity = vec3f(6.7,8.,11.); }
        case 2u: { axis = vec3f(-.32,.94,.15); aperture = vec2f(.33,.42); intensity = vec3f(3.2,3.3,3.45); }
        default: { axis = vec3f(.18,.43,.88); aperture = vec2f(.23,.34); intensity = vec3f(2.6,2.45,2.35); }
    }
    axis = normalize(axis);
    let across = normalize(cross(vec3f(0,1,0),axis));
    return Softbox(axis,across,cross(axis,across),aperture,intensity);
}

// Return HDR environment radiance and the matching four-card solid-angle PDF.
fn lamps(d: vec3f,rake: bool) -> vec4f {
    var result = vec4f(0);
    for (var i=0u;i<4u;i++) {
        let box = rig_box(i,rake);
        let z = dot(box.axis,d);
        if z>0. {
            let uv = abs(vec2f(dot(d,box.across),dot(d,box.up)));
            if all(uv<z*box.aperture) {
                result += vec4f(box_radiance(box,d),.0625/(box.aperture.x*box.aperture.y*z*z*z));
            }
        }
    }
    return result;
}

fn studio_bsdf(c: FabricSurface,v: vec3f,l: vec3f,a: vec2f) -> vec3f {
    let h = normalize(v+l+vec3f(0.,0.,1e-6));
    let fresnel = op_schlick(vec3f(op_f0(1.46)),dot(v,h));
    let smooth_lobe = fresnel*op_dv(v,l,h,a);
    let fuzz = woven_ltc(v,l,c.sheen_width);
    let diffuse = c.albedo*(1.-op_schlick(vec3f(op_f0(1.46)),v.z))*.318309886;
    // Directional albedo of the inherited cloth LTC attenuates the substrate,
    // so adding pile does not add energy on top of an unattenuated BSDF.
    return (diffuse+smooth_lobe)*(1.-c.sheen*fuzz.y)+c.sheen*fuzz.x;
}

fn sample_density(v: vec3f,l: vec3f,a: vec2f,gloss: f32) -> f32 {
    return mix(l.z*.318309886,op_vndf_pdf(v,l,a),gloss);
}

fn rand3(i: u32,count: u32,key: u32,jitter: vec3f) -> vec3f {
    let shift = vec3f(fabric_rand(key),fabric_rand(key+611u),fabric_rand(key+1249u));
    return fract(shift+jitter+vec3f((f32(i)+.5)/f32(count),f32(i)*.754877666,f32(i)*.569840291));
}

fn direct(s: Surface,v: vec3f,xi: vec3f,gloss: f32,rake: bool,setup: vec4f) -> vec3f {
    let box = rig_box(min(3u,u32(xi.x*4.)),rake);
    let uv = (2.*xi.yz-1.)*box.aperture;
    let d = normalize(box.axis+uv.x*box.across+uv.y*box.up);
    let l = transpose(s.basis)*d;
    if l.z<=0. || dot(s.ng,d)<=0. { return vec3f(0.); }
    let hit = trace(origin(s,d),d,setup);
    if hit.kind!=MISS { return vec3f(0.); }
    let cards = lamps(d,rake);
    return cards.rgb*studio_bsdf(s.cloth,v,l,s.alpha)*l.z/
        max(1e-7,cards.a+sample_density(v,l,s.alpha,gloss));
}

fn path(first: Surface,d: vec3f,pitch: f32,i: u32,count: u32,setup: vec4f,jitter: vec3f) -> Path {
    var s = first;
    var wo = -d;
    var energy = vec3f(1.);
    var result = vec3f(0.);
    var width = pitch;
    var spread = 0.;
    var bounces = 0u;
    let is_rake = {{CAMERA}}().z>.5;
    for (var step=0u;step<3u;step++) {
        let v = normalize(transpose(s.basis)*wo+vec3f(0.,0.,max(0.,.015-dot(wo,s.cloth.normal))));
        let gloss = clamp(.16+.18*(s.cloth.stretch-1.)+.31*(1.-v.z),.16,.63);
        let seed = 21u+713u*step;
        result += energy*direct(s,v,rand3(i,count,seed+941u,jitter.zxy),gloss,is_rake,setup);
        let xi = rand3(i,count,seed,jitter);
        var l = op_cosine(xi.yz);
        if xi.x<gloss { l = reflect(-v,op_vndf(v,s.alpha,xi.yz)); }
        let wi = s.basis*l;
        if l.z<=0. || dot(s.ng,wi)<=0. { break; }
        let pdf = max(1e-7,sample_density(v,l,s.alpha,gloss));
        energy *= studio_bsdf(s.cloth,v,l,s.alpha)*l.z/pdf;
        let o = origin(s,wi);
        let hit = trace(o,wi,setup);
        if hit.kind==MISS {
            let cards = lamps(wi,is_rake);
            result += energy*(env_fill(wi)+cards.rgb*pdf/(pdf+cards.a));
            break;
        }
        if step==2u { break; }
        bounces++;
        if max(energy.x,max(energy.y,energy.z))<.0002 { break; }
        let rough = select(1.,s.cloth.roughness,xi.x<gloss);
        width = continuum_advance_cone(width,hit.t,spread,rough);
        spread += 2.*rough*rough;
        s = get_surface(o+wi*hit.t,wi,hit.kind,width,setup);
        wo = -wi;
    }
    return Path(result,bounces);
}

fn backdrop(q: vec2f) -> vec3f {
    return vec3f(.051,.057,.067)*(.79+.19*q.y+.20*exp(-4.*dot(q,q)));
}

// Visit both representations of the ball's back seam in the same frame.
// Channels encode errors normalized by their acceptance limits.
fn seam_probe(uv: vec2f,ctl: vec3f) -> vec4f {
    let latitude = 2.90*(uv.y-.5);
    let n = vec3f(0.,sin(latitude),-cos(latitude));
    let centre = BALL_CENTER+BALL_R*n;
    let width = .000015*pow(1200.,uv.x);
    let fp = continuum_fp_from_cone(width,n,normalize(n+vec3f(.5,.28,0)));
    let setup = vec4f(ctl.xy,1.,ctl.z);
    var left = fabric_chart(centre,-n,BALL,setup);
    let r = fabric_recipe(u32(ctl.x));
    let period = max(1.,round(FABRIC_TAU*BALL_R/r.span))*r.span;
    left.uv.x = -.5*period;
    var right = left;
    right.uv.x += period;
    let a = continuum_fabric(left,centre,fp,ctl);
    let b = continuum_fabric(right,centre,fp,ctl);
    return vec4f(1000.*length(a.albedo-b.albedo),
                 100000.*max(0.,1.-dot(a.normal,b.normal)),
                 1000.*abs(a.roughness-b.roughness),0.);
}

@fragment fn photograph(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let cam = {{CAMERA}}();
    let ctl = {{CONTROLS}}();
    let setup = vec4f(ctl.xy,cam.y,ctl.z);
    let size = vec2f(frame.size.xy);
    if cam.w==4. { return seam_probe(px.xy/size,ctl); }
    if cam.w==5. {
        let status = ContinuumStatus[0];
        return vec4f(vec3f(vec3u(status.generation,status.seed&255u,status.ready))/255.,0.);
    }
    let span = select(select(.452,.382,cam.y==2.),cam.x*.001,cam.y==0.);
    let pitch = span/size.x;
    let wo = normalize(vec3f(select(-.30,.17,cam.y==1.),select(.27,.19,cam.y==1.),1.));
    let d = select(-wo,vec3f(0,0,-1),cam.y==0.);
    let level = normalize(cross(vec3f(0,1,0),wo));
    let angle = select(0.,-.16,cam.y==2.);
    let right = level*cos(angle)+cross(wo,level)*sin(angle);
    let up = cross(wo,right);
    let count = max(4u,4u*u32({{SAMPLES}}()*.25));
    // Shift both low-discrepancy sequences per pixel to suppress polygonal
    // bands from shared reflection and shadow rays at the edges of the cards.
    let key = u32(px.x)+u32(size.x)*u32(px.y);
    let jitter = vec3f(fabric_rand(3u*key),fabric_rand(3u*key+1u),fabric_rand(3u*key+2u));
    let aa = array(vec2f(-.375,-.125),vec2f(.125,-.375),vec2f(-.125,.375),vec2f(.375,.125));
    var sum = vec3f(0.);
    var stats = vec2u(0);
    for (var tap=0u;tap<4u;tap++) {
        let uv = (px.xy+aa[tap]-.5*size)*vec2f(1,-1)/size.x;
        let o = vec3f(0.,select(.005,.004,cam.y==2.),0.) + wo*.52+span*(right*uv.x+up*uv.y);
        var h: Hit;
        var p: vec3f;
        if cam.y==0. {
            let q = fabric_anchor(u32(setup.y))+uv*span;
            p = vec3f(q,fabric_drape(q,u32(setup.x),u32(setup.y)).x)+sheet_offset(2.);
            h = Hit(0.,PATCH);
        } else {
            h = trace(o,d,setup);
            p = o+d*h.t;
        }
        if h.kind==MISS {
            sum += backdrop(uv)*select(.25,f32(count/4u),cam.w==0.);
            continue;
        }
        let s = get_surface(p,d,h.kind,pitch,setup);
        switch u32(cam.w) {
            case 1u: { sum += .25*s.cloth.albedo; }
            case 2u: { sum += .25*(s.cloth.normal*.5+.5); }
            case 3u: { sum += .25*vec3f(s.cloth.roughness); }
            default: {
                for (var i=tap;i<count;i+=4u) {
                    let sample = path(s,d,pitch,i,count,setup,jitter);
                    sum += sample.light;
                    stats += vec2u(u32(sample.bounces>=1u),u32(sample.bounces>=2u));
                }
            }
        }
    }
    let flags = u32(stats.x>0u)+2u*u32(stats.y>0u);
    return vec4f(sum/select(1.,f32(count),cam.w==0.),f32(flags));
}
