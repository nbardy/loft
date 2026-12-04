{{CORE}}
{{OBSIDIAN}}

@vertex fn screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    let p = array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3));
    return vec4f(p[i],0,1);
}
{{SPECIMENS}}
{{SOFTBOXES}}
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
        if cam.w==6. && ctl.y==3. {
            let history = glass_history(p,fp.width_m,ctl,u32(ctl.x));
            let across = history.wall.xyz;
            let aa = max(.00022,.5*length(vec2f(dot(fp.dx_m,across),dot(fp.dy_m,across))));
            let lip = basalt_lip(history,p,aa,u32(ctl.x));
            // Each primary names a boundary mechanism at its wall, so
            // wide glass interiors cannot inflate the crack-type counts.
            let types = array(vec3f(1,0,0),vec3f(0,1,0),vec3f(0,0,1));
            return vec4f(types[history.boundary]*f32(abs(history.wall.w)<lip.width),1);
        }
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
    if cam.w>=5. { return vec4f(0,0,0,1); }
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
