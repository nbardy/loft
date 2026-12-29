// SPDX-License-Identifier: Apache-2.0
//@import "continuum_shape_macro.wgsl"
// GNM v4, millimetres (+Y up, +Z towards the nose). The inputs are a
// smoothed neutral orc cage and a connectivity-based lower jaw weight.
struct UrukShape {
    brow_mm: f32,
    socket_mm: f32,
    alar_lift_mm: f32,
    jaw_mm: f32,
    neck_gain: f32,
}

fn uruk_bell(x: f32) -> f32 { return exp(-x*x); }

fn uruk_eye_center(left: bool, shape: UrukShape) -> vec3f {
    return select(vec3f(-30.867,303.113,99.006),vec3f(30.839,303.164,98.915),left)
        - vec3f(0,0,shape.socket_mm);
}

// Corrugator compression rolls upward into two oblique forehead folds.
// Share the valley positions with the finer fractures in the finish.
fn uruk_forehead(p: vec3f) -> vec4f {
    let u = p.x-8.;
    return vec4f(p.y-341.4+.0038*u*u+.033*p.x,.0076*u+.033,1,0);
}

fn uruk_brow(p: vec3f, x: f32, side: f32, snarl: f32, shape: UrukShape) -> vec3f {
    let rise = .31*(x-28.)+side*2.05;
    let torus = uruk_bell((p.y-316.-rise)/10.3)*uruk_bell((x-25.)/32.);
    let root = uruk_bell((p.y-318.)/14.);
    let knit = x-3.2-.19*(p.y-311.)-side*.7;
    let frown = root*(2.1*uruk_bell((knit-5.)/5.2)-(3.1+.55*side)*uruk_bell(knit/3.4));
    let d = uruk_forehead(p).x;
    let furrow = 1.54*uruk_bell((d+4.4)/3.1)-2.22*uruk_bell(d/2.7)
               + 1.03*uruk_bell((d-6.)/3.4)-1.57*uruk_bell((d-10.7)/2.9);
    let forehead = furrow*uruk_bell((p.x-4.)/38.)*(.83+.17*snarl);
    let rr = length(vec2f((x-31.)*.72,p.y-302.));
    let pocket = 1.-smoothstep(8.,21.,rr);
    // Suppress deformation at the fitted rim, including the back of the lid.
    let weight = smoothstep(306.8,316.8,p.y);
    let overhang = torus*weight*(1.-.14*side);
    // Roughly 1.2 mm of medial drop for a 6 mm palpebral fissure.
    // Raising the outer tail keeps the V even with the jaw relaxed.
    let cant = mix(-1.61,3.15,smoothstep(17.,47.,x))*root*weight*uruk_bell((x-29.)/41.);
    // Knit the inner shelves together before applying the globe guard.
    let compression = uruk_bell((x-13.)/16.)*uruk_bell((p.y-314.)/10.)
                    *smoothstep(307.,315.,p.y)*(.74+.26*snarl);
    return vec3f(-side*((1.1+1.2*snarl)*overhang+.97*compression),
        cant-(3.35+snarl)*overhang-1.3*compression*(.68+.32*side),
        shape.brow_mm*overhang + weight*(frown+forehead) + 1.6*compression - shape.socket_mm*pocket);
}

fn uruk_nose(p: vec3f, x: f32, snarl: f32, shape: UrukShape) -> vec3f {
    let bridge = uruk_bell(x/13.)*uruk_bell((p.y-285.)/14.);
    let tip = uruk_bell(x/15.6)*uruk_bell((p.y-268.)/16.);
    let alar = uruk_bell((x-19.)/12.)*uruk_bell((p.y-265.)/12.);
    let lift = shape.alar_lift_mm*(.83+.17*snarl);
    let septum = uruk_bell(x/4.3)*uruk_bell((p.y-259.)/6.);
    // Lift the welded tube with its rim. A second depression here would
    // invert the new wall and expose a shelf at the bottom of the opening.
    return vec3f(p.x*(.124*alar+.12*bridge),lift*(.76*tip+.39*alar)-2.1*septum,
        8.6*tip+10.2*alar+1.7*bridge);
}

fn uruk_cheek(p: vec3f, x: f32, side: f32, snarl: f32) -> vec3f {
    let arch = uruk_bell((x-54.)/23.)*uruk_bell((p.y-284.+.37*(x-50.))/9.);
    let hollow = uruk_bell((x-56.)/19.)*uruk_bell((p.y-249.-.44*(x-48.))/22.);
    let masseter = uruk_bell((x-64.)/20.)*uruk_bell((p.y-228.)/26.);
    let t = (261.-p.y)/36.;
    let fold = x-26.-t*(21.-9.*t)-side*1.6;
    let pad = uruk_bell((t-.52)/.72);
    let snout = (2.1*uruk_bell((fold+6.)/5.)-(3.5+snarl)*uruk_bell(fold/2.85))*pad;
    let scar = shpm_scar_mm(p,vec2f(57,305),vec2f(45,252));
    return vec3f(side*(1.65*masseter-2.2*hollow),snarl*(2.4*pad*uruk_bell(fold/10.)+arch),
        1.75*arch-2.65*hollow+2.05*masseter+snout+.70*scar.x);
}

fn uruk_gape_mm(snarl: f32, shape: UrukShape) -> f32 {
    // Keep both dental arches and the skin on the same jaw excursion.
    // Only the low end changes, below the firelight portrait's sneer.
    return shape.jaw_mm*(.24+.48*snarl+.28*smoothstep(0.,.38,snarl));
}

fn uruk_snarl(p: vec3f, lower: f32, snarl: f32, shape: UrukShape) -> vec3f {
    let x = sqrt(p.x*p.x+.4);
    let width = 1.-smoothstep(12.,35.,x);
    let front = smoothstep(52.,113.,p.z);
    let muscle = uruk_bell((p.y-233.)/17.);
    let sneer = width*muscle*(.91+.007*p.x);
    // The corners close around the canines. Below the lip the mentalis
    // must travel with the lower arch or the chin collapses at full gape.
    let corners = 1.-smoothstep(11.,29.,x);
    let raise = (2.2+3.9*smoothstep(0.,.38,snarl)+4.9*snarl)*sneer*(.43+.57*corners);
    let gape = uruk_gape_mm(snarl,shape);
    let hinge = .69+.31*smoothstep(182.,223.,p.y);
    let drop = gape*hinge*mix(.84+.16*width,.19+.81*corners,muscle);
    let chin = uruk_bell((p.y-202.)/17.)*uruk_bell(x/35.);
    let roll = uruk_bell((p.y-mix(239.,227.,lower))/4.4);
    return front*vec3f(.102*p.x*muscle*(1.-smoothstep(22.,43.,x)),
        mix(raise,-drop,lower),-4.1*chin+width*muscle*(2.25*roll-4.4));
}

fn uruk_skin_position(p: vec3f, lower: f32, exterior: bool, snarl: f32, shape: UrukShape) -> vec3f {
    let x = sqrt(p.x*p.x+.4);
    let side = p.x/x;
    let anterior = smoothstep(66.,103.,p.z);
    var q = p+uruk_snarl(p,lower,snarl,shape);
    q += anterior*(uruk_brow(p,x,side,snarl,shape)+uruk_nose(p,x,snarl,shape)
                    +uruk_cheek(p,x,side,snarl));
    let gonion = uruk_bell((x-65.)/22.)*uruk_bell((p.y-208.)/19.)*smoothstep(5.,55.,p.z);
    let jaw = uruk_bell((p.y-191.)/16.)*smoothstep(70.,105.,p.z);
    let taper = .119*p.x*uruk_bell((p.y-211.)/49.)*smoothstep(18.,68.,x);
    let plane = smoothstep(52.,81.,x)*smoothstep(23.,57.,p.z)*uruk_bell((p.y-274.)/21.);
    q += vec3f(side*(2.6*gonion+.059*x*jaw-4.4*plane)-taper,-2.1*gonion,1.6*jaw);
    let pinch = uruk_bell((x-21.)/7.)*uruk_bell((p.y-232.)/10.)
              *(.65+.35*snarl)*smoothstep(94.,116.,p.z);
    q += vec3f(-1.7*side,.8+1.55*side,1.4)*pinch;
    // The posterior angle of the mandible shares the neck's Z range.
    // End the cord dilation below it to keep a distinct jaw silhouette.
    let neck = (1.-smoothstep(171.,213.,p.y))*(1.-smoothstep(68.,110.,p.z));
    let scm = uruk_bell((x-31.-.46*(p.y-162.))/8.)*smoothstep(20.,56.,p.z);
    let tendon = uruk_bell((x-12.-.08*(p.y-178.))/4.7);
    let cord = shape.neck_gain+.044*smoothstep(164.,184.,p.y);
    q += neck*vec3f(cord*p.x,0,cord*p.z+7.5*scm+2.1*tendon);
    if exterior && abs(x-31.)<19. && abs(p.y-302.)<18. && p.z>88. {
        q = shpm_globe_guard_mm(q,uruk_eye_center(p.x>0.,shape),14.60,8.98,7.242,.15);
    }
    return q;
}
