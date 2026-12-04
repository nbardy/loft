{{CORE}}
{{OBSIDIAN}}

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let p = array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3));
    return vec4f(p[i],0,1);
}
fn rounded_block(p: vec3f,b: vec3f,r: f32) -> f32 {
    let q = abs(p)-b;
    return length(max(q,vec3f(0)))+min(max(q.x,max(q.y,q.z)),0.)-r;
}
// Shallow parabolic sections of struck glass: each concavity opens out
// through the edge. Neighboring flake beds meet at sharp angular arrises.
fn pebble_flake(q: vec3f,axis: vec3f,level: f32,curvature: f32) -> f32 {
    let n = normalize(axis);
    let along = normalize(cross(vec3f(0,1,0),n));
    let t = dot(q,along);
    let v = dot(q,cross(n,along));
    // Arrest fronts leave inclined splinters where a flake runs out.
    // Piecewise planar relief gives a sharp double glint at the broken edge.
    let wedge = min(abs(t+.61*v+.019),1.4*abs(t-.45*v+.032));
    let step_h = .088*min(.013,wedge)+.046*min(.009,abs(v+.37*t-.024));
    return dot(q,n)-level-curvature*t*t+step_h*smoothstep(-.018,.045,t+.3*v);
}
// A later blow clips an earlier flake along three inclined planes. All
// three open toward the exterior so the chip arrests without a vertical wall.
fn pebble_spall(p: vec3f,axis: vec3f,span: f32) -> f32 {
    let n = normalize(axis);
    let a = normalize(cross(vec3f(0,1,0),n));
    let uv = vec2f(dot(p,a),dot(p,cross(n,a)));
    let edge = max(abs(uv.x+.39*uv.y),max(.26*uv.x+1.3*uv.y,-1.4*uv.y-.35*uv.x));
    return dot(p,n)+min(.004,.37*(span-edge));
}
fn pebble_sections(p: vec3f) -> vec2f {
    let d = p-vec3f(0,.094,0);
    let q = d+vec3f(.13*d.y+.004*sin(27.*d.z+10.*d.y),
                     -.12*d.x+.003*cos(35.*d.x+12.*d.z),.18*d.x);
    // Tumbling rounds the corners of a squat, uneven fragment; its broad
    // polished faces still have less curvature than an ellipsoid.
    let u = pow(abs(q)/vec3f(.151,.097,.117),vec3f(2.55));
    let outer = (pow(u.x+u.y+u.z,1./2.55)-1.)*.095;
    let back = pebble_flake(q,vec3f(.62,.78,-.26),.113,2.3);
    let toe = pebble_flake(q,vec3f(.63,-.53,.52),.119,3.1);
    let shoulder = pebble_flake(q,vec3f(-.28,.73,.64),.103,3.2);
    let heel = pebble_flake(q,vec3f(-.68,.36,.64),.121,4.8);
    let bevel = pebble_flake(q,vec3f(-.48,.57,.69),.112,2.7);
    let notch = pebble_spall(q-vec3f(-.014,.070,.077),vec3f(-.07,.64,.77),.015);
    let tip = pebble_spall(q-vec3f(-.042,.040,.096),vec3f(-.35,.31,.88),.012);
    let cut = max(max(back,toe),max(max(shoulder,max(heel,bevel)),max(notch,tip)));
    return vec2f(outer,cut);
}
fn bodies(p: vec3f,specimen: f32) -> f32 {
    if specimen == 2. {
        let section = pebble_sections(p);
        let outer = section.x;
        let cut = section.y;
        // A 0.7 mm tumbled arris splits the reflected card at the chipped lip.
        let w = max(.0007-abs(outer-cut),0.);
        return max(outer,cut)+w*w/.0028;
    }
    let a = length(p-vec3f(-.115,.105,-.022))-.105;
    let q = p-vec3f(.127,.082,.025);
    let b = vec3f(.96*q.x-.28*q.z,q.y,.28*q.x+.96*q.z);
    let tilted = vec3f(b.x,.975*b.y-.222*b.z,.222*b.y+.975*b.z);
    return min(a,rounded_block(tilted,vec3f(.077,.065,.064),.017));
}
fn body_normal(p: vec3f,s: f32) -> vec3f {
    let e = vec2f(.00012,0);
    return normalize(vec3f(bodies(p+e.xyy,s)-bodies(p-e.xyy,s),
                           bodies(p+e.yxy,s)-bodies(p-e.yxy,s),
                           bodies(p+e.yyx,s)-bodies(p-e.yyx,s)));
}
// Gnomonic rectangular emitters retain straight corners in a mirror. Project
// a roughness-dependent angular filter onto each aperture edge.
fn card(d: vec3f,aim: vec3f,extent: vec2f,blur: f32) -> f32 {
    let axis = normalize(aim);
    let t = normalize(cross(vec3f(0,1,0),axis));
    let facing = dot(d,axis);
    if facing<=.05 { return 0.; }
    let uv = vec2f(dot(d,t),dot(d,cross(axis,t)))/facing;
    let soft = vec2f(.013+blur);
    let mask = (1.-smoothstep(extent-soft,extent+soft,abs(uv)));
    return mask.x*mask.y/(1.+3.*blur)*(1.-.22*saturate(length(uv/extent)*.7));
}
fn studio_light(d: vec3f,r: f32,rake: bool,hand: bool) -> vec3f {
    let blur = r*r*1.75;
    let upper = smoothstep(-.45,.95,d.y);
    var light = mix(vec3f(.033,.037,.040),vec3f(.61,.64,.67),upper);
    if rake {
        light *= .57;
        light += vec3f(15.,12.8,10.)*card(d,vec3f(-.92,.29,.17),vec2f(.21,.52),blur);
        light += vec3f(3.8,5.1,6.7)*card(d,vec3f(.80,.57,-.48),vec2f(.17,.55),blur);
    } else {
        light += vec3f(14.,14.4,14.5)*card(d,vec3f(-.55,.76,.67),vec2f(.51,.34),blur);
        // Flag the front fill for the small hand specimen. The edge flaws
        // catch the high key while the polished face reflects the dark flag.
        light += select(1.,.22,hand)*vec3f(2.8,3.1,3.4)*card(d,vec3f(.69,.26,.79),vec2f(.26,.69),blur);
        light += vec3f(6.8,6.5,6.0)*card(d,vec3f(.35,.84,-.73),vec2f(.17,.54),blur);
    }
    return light;
}
fn display(c: vec3f) -> vec3f {
    return clamp(c*(2.51*c+vec3f(.03))/(c*(2.43*c+vec3f(.59))+vec3f(.14)),vec3f(0),vec3f(1));
}
fn background(uv: vec2f) -> vec3f {
    return vec3f(.205,.211,.218)*(.82+.29*uv.y-.16*length(uv));
}
fn studio_px(px: vec2f) -> vec4f {
    let cam = {{CAMERA}}();
    let ctl = {{CONTROLS}}();
    let size = vec2f(frame.size.xy);
    let uv = (px-.5*size)*vec2f(1,-1)/size.x;
    let anchor = glass_anchor(u32(ctl.x));
    var p: vec3f;
    var n: vec3f;
    var v = vec3f(0,0,1);
    var pitch = cam.x*.001/size.x;
    var light = background(uv);
    var hit = true;
    var object_p = vec3f(0);
    if cam.y == 0. {
        // Fixed slightly convex polished slab. Camera magnifies a fixed rest
        // point; both the lamp and the surface stay still through the dolly.
        let shift = select(vec2f(.024,.032),vec2f(0),{{LOCKED}}()>.5);
        p = anchor+vec3f(uv*cam.x*.001+shift,0);
        let xy = p.xy-anchor.xy;
        let dome = sqrt(dot(xy,xy)+.17*.17);
        p.z = -.19*(dome-.17);
        if ctl.y==1. && {{LOCKED}}()<.5 {
            // Keep the v1.1 slab cut registered for voting at every scale.
            // The legacy bedding coordinate fixes only camera depth; smoke is volumetric.
            let center = anchor+vec3f(shift,0);
            let layer = i32(floor(glass_flow(center,u32(ctl.x)).x/.235));
            let jitter = glass_random(continuum_hash(bitcast<u32>(layer)^u32(ctl.x)));
            let target_u = (f32(layer)+.20+.60*jitter)*.235+.005;
            var z = 0.;
            for (var i=0u;i<4u;i++) {
                let f = glass_flow(center+vec3f(0,0,z),u32(ctl.x));
                z += (target_u-f.x)/f.w;
            }
            p.z += z;
        }
        // Gentle long-wavelength relief breaks up the broad reflected card on
        // the ten-metre slab. Integrate the two slope terms into its height.
        let k0 = vec2f(1.46,.87);
        let k1 = vec2f(-2.37,1.96);
        p.z += .037*(cos(dot(xy,k0))-1.)+.018*(cos(dot(xy,k1))-1.);
        n = normalize(vec3f(.19*xy/dome+.037*k0*sin(dot(xy,k0))+.018*k1*sin(dot(xy,k1)),1));
        v = normalize(vec3f(.24,-.24,1));
    } else {
        v = normalize(select(vec3f(.16,.44,1),vec3f(.24,.61,1),cam.y==2.));
        let right = normalize(cross(vec3f(0,1,0),v));
        let up = cross(v,right);
        let span = select(.56,.48,cam.y==2.);
        pitch = span/size.x;
        let o = vec3f(0,.104,0)+v*.85+span*(right*uv.x+up*uv.y);
        let floor_t = o.y/v.y;
        var t = .48;
        for (var i=0u;i<72u;i++) {
            let d = bodies(o-v*t,cam.y);
            if d < .000035 || t >= floor_t { break; }
            t += max(.00003,d*.82);
        }
        hit = t<floor_t && bodies(o-v*t,cam.y)<.00015;
        p = o-v*min(t,floor_t);
        if hit {
            object_p = p;
            n = body_normal(p,cam.y);
            // The block straddles the edge of an impact so one broad polished
            // land can carry the finite strip. The pebble samples the younger
            // hairline joints outside the powdery centre of that same impact.
            p += anchor+select(vec3f(.020,-.072,-.065),vec3f(.274,-.116,.042),cam.y==2.);
        } else {
            var shadow = 1.;
            for (var j=1u;j<=10u;j++) {
                let dist = .006*f32(j*j);
                let l = normalize(vec3f(-.56,1.,.63));
                shadow = min(shadow,saturate(3.5*bodies(p+dist*l,cam.y)/dist));
            }
            light *= (.48+.52*shadow)*(.62+.38*smoothstep(0.,.098,bodies(p,cam.y)));
        }
    }
    if hit {
        let fp = continuum_fp_from_cone(pitch,n,v);
        var s = continuum_obsidian(p,n,fp,ctl);
        if cam.y==2. {
            // The chip bed and the rolled exterior meet on this physical lip.
            // A discontinuous thread of trapped pale grit reveals its edge in shadow.
            let section = pebble_sections(object_p);
            let lip = section.y-section.x;
            let grain = glass_grit(p*490.,u32(ctl.x)+892u);
            let breach = glass_grit(p*84.,u32(ctl.x)+65u);
            let dust = exp(-abs(lip)/.00055)*smoothstep(.46,.67,grain)*smoothstep(.42,.67,breach);
            s.albedo = mix(s.albedo,vec3f(.19,.19,.18),.46*dust);
            s.roughness = mix(s.roughness,.27,dust);
        }
        let refl = reflect(-v,s.normal);
        let f = s.f0+(1.-s.f0)*pow(1.-saturate(dot(s.normal,v)),5.);
        let key = normalize(select(vec3f(-.55,.76,.67),vec3f(-.92,.29,.17),cam.z>.5));
        light = (1.-f)*s.albedo*(.62+1.9*max(dot(s.normal,key),0.))+
                studio_light(refl,s.roughness,cam.z>.5,cam.y==2.)*f;
        if cam.y==1. && cam.z==0. && refl.z>.04 {
            // A finite vertical strip at the front of the table produces
            // parallax across the block's broad flat face.
            let dist = (.40-object_p.z)/refl.z;
            let lamp = (object_p+dist*refl).xy-vec2f(.329,.117);
            let penumbra = .004+dist*s.roughness*s.roughness*1.7;
            let edge = vec2f(.044,.070);
            let aperture = 1.-smoothstep(edge-penumbra,edge+penumbra,abs(lamp));
            light += f*vec3f(10.,10.4,10.7)*aperture.x*aperture.y;
        }
        switch u32(cam.w) {
            case 1u: { light = s.albedo; }
            case 2u: { light = s.normal*.5+.5; }
            case 3u: { light = vec3f(s.roughness); }
            case 4u: {
                let m = glass_macro(p,n,fp,ctl,u32(ctl.x));
                return vec4f(f32(m.wear_mask>.12),f32(s.roughness<=.085),f32(m.facies_mix>.35),1);
            }
            case 5u: {
                let facing = object_p.x>.02 && dot(n,normalize(vec3f(.28*.975,.222,.96*.975)))>.995;
                return vec4f(f32(facing),f32(facing && s.roughness<=.085),1,1);
            }
            default: {}
        }
    }
    if cam.w==5. { return vec4f(0,0,0,1); }
    if {{AUDIT}}()>.5 {
        let invalid = any((bitcast<vec3u>(light)&vec3u(0x7f800000u))==vec3u(0x7f800000u));
        return vec4f(select(vec3f(0),vec3f(1,0,1),invalid),1);
    }
    if cam.w==0. { light = display(light); }
    return vec4f(light,1);
}
@fragment fn photograph(@builtin(position) px: vec4f) -> @location(0) vec4f {
    return studio_px(px.xy);
}
