// Local metres, Y up. A stone is cut by planes, recessed along a partly
// cemented bed, then tilted. The same bed can guide mineral and root placement.
// Form 0 is the reference ellipsoid, 1 the cleaved block, 2 the weathered face,
// 3 the broken outcrop with opposed fracture walls and chipped bedding.
// Profile check at seed 17, radii (.86,.48,.63), res 80, face 1 centre:
// opening 1, fill 0. Z goes from .6494 m at form 1 to .4614 m at form 2.
struct BedrockVertex { p: vec3f, n: vec3f }

fn br_key(seed: u32) -> vec4f {
    var h = (seed ^ (seed >> 16u)) * 0x7feb352du;
    h = (h ^ (h >> 15u)) * 0x846ca68bu;
    return unpack4x8unorm(h ^ (h >> 16u)) - .5;
}

// Keep the gradient in xyz and the value in w. Differentiating each cut once
// avoids a four-neighbour shape evaluation and keeps normals equal at chart edges.
fn br_plane(p: vec3f, axis: vec3f) -> vec4f {
    return vec4f(axis, dot(axis,p));
}

fn br_wave(p: vec3f, axis: vec3f, phase: f32) -> vec4f {
    let a = dot(axis,p) + phase;
    return vec4f(axis * cos(a), sin(a));
}

fn br_mul(a: vec4f, b: vec4f) -> vec4f {
    return vec4f(a.xyz*b.w + b.xyz*a.w, a.w*b.w);
}

fn br_ramp(a: vec4f, low: f32, high: f32) -> vec4f {
    let t = clamp((a.w-low)/(high-low),0.,1.);
    return vec4f(a.xyz * (6.*t*(1.-t)/(high-low)), t*t*(3.-2.*t));
}

fn br_bevel(a: vec4f, b: vec4f, width: f32) -> vec4f {
    let u = clamp(.5+.5*(a.w-b.w)/width,0.,1.);
    let c = mix(b,a,u);
    return vec4f(c.xyz, c.w + width*u*(1.-u));
}

// The reciprocal of the largest plane projection gives the distance to the
// block along a unit ray. A bounded bevel softens corners without bowing flats.
fn br_block(d: vec3f, key: vec4f, age: f32, detail: f32) -> vec4f {
    let hand = vec3f(select(-1.,1.,key.x>=0.),1.,select(-1.,1.,key.z>=0.));
    let q = d*hand;
    let k = .068 + .066*age + .147*(1.-detail);
    let x = br_bevel(br_plane(q,vec3f(1.,.08+.225*key.z,.18+.29*key.w)),
                     br_plane(q,vec3f(-1.,.01+.295*key.x,.108-.154*key.z)),k);
    let z = br_bevel(br_plane(q,vec3f(.071+.22*key.w,-.084+.18*key.y,.986-.108*key.z)),
                     br_plane(q,vec3f(-.13+.21*key.x,.145+.19*key.w,-1.03)),k);
    let y = br_bevel(br_plane(q,vec3f(-.076+.22*key.y,1.+.13*key.z,.077+.16*key.w)),
                     br_plane(q,vec3f(-.032+.19*key.z,-1.071,.053+.132*key.x)),k);
    var b = br_bevel(br_bevel(x,z,k),y,k);
    // Cross joints, followed by the inclined planes that break the shoulders.
    b = br_bevel(b,br_plane(q,vec3f(.855,.15+.15*key.z,.465+.22*key.w)),k);
    b = br_bevel(b,br_plane(q,vec3f(-.54+.16*key.x,.088-.185*key.y,.792)),k);
    b = br_bevel(b,br_plane(q,vec3f(.631,-.16,-.722+.26*key.y)),k);
    b = br_bevel(b,br_plane(q,vec3f(-.697,-.035,-.714-.23*key.w)),k);
    b = br_bevel(b,br_plane(q,vec3f(.645,.745+.14*key.x,-.147+.31*key.z)),k);
    b = br_bevel(b,br_plane(q,vec3f(-.61,.725+.28*key.y,.125-.245*key.w)),k);
    b = br_bevel(b,br_plane(q,vec3f(.076-.31*key.x,.591+.32*key.w,.723+.041*key.y)),k);
    b = br_bevel(b,br_plane(q,vec3f(.073,.68+.20*key.y,-.817)),k);
    b = br_bevel(b,br_plane(q,vec3f(-.12,-.733,.73)),k);
    b = br_bevel(b,br_plane(q,vec3f(.55,-.595,.354)),k);
    b = br_bevel(b,br_plane(q,vec3f(-.46,-.705,-.49)),k);

    // A flake has come away from one edge of the crown. The two banks are
    // still planes. A smaller break follows the harder part of the same rib.
    let scar = br_plane(q,vec3f(.79,.11,-.42)) + .038*br_wave(q,vec3f(4.,1.,11.),key.w*5.);
    let flap = br_ramp(br_plane(q,vec3f(0,1,0)),.28,.73);
    let chip = br_mul(br_ramp(scar,.347,.503),flap);
    let fault = br_wave(q,vec3f(3.8,5.7,-1.1),key.x*7.);
    let fabric = br_wave(q,vec3f(-5.11,9.8,4.16),key.y*9.);
    let grain = br_wave(q,vec3f(12.8,3.41,13.63),key.w*13.);
    let flake = br_wave(q,vec3f(4.34,24.2,-8.3),key.z*6.);
    b += age*(.029*fault + .016*fabric + detail*(.107*chip + .014*br_mul(grain,flake)));
    return vec4f(b.xyz*hand,b.w);
}

// Height of the tilted bed in local metres and its XZ gradient. A vertical
// shear leaves the original joint ordinate recoverable after the stone erodes.
fn br_bed(xz: vec2f, radii: vec3f, key: vec4f) -> vec4f {
    let p = vec3f(xz.x,0.,xz.y)/radii;
    let warp = .026*br_wave(p,vec3f(2.1,0.,3.1),2.3*key.z)
             + .011*br_wave(p,vec3f(-5.62,0.,2.84),2.1*key.w)
             + .0048*br_wave(p,vec3f(10.43,0.,-9.93),4.3*key.y);
    let dip = vec2f(.116,-.064);
    let slope = dip + radii.y*warp.xz/radii.xz;
    return vec4f(slope.x,0.,slope.y,dot(dip,xz)+radii.y*(.045+warp.w));
}

struct br_fault_state { opening: vec4f, filling: vec4f, wear: vec4f }

// s is (horizontal bearing X, height above the bed in half-heights, bearing Z).
// A transverse cut preserves bearing, so pigment and shape agree after erosion.
fn br_fault(s: vec3f, key: vec4f) -> br_fault_state {
    let split = .38*br_wave(s,vec3f(3.86,0.,1.56),1.63*key.y)
              + .19*br_wave(s,vec3f(-4.14,0.,7.2),3.73*key.z)
              + .054*br_wave(s,vec3f(14.4,0.,-.35),1.57+key.w);
    let deposit = .32*br_wave(s,vec3f(3.29,0.,-2.17),2.71*key.z)
                + .21*br_wave(s,vec3f(8.1,0.,3.8),4.13*key.y);
    let wear = vec4f(0.,0.,0.,.55)
             + .21*br_wave(s,vec3f(-2.336,0.,.647),3.6*key.w)
             + .16*br_wave(s,vec3f(4.71,0.,2.64),4.52*key.y)
             + .05*br_ramp(br_plane(s,vec3f(0,1,0)),.6,-.7);
    let opening = vec4f(0.,0.,0.,.08)+.92*br_ramp(split,-.30,.29);
    return br_fault_state(opening,br_ramp(deposit,-.32,.35),wear);
}

// x is the first-order signed distance in metres, positive above the seam.
// y, z, w are respectively the opening envelope, calcite fill and exposure.
fn bedrock_joint(p: vec3f, radii: vec3f, seed: u32) -> vec4f {
    let key = br_key(seed);
    let bed = br_bed(p.xz,radii,key);
    let h = p.y-bed.w;
    let q = p.xz/radii.xz;
    let bearing = q*inverseSqrt(max(.000001,dot(q,q)));
    let fault = br_fault(vec3f(bearing.x,h/radii.y,bearing.y),key);
    let dist = h*inverseSqrt(1.+dot(bed.xz,bed.xz));
    return vec4f(dist,fault.opening.w,fault.filling.w,fault.wear.w);
}

fn br_recess(s: vec3f, key: vec4f, detail: f32) -> vec4f {
    let joint = br_fault(s,key);
    let y = br_plane(s,vec3f(0,1,0));
    let breakage = br_wave(s,vec3f(11.12,0.,6.63),key.w*9.);
    // Soft lower bed, resistant upper lip. Filled segments project beyond
    // the adjacent empty slots, and the slot pinches out around the flank.
    let floor_gate = br_ramp(y+.072*joint.opening+.028*breakage,-.225,-.076);
    let roof_gate = br_ramp(y-.055*joint.opening+.018*breakage,.112,.002);
    let open_bed = br_mul(joint.opening,vec4f(0,0,0,1)-.91*joint.filling);
    let eroded = br_mul(open_bed,vec4f(0.,0.,0.,.70)+.30*joint.wear);
    let cave = br_mul(br_mul(floor_gate,roof_gate),eroded);

    // Pinched remnants of two adjacent beds terminate on opposite sides.
    let low = br_plane(s,vec3f(-.106,1.,.044)) + .026*breakage;
    let foot = br_mul(br_ramp(low,-.575,-.48),br_ramp(low,-.36,-.45));
    let lower = br_mul(foot,br_ramp(br_plane(s,vec3f(-1.,0.,.16)),.35,.92));
    let high = br_plane(s,vec3f(.131,1.,-.046)) + .020*breakage;
    let ledge = br_mul(br_ramp(high,.31,.42),br_ramp(high,.55,.47));
    let upper = br_mul(ledge,br_ramp(br_plane(s,vec3f(1.,0.,.27)),.04,.82));

    // A younger oblique joint intersects the upper ledge. Both ends arrest.
    let seam = br_plane(s,vec3f(1.,.212,-.47))
             + .029*br_wave(s,vec3f(5.7,-8.2,0.),key.x*4.);
    let slot = br_mul(br_ramp(seam,-.152,-.026),br_ramp(seam,.127,.015));
    let tips = br_mul(br_ramp(y,-.36,-.053),br_ramp(y,.66,.42));
    let crack = br_mul(tips,slot);
    return (.094+.196*detail)*cave + detail*(.083*lower+.105*upper+.136*crack);
}

// Use the corner order and mixer of planet/continuum_surface. Interpolate
// heights linearly in each tetrahedron so each fresh chip has a plane normal.
// Each result lies in [-1,1] even where a crack crosses a tetrahedron edge.
fn br_chips(p: vec3f, frame: mat3x3f, offset: vec3f) -> vec4f {
    let x = frame*p + offset;
    let q = x + dot(x,vec3f(1./3.));
    let f = fract(q);
    let ahead = vec3f(step(f.y,f.x),step(f.z,f.y),1.-step(f.z,f.x));
    let a = min(ahead,1.-ahead.zxy);
    let b = max(ahead,1.-ahead.zxy);
    let stride = vec3u(1u,0x9e3779b9u,0x85ebca6bu);
    let base = dot(bitcast<vec3u>(vec3i(floor(q))),stride);
    var h = base + vec4u(0u,dot(vec3u(a),stride),dot(vec3u(b),stride),0x24234425u);
    h = (h ^ (h >> vec4u(16))) * 0x7feb352du;
    h = (h ^ (h >> vec4u(15))) * 0x846ca68bu;
    let z = vec4f(h >> vec4u(8)) * (2./16777216.) - 1.;
    let g = (z.y-z.x)*a + (z.z-z.y)*(b-a) + (z.w-z.z)*(1.-b);
    return vec4f((g+dot(g,vec3f(1./3.)))*frame,z.x+dot(g,f));
}

// Two blocks cut back to the same fracture. In reciprocal radius, clipping
// a block takes the larger support and the first surface seen takes the smaller.
// Independent flank inclinations leave an offset step when the slot closes.
fn br_split(a: vec4f, b: vec4f, trace: vec4f, depth: vec4f, k: f32) -> vec4f {
    let root = .5*(a+b) + depth;
    let left = br_bevel(a,root+2.82*trace,k);
    let right = br_bevel(b,root-1.91*trace,k);
    return -br_bevel(-left,-right,.64*k);
}

fn br_outcrop(d: vec3f, key: vec4f, fresh: f32, scale: f32, detail: f32) -> vec4f {
    let hand = vec3f(select(-1.,1.,key.y<=0.),1.,select(-1.,1.,key.z>=0.));
    let p = d*hand;
    let k = .014 + .095*(1.-fresh) + .047*(1.-scale);
    // One foot holds the three broken crowns together. Opposing side
    // planes set the span, truncated by oblique cuts around the perimeter.
    var foot = br_bevel(br_plane(p,vec3f(-.98+.24*key.w,.31*key.y,.11+.35*key.z)),
                        br_plane(p,vec3f(.959+.24*key.w,.12-.27*key.y,.13+.19*key.x)),k);
    foot = br_bevel(foot,br_plane(p,vec3f(.07+.35*key.x,-1.08,.16*key.z)),k);
    foot = br_bevel(foot,br_plane(p,vec3f(-.08+.4*key.w,.17+.26*key.x,-1.+.22*key.y)),k);
    foot = br_bevel(foot,br_plane(p,vec3f(-.721,-.44+.41*key.z,-.578)),k);
    foot = br_bevel(foot,br_plane(p,vec3f(.632+.24*key.x,-.12,-.72)),k);
    foot = br_bevel(foot,br_plane(p,vec3f(.11,.623-.31*key.z,-.806)),k);
    foot = br_bevel(foot,br_plane(p,vec3f(-.24,-.76,.597+.21*key.w)),k);
    foot = br_bevel(foot,br_plane(p,vec3f(.61,-.485,.423-.29*key.y)),k);

    var wall = br_bevel(br_plane(p,vec3f(-.17+.25*key.y,-.127,.903+.23*key.z)),
                        br_plane(p,vec3f(-.094+.37*key.z,1.06+.16*key.x,.067+.14*key.w)),k);
    wall = br_bevel(wall,br_plane(p,vec3f(.027+.19*key.z,.533,.713-.22*key.w)),k);
    wall = br_bevel(wall,br_plane(p,vec3f(-.35,.671,.513+.32*key.y)),k);
    var spur = br_bevel(br_plane(p,vec3f(-.119+.19*key.x,.151+.31*key.y,1.065-.18*key.w)),
                        br_plane(p,vec3f(.126+.21*key.x,.905+.145*key.y,-.098)),k);
    spur = br_bevel(spur,br_plane(p,vec3f(.496+.11*key.w,.62+.231*key.x,.278)),k);
    spur = br_bevel(spur,br_plane(p,vec3f(.784,.033+.4*key.w,.463)),k);
    var flake = br_bevel(br_plane(p,vec3f(.12,.083,1.018-.25*key.w)),
                         br_plane(p,vec3f(-.365,.88,-.145+.28*key.y)),k);
    flake = br_bevel(flake,br_plane(p,vec3f(-.802-.243*key.z,.293,.421+.191*key.y)),k);

    // Three chip sizes. Keep the largest in small stones and stop introducing
    // sharper facets once the sample grid can no longer resolve their faces.
    let coarse = br_chips(p,mat3x3f(3.2,-.62,-1.46,.38,4.71,-.61,1.1,.88,3.6),19.*key.xyz);
    var mid = vec4f(0.);
    var grit = vec4f(0.);
    if scale>0. {
        mid = scale*br_chips(p,mat3x3f(7.12,1.35,5.21,-1.43,10.8,.07,-5.67,-.31,7.81),31.*key.yzw);
    }
    if detail>0. {
        grit = detail*br_chips(p,mat3x3f(-11.25,.71,9.25,2.81,16.21,2.64,8.67,2.73,12.81),51.*key.wxy);
    }
    let sharp = (.28+.72*scale)*fresh;
    let offset = .046*coarse + .02*mid;
    let cross_cut = br_plane(p,vec3f(-1.,-.14-.67*key.x,-.47+.22*key.w)) + offset;
    let cross_gap = br_ramp(br_plane(p,vec3f(.1,-1.,.24))+.32*coarse,-.68,.3);
    let west = br_split(wall,flake,(.21+.79*scale)*cross_cut,sharp*(.123*cross_gap+.058*mid),k);
    let kink = br_bevel(br_plane(p,vec3f(-.28,.29,-.135)),vec4f(0.),.036);
    let fault = br_plane(p,vec3f(1.,.12-.7*key.y,-.082-.56*key.x))-kink-offset;
    let gap = br_ramp(br_plane(p,vec3f(.34,1.,.55))-.23*coarse,-.34,.79);
    let cap = br_split(west,spur,(.25+.91*scale)*fault,sharp*(.199*gap+.088*coarse+.051*grit),k);
    let chips = (.019+.022*scale)*coarse + .018*mid + .009*grit;
    let hull = br_bevel(foot,cap,k) + (.44+.56*fresh)*chips;
    let h = br_bevel(hull,vec4f(0.,0.,0.,.655),.022);
    return vec4f(h.xyz*hand,h.w);
}

// A pair of chisel faces meet at the bed. Break their rim into short plates.
fn br_gouge(t: vec4f, rim: vec4f) -> vec4f {
    return br_bevel(vec4f(0.,0.,0.,1.)+rim-br_bevel(t,-1.53*t,.19),vec4f(0.),.164);
}

fn br_spall(s: vec3f, key: vec4f, fresh: f32, scale: f32, detail: f32) -> vec4f {
    let joint = br_fault(s,key);
    let tooth = br_chips(s,mat3x3f(6.53,.81,-2.86,-1.3,8.2,-1.85,2.91,1.78,6.22),23.*key.zxw);
    let y = br_plane(s,vec3f(0,1,0));
    let slot = br_gouge((8.+5.5*detail)*y,.49*tooth);
    let open = br_mul(joint.opening,vec4f(0,0,0,1)-.91*joint.filling);
    let wear = br_mul(open,vec4f(0,0,0,.64)+.36*joint.wear);
    var cut = .125*br_mul(slot,wear);

    // Two bedding planes daylight on different flanks. A transverse impact
    // has taken a four-sided chip from just one edge of the principal seam.
    let lower = br_plane(s,vec3f(.125,1.,-.068)) + vec4f(0,0,0,.315) + .031*tooth;
    let upper = br_plane(s,vec3f(.078,1.,-.07)) - vec4f(0,0,0,.367) - .024*tooth;
    let bank = br_plane(s,vec3f(.92,0.,.13)) + .29*tooth;
    cut += .068*br_mul(br_gouge(10.1*lower,-.38*tooth),br_ramp(bank,.17,-.62));
    cut += .089*br_mul(br_gouge(11.8*upper,.46*tooth),br_ramp(bank,-.43,.54));
    let u = br_plane(s,vec3f(1.,.63,.32+.29*key.y)) + .042*tooth;
    let v = br_plane(s,vec3f(-.34,1.,-.055)) - .057*tooth;
    let pit = br_bevel(br_bevel(1.7*u,-1.25*u,.023),br_bevel(1.1*v,-1.6*v,.025),.015);
    cut += .74*br_bevel(vec4f(0,0,0,.195)-pit,vec4f(0.),.025);
    // Even summing all four peak depths gives < .56. The radius multiplier
    // is positive, so the bearing and the original bed elevation survive.
    return scale*(.41+.59*fresh)*cut;
}

fn br_corner(face: u32, ij: vec2u, res: u32, radii: vec3f, key: vec4f, form: f32) -> BedrockVertex {
    // Integer centring makes opposing chart orders meet bit for bit.
    let uv = vec2f(2*vec2i(ij)-vec2i(i32(res)))/f32(res);
    var a: vec3f;
    switch face {
        case 0u: { a = vec3f(uv.x,1.,-uv.y); }  // top
        case 1u: { a = vec3f(uv.x,uv.y,1.); }   // front
        case 2u: { a = vec3f(1.,uv.y,-uv.x); }  // right
        case 3u: { a = vec3f(-uv.x,uv.y,-1.); } // back
        case 4u: { a = vec3f(-1.,uv.y,uv.x); }  // left
        default: { a = vec3f(uv.x,-1.,uv.y); }  // bottom
    }
    let d = normalize(a);
    let cleave = clamp(form,0.,1.);
    let age = clamp(form-1.,0.,1.);
    let detail = smoothstep(9.,54.,f32(res));
    let split = clamp(form-2.,0.,1.);
    let scale = smoothstep(7.,32.,f32(res));
    let fresh = .21+.79*smoothstep(-.47,.35,key.x-.3*key.w);
    var hull: vec4f;
    if split<1. { hull = br_block(d,key,age,detail); }
    if split>0. { hull = mix(hull,br_outcrop(d,key,fresh,scale,detail),split); }
    let g = mix(1.,hull.w,cleave);
    let q = d/g;
    // Homogeneous extension of the directional support, |x| g(x/|x|).
    let grad = hull.xyz*cleave;
    var n = grad + d*(g-dot(grad,d));
    var p = q;
    if age>0. && q.y>-.72 && q.y<.74 && (split<1. || scale>0.) {
        let inv_r = inverseSqrt(max(.000001,dot(q.xz,q.xz)));
        let az = q.xz*inv_r;
        let s = vec3f(az.x,q.y,az.y);
        var e: vec4f;
        if split<1. { e = age*br_recess(s,key,detail); }
        if split>0. { e = mix(e,br_spall(s,key,fresh,scale,detail),split); }
        let f = 1.-e.w;
        let lateral = (e.xz-az*dot(az,e.xz))*inv_r;
        // Radius scales by f(angle,y)>0. Since the displacement leaves angle
        // and y fixed, the inverse-transpose correction has denominator f.
        let rise = dot(q.xz,n.xz)/f;
        n = (n+rise*vec3f(lateral.x,e.y,lateral.y))/vec3f(f,1.,f);
        p = q*vec3f(f,1.,f);
    }
    p *= radii;
    n /= radii;
    let bed = cleave*br_bed(p.xz,radii,key);
    p.y += bed.w;
    n -= n.y*bed.xyz;
    return BedrockVertex(p,normalize(n));
}

// Exactly 36*res*res vertices, res >= 1. Each cell splits along 00–11.
fn bedrock_vertex(i: u32, res: u32, radii: vec3f, seed: u32, form: f32) -> BedrockVertex {
    let cell = i/6u;
    let v = i%6u;
    let corner = vec2u(u32(v==1u || v==2u || v==4u),u32(v==2u || v>=4u));
    let ij = vec2u(cell%res,(cell/res)%res)+corner;
    return br_corner(cell/(res*res),ij,res,radii,br_key(seed),form);
}

// Plant roots use exactly the submitted triangle, including on an undercut.
// Re-evaluating the continuous function between corners can leave roots in air.
fn bedrock_anchor(face: u32, uv: vec2f, res: u32, radii: vec3f, seed: u32, form: f32) -> BedrockVertex {
    let st = clamp(uv,vec2f(0.),vec2f(1.))*f32(res);
    let ij = min(vec2u(st),vec2u(res-1u));
    let t = st-vec2f(ij);
    let key = br_key(seed);
    let b = select(vec2u(1,0),vec2u(0,1),t.y>t.x);
    let v0 = br_corner(face,ij,res,radii,key,form);
    let v1 = br_corner(face,ij+b,res,radii,key,form);
    let v2 = br_corner(face,ij+vec2u(1),res,radii,key,form);
    let w = vec3f(1.-max(t.x,t.y),abs(t.x-t.y),min(t.x,t.y));
    let p = w.x*v0.p + w.y*v1.p + w.z*v2.p;
    let n = w.x*v0.n + w.y*v1.n + w.z*v2.n;
    return BedrockVertex(p,normalize(n));
}
