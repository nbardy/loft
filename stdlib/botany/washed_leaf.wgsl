// Include cuticle.wgsl and its prerequisites first. Two-sided fallen leaf
// with petiole. Kind 22. Supply a contact point, unit support normal, tip
// heading, length in metres and saturation in [0,1]. Use the same saturation
// for the skin. Moving the frame carries the entire leaf with a ripple.
const WL_VERTICES = 384u;

// Tone survives the eight-bit plant chart, so the two passes can recover
// exactly the same silhouette, interrupted lateral veins and bite locations.
fn wl_traits(tone:f32)->vec4f {
    var h = u32(round(tone*255.))+673u;
    h = (h^(h>>16u))*0x7feb352du;
    h = (h^(h>>15u))*0x846ca68bu;
    return unpack4x8unorm(h^(h>>16u));
}

// Vein phase and its derivative across and along the midrib, in units
// of leaf length. The stagger sends adjacent ribs to opposite margins.
fn wl_phase(x:f32, s:f32, k:vec4f)->vec3f {
    let r = sqrt(x*x+1./16384.);
    let a = 7.64*s+us_tau*k.z;
    let count = 4.14+1.65*k.y;
    let pitch = .79-.36*s;
    let wave = count*(s-pitch*r)+1.07*x+.126*sin(a)+k.w;
    return vec3f(wave,1.07-count*pitch*x/r,count*(1.+.36*r)+.96264*cos(a));
}

// Width and lost fraction of one margin. The deeper cuts land on sampled
// rows, so a missing lobe shows up in the silhouette and the shadow.
fn wl_edge(s:f32, side:f32, age:f32, k:vec4f)->vec2f {
    let t = saturate((s-.125)/.875);
    let end = sqrt(max(0.,4.*t*(1.-t)));
    let spear = end*(.91+.34*(k.z-.5)*(1.-2.*t))*(1.-.61*smoothstep(.68,1.,t));
    let broad = .118+.147*k.x;
    let phase = wl_phase(side*.78*broad*spear,s,k).x;
    let cleft = .5-.5*cos(us_tau*phase);
    let lobes = 1.-(.061+.43*smoothstep(.22,.87,k.x))*cleft*cleft;
    let bitten = select(-1.,1.,k.y>.5);
    let notch = max(0.,1.-abs(s*16.-(4.+floor(10.*k.z))));
    let split = max(0.,1.-.81*abs(s*16.-(6.+floor(9.*k.w))));
    let harm = select(.58*split*age*age,(.13+.61*age)*notch,side==bitten);
    let stem = mix(.0068,.0018,s);
    let width = stem+(broad-stem)*spear*lobes*(1.+.133*side*(k.y-.5));
    return vec2f(min(broad,width)*(1.-harm),harm);
}

fn washed_leaf_vertex(i:u32, seed:u32, contact:vec3f, n:vec3f, heading:vec3f,
                      length_m:f32, wet:f32)->UnderstoryVertex {
    let grid = vec2f(vec2u((i/6u)%4u,i/24u))+us_corner(i);
    let u = .5*grid.x-1.;
    let s = grid.y/16.;
    let q = s-.5;
    let a = us_random(seed+181u);
    let age = round(255.*(.045+.92*mix(a,sqrt(a),.45)))/255.;
    let tone = round(255.*us_random(seed+311u))/255.;
    let k = wl_traits(tone);
    let x = u*wl_edge(s,sign(u),age,k).x;
    let arc = (.55*(k.w-.5)+.41*(k.y-.5)*q)*q*q;
    let bend = (1.10*(k.w-.5)+1.23*(k.y-.5)*q)*q;

    // A graph over the supporting tangent plane. Every height is nonnegative.
    // Both derivatives vanish at the middle contact, including during soaking.
    let furrow = sqrt(x*x+1./16384.);
    let phase = wl_phase(x,s,k);
    let crease = .124+.106*k.y+.052*cos(us_tau*phase.x);
    let tilt = -.052*us_tau*sin(us_tau*phase.x)*phase.yz;
    let wing = furrow-1./128.;
    let hand = select(-1.,1.,k.x>.5);
    let a0 = 10.43*s+us_tau*k.z;
    let fold = max(0.,hand*x-.072-.032*sin(a0));
    let roll = 1.31+2.84*age;
    let tip = max(0.,q-.186);
    let rise = .062+.163*k.w;
    let curl = .117+.69*k.z;
    let weight = (.54+.57*age)*(1.-.82*saturate(wet));
    let h = weight*(rise*q*q+curl*tip*tip+crease*wing+roll*fold*fold);
    let dx = crease*x/furrow+tilt.x*wing+2.*roll*fold*hand;
    let ds = 2.*(rise*q+curl*tip)+tilt.y*wing-2.*roll*fold*.032*10.43*cos(a0);
    var forward = heading-n*dot(n,heading);
    if dot(forward,forward)<1.e-8 {
        let ref_axis = select(us_up,vec3f(1,0,0),abs(n.y)>.9);
        forward = ref_axis-n*dot(n,ref_axis);
    }
    forward = normalize(forward);
    let across = cross(forward,n);
    let p = contact+length_m*(forward*q+across*(arc+x)+n*h);
    let normal = normalize(n-weight*(across*dx+forward*(ds-bend*dx)));
    // Store the uncut blade coordinates. A torn edge interrupts a vein
    // instead of pulling the whole vein network into the notch.
    let uv = vec2f(.5+.5*x/(.118+.147*k.x),s);
    return UnderstoryVertex(p,normal,uv,22.,age,tone);
}

// As in cuticle, du = fwidth(uv). Subtract the tangent-space slope from
// the visible normal on either side. Film weights the wet dielectric lobe.
fn washed_leaf_skin(uv:vec2f, age:f32, tone:f32, du:vec2f, underside:bool, wet:f32)->Cuticle {
    let k = wl_traits(tone);
    let key = u32(round(255.*tone))+u32(round(255.*age))*557u;
    let span = 2.*(.118+.147*k.x);
    let p = vec2f((uv.x-.5)*span,uv.y);
    let s = p.y;
    let r = abs(p.x);
    let footprint = vec2f(span,1.)*du;
    let pixel = max(footprint.x,footprint.y);
    // Follow the actual piecewise linear mesh margin, including breaks.
    let row = min(15.,floor(s*16.));
    let a = wl_edge(row/16.,sign(p.x),age,k);
    let b = wl_edge((row+1.)/16.,sign(p.x),age,k);
    let edge = mix(a,b,s*16.-row);
    let edge_fp = footprint.x+16.*abs(b.x-a.x)*footprint.y;
    let inv = inverseSqrt(.013*.013+edge_fp*edge_fp/12.);
    let dist = (edge.x-r)*inv;
    let margin = .013*inv*exp(-.5*dist*dist)*smoothstep(.122,.24,s);

    let stain = cu_field(p,7.1,pixel,key+103u);
    let spot = cu_field(p,19.6,pixel,key+17u);
    let flakes = cu_field(p,87.,pixel,key+523u);
    let warp = .037*vec3f(spot.x,19.6*spot.yz);
    let phase = wl_phase(p.x,s,k)+warp;
    let main = cu_rib(p.x,vec2f(1,0),.0069-.0049*s,footprint);
    let rib = cu_rib(phase.x,phase.yz,.033-.014*s,footprint);
    let t = saturate((r-.021)/.118);
    let fork = .47*t*t*(3.-2.*t);
    let split = vec2f(2.82*t*(1.-t)*sign(p.x)/.118,0.);
    let child = cu_rib(phase.x-fork,phase.yz-split,.016,footprint);
    let side = smoothstep(.006,.036,r)*smoothstep(.12,.21,s);
    let ribs = side*((1.-.53*fork)*rib+fork*child);
    let loops = cu_areoles(p,footprint,warp,key+241u);
    let injury = cu_lesion(p,pixel,age,margin,flakes.x,key+611u);
    let dead = saturate(injury.x+.84*edge.y*margin+.16*margin*age);
    let vein = saturate(main.x+.79*(1.-dead)*ribs.x);

    // Senescence propagates in patches between veins. Exposed cut edges
    // turn brown first, with the central fibre remaining pale longest.
    let rot = saturate(age+.164*stain.x+.088*spot.x+.131*margin-.093*vein);
    let green = mix(vec3f(.018,.063,.009),vec3f(.103,.186,.023),k.y);
    let gold = mix(vec3f(.31,.136,.014),vec3f(.476,.273,.031),k.z);
    let rust = mix(vec3f(.211,.039,.008),vec3f(.385,.096,.011),k.w);
    var body = mix(green,gold,smoothstep(.215,.467,rot));
    body = mix(body,rust,smoothstep(.424,.694,rot));
    body = mix(body,vec3f(.061,.021,.006),smoothstep(.685,.972,rot));
    let straw = mix(vec3f(.163,.217,.041),vec3f(.449,.212,.066),rot);
    body = mix(body,straw,.56*vein+.29*injury.y);
    body = mix(body,vec3f(.038,.013,.004),dead);
    let water = saturate(wet);
    let shine = saturate(water*(.71-.29*rot+.19*spot.x+.17*vein)*(1.-dead));
    let mottling = clamp(1.+.139*spot.x+.174*loops.x+.097*flakes.x,.61,1.38);
    body *= mottling*(1.-.31*water)*select(1.,.86,underside);
    let flux = mix(vec3f(.039,.081,.008),vec3f(.139,.043,.006),smoothstep(.17,.58,rot));
    let through = flux*(1.-.76*vein)*(1.-.78*dead)*(1.-.66*rot);
    let grain = .043*stain.yz+.058*spot.yz+.073*flakes.yz;
    let tooth = .49*main.yz+.294*ribs.yz+.82*loops.yz+injury.zw;
    let slope = select(1.,-1.,underside)*grain+select(1.,1.19,underside)*tooth;
    let loss = .58471*dot(vec3f(.043*.043,.058*.058,.073*.073),vec3f(stain.w,spot.w,flakes.w));
    let dry = .524+.194*rot+.088*dead-.094*water;
    let broad = sqrt(sqrt(dry*dry*dry*dry+loss));
    return Cuticle(UnderstoryLeaf(body,through,broad,vein),slope,shine);
}
