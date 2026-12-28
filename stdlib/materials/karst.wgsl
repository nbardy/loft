// Weathered limestone. Positions, footprint, water clearance and relief are
// in metres. The enclosing form supplies its main bedding joint as
// (signed distance, strength, fraction filled with calcite, exposed wear).
// Positive distance is uphill. Use a local +Y-up frame for all queries.
struct Karst {
    albedo: vec3f,
    normal: vec3f,
    rough: f32,
    cavity: f32,
    coat: f32,
    height: f32,
    moss: f32,
}

// One scalar with its resolved surface gradient and the trace of the
// unresolved slope covariance. Scaling the mark by a scales lost by a².
struct km_Mark {
    value: f32,
    grad: vec3f,
    lost: f32,
}

fn km_tangent(v: vec3f, n: vec3f) -> vec3f {
    return v - n * dot(v, n);
}

// Four lattice corners at once. The integer mixer follows noise/value3.
fn km_random(ids: vec4u) -> vec4f {
    var k = (ids ^ (ids >> vec4u(16u))) * 0x7feb352du;
    k = (k ^ (k >> vec4u(15u))) * 0x846ca68bu;
    k = k ^ (k >> vec4u(16u));
    return vec4f(k >> vec4u(8u)) * (2. / 16777216.) - 1.;
}

fn km_address(p: vec3f, seed: u32) -> u32 {
    let v = bitcast<vec3u>(vec3i(floor(p))) * vec3u(0x8da6b343u,0xd8163841u,0xcb1ab31fu);
    return v.x + v.y + v.z + seed;
}

// Centred quintic value field with the analytic gradient in cell units.
fn km_noise(p: vec3f, seed: u32) -> vec4f {
    let k = km_address(p,seed);
    let rows = vec4u(k,k+0x8da6b343u,k,k+0x8da6b343u) + vec4u(0u,0u,0xd8163841u,0xd8163841u);
    let a = km_random(rows);
    let b = km_random(rows + vec4u(0xcb1ab31fu));
    let f = fract(p);
    let t = f*f*f*(10. + f*(6.*f-15.));
    let dt = 30.*f*f*(1.-f)*(1.-f);
    let z = mix(a,b,t.z);
    let y = mix(z.xy,z.zw,t.y);
    let dx = y.y-y.x;
    let dy = mix(z.z-z.x,z.w-z.y,t.x);
    let dz = dot(b-a,vec4f(1.-t.x,t.x,1.-t.x,t.x)*vec4f(1.-t.y,1.-t.y,t.y,t.y));
    return vec4f(mix(y.x,y.y,t.x), dt*vec3f(dx,dy,dz));
}

fn km_band(p: vec3f, n: vec3f, freq: vec3f, seed: u32, fp: f32) -> km_Mark {
    let keep = 1.-smoothstep(.19,.79,fp*max(freq.x,max(freq.y,freq.z)));
    var s = vec4f(0.);
    if keep > 0. { s = keep*km_noise(p*freq+vec3f(.317,.626,.193),seed); }
    // The derivative of the quintic fade has mean square 10/7. Each
    // transverse pair of interpolation weights contributes 181/231.
    // For centred uniform seeds the per-axis moment is 20/21*(181/231)^2.
    let projected = dot(freq*freq,max(vec3f(0.),1.-n*n));
    return km_Mark(s.x,km_tangent(s.yzw*freq,n),.58471454*projected*(1.-keep*keep));
}

// Convolve the vein exp(-d²/(2w²)) with a Gaussian matching the second
// moment of a square pixel. The second slope moment uses the narrower
// *squared* vein. This keeps the bright edge from sparkling in a pullback.
fn km_vein(d: f32, g: vec3f, width: f32, fp: f32) -> km_Mark {
    let metric = dot(g,g);
    let variance = fp*fp*metric/12.;
    let w2 = width*width;
    let a = w2+variance;
    let v = width*inverseSqrt(a)*exp(-.5*d*d/a);
    let mu = -d*v/a;
    let b = w2+2.*variance;
    let moment = width*inverseSqrt(b)*exp(-d*d/b)*(d*d/(b*b)+variance/(w2*b));
    return km_Mark(v,mu*g,metric*max(0.,moment-mu*mu));
}

// A soluble grain leaves an angular socket. Slant the grain inside its
// cell, with support ending before the cell boundary. The same profile
// describes a projecting inclusion where the host dissolved first.
fn km_grain(p: vec3f, n: vec3f, seed: u32, fp: f32) -> km_Mark {
    let pitch = .0083;
    let size = vec3f(.247,.151,.197);
    let keep = 1.-smoothstep(.025,.275,fp/pitch);
    var h = 0.;
    var grad = vec3f(0.);
    if keep > 0. {
        let cell = p/pitch;
        let salt = km_random(vec4u(km_address(cell,seed))+vec4u(29u,109u,599u,1021u));
        let d = fract(cell)-.5-.198*salt.xyz;
        let skew = .388*salt.w;
        let u = vec3f(d.x,d.y+skew*d.x,d.z-.212*d.y)/size;
        let edge = max(0.,1.-dot(u*u,u*u));
        h = edge*edge;
        let j = -8.*edge*u*u*u/(size*pitch);
        grad = km_tangent(vec3f(j.x+skew*j.y,j.y-.212*j.z,j.z),n);
    }
    // Integrating (1-sum(u^4))² over its unit support gives 2.69381,
    // and the squared derivative along each axis integrates to 5.48961.
    // Average the squared shear over a uniform [-.388,.388] distribution.
    let volume = size.x*size.y*size.z;
    let z = n.z-.212*n.y;
    let metric = vec3f(1.-n.x*n.x,1.-n.y*n.y+(.388*.388/3.)*(1.-n.x*n.x),1.+.212*.212-z*z);
    let moment = 5.4896074*volume*dot(metric,1./(size*size))/(pitch*pitch);
    return km_Mark(mix(2.693813*volume,h,keep),keep*grad,max(0.,moment)*(1.-keep*keep));
}

// Shared by root placement and the visible bed. Use the geometric normal
// and broad river level here so a change of LOD cannot move a colony.
fn karst_habitat(p: vec3f, n: vec3f, seed: u32, joint: vec4f, waterline: f32) -> f32 {
    let coarse = km_noise(p*vec3f(4.8,6.9,3.7)+.285,seed+141u).x;
    let colony = km_noise(p*vec3f(16.9,12.8,14.1)-.831,seed+1871u).x;
    let shelf = (joint.x-.049)/.075;
    let ledge = joint.y*exp(-shelf*shelf);
    let foothold = smoothstep(-.185,.42,n.y+.19*ledge+.101*colony);
    let damp = 1.-smoothstep(.15,.74,waterline);
    let scour = smoothstep(-.015,.091,waterline+.016*coarse);
    let soil = .318 + .325*smoothstep(.07,.78,n.y) + .126*damp
             + .177*ledge - .167*joint.w + .34*coarse + .207*colony;
    return foothold*scour*smoothstep(.36,.731,soil);
}

// Stages 0–3 expose the clean substrate, mineral fabric, wetting and moss.
// Coat is an air-side film weight. Cavity attenuates local diffuse fill
// separately from pigment, direct visibility and the dielectric response.
fn karst(p: vec3f, n: vec3f, seed: u32, joint: vec4f, fp: f32,
         waterline: f32, treatment: f32) -> Karst {
    let clean = vec3f(.157,.137,.111);
    if treatment <= 0. { return Karst(clean,n,.8,1.,0.,0.,0.); }
    let detail = clamp(treatment,0.,1.);
    let wetting = clamp(treatment-1.,0.,1.);
    let growth = clamp(treatment-2.,0.,1.);

    // The main seam follows the warped distance on the actual stone. Its
    // slope uses the mean dip of bedrock_joint, held locally constant.
    let along = normalize(vec3f(1.,.116,0.));
    let up = normalize(vec3f(-.116,1.,.064));
    let basis = mat3x3f(along,up,cross(along,up));
    let q = transpose(basis)*p;
    let face = transpose(basis)*n;
    let beds = km_band(q,face,vec3f(5.3,13.4,4.2),seed+31u,fp);
    let rind = km_band(q,face,vec3f(16.8,39.6,19.2),seed+83u,fp);
    let chip = km_band(q,face,vec3f(64.1,103.,74.8),seed+1071u,fp);
    let grit = km_band(q,face,vec3f(461.,634.,527.),seed+923u,fp);
    let salt = km_band(q,face,vec3f(1127.,1390.,1513.),seed+381u,fp);
    let grain = km_grain(q,face,seed+3809u,fp);
    let wear = joint.w;
    let porous = smoothstep(-.39,.42,.74*rind.value+.36*beds.value-.24*wear);
    let grainLift = mix(.00021,-.00049,porous);

    // Where water fills an open joint with harder calcite, the centre
    // rises by 3.6 mm and the vacancy closes. Its lower lip stains first.
    let seam = km_vein(joint.x,km_tangent(vec3f(0.,1.,0.),face),.0041+.0022*wear,fp);
    let coverage = joint.y*seam.value;
    let fill = joint.z;
    let lift = joint.y*mix(-.0028,.0008,fill);
    let fringe = (joint.x+.022)/.026;
    let rust = (1.-fill)*joint.y*exp(-fringe*fringe);

    // Finer veins terminate in the softer beds. Their jitter is bounded
    // well inside half a spacing, where the nearest joint index changes.
    let axis = normalize(vec3f(.872,.46,-.23));
    let s = dot(q,axis);
    let id = i32(round(s/.287));
    let shift = km_random(vec4u(bitcast<u32>(id)+seed)+vec4u(313u,37u,983u,57u));
    let cut = s-.287*f32(id)+.061*shift.x+.016*beds.value+.0034*rind.value+.00071*chip.value;
    let dc = km_tangent(axis,face)+.016*beds.grad+.0034*rind.grad+.00071*chip.grad;
    let vein = km_vein(cut,dc,.00113+.00054*shift.y,fp);
    let bridge = smoothstep(-.31,.45,.61*beds.value-.38*rind.value+.36*shift.z);
    let seamlet = bridge*vein.value;

    let bands = vec3f(beds.value,rind.value,chip.value);
    let hue = smoothstep(-.67,.69,dot(bands,vec3f(.78,.41,.093)));
    var body = mix(vec3f(.083,.083,.077),vec3f(.213,.181,.137),hue);
    let iron = smoothstep(.18,.69,.53*beds.value-.62*rind.value+.21*chip.value);
    body = mix(body,vec3f(.209,.108,.044),.26*iron+.43*rust);
    let calcite = vec3f(.406,.354,.272)*(.982+.105*chip.value+.071*grit.value);
    body = mix(body,calcite,.58*seamlet);
    body = mix(body,calcite,coverage*fill);
    body = mix(body,calcite,.26*(1.-porous)*grain.value);
    body *= 1.+.091*chip.value+.067*grit.value+.034*salt.value;
    var cavity = mix(1.-.43*porous*grain.value,.50+.50*fill,coverage);
    var rough = mix(.811+.061*porous-.084*wear,.57,clamp(coverage*fill+.63*seamlet,0.,1.));

    // Porous wall stone holds a stain above the continuous film. Narrow
    // trickles persist further below the opening than above it.
    let streak = km_noise(p*vec3f(19.,3.2,14.3)+.551,seed+193u).x;
    let tide = waterline-.037*porous-.018*streak;
    let capillary = 1.-smoothstep(.025,.212,tide);
    let trace = 1.-smoothstep(.016,.073,joint.x);
    let drain = trace*joint.y*(1.-fill)*smoothstep(-.19,.58,streak+.32*rind.value);
    let wet = wetting*max(capillary,.86*drain);
    let air = smoothstep(-.039,.024,waterline);
    body *= 1.-wet*(.233+.161*air);
    rough -= .112*wet;
    var coat = air*wetting*max(1.-smoothstep(.008,.135,tide),.72*drain);

    // Independent relief bands add in metres. Their lost slope energies
    // scale by squared amplitudes, then enter perceptual roughness once.
    let across = .000361*bridge;
    let a = vec3f(.00231,.00152,.00059);
    let b = vec3f(.000136,.000047,grainLift);
    var height = dot(a,bands)+dot(b,vec3f(grit.value,salt.value,grain.value))
               + lift*seam.value+across*vein.value;
    var grad = a.x*beds.grad+a.y*rind.grad+a.z*chip.grad
             + b.x*grit.grad+b.y*salt.grad+b.z*grain.grad + lift*seam.grad+across*vein.grad;
    var lost = dot(a*a,vec3f(beds.lost,rind.lost,chip.lost))
             + dot(b*b,vec3f(grit.lost,salt.lost,grain.lost))
             + lift*lift*seam.lost+across*across*vein.lost;

    var moss = 0.;
    if growth > 0. {
        moss = growth*karst_habitat(p,n,seed,joint,waterline);
        let tips = km_band(q,face,vec3f(148.,263.,167.),seed+809u,fp);
        let fresh = smoothstep(-.58,.71,.57*rind.value+.53*chip.value+.24*tips.value+.13-.32*wear);
        let velvet = mix(vec3f(.029,.046,.008),vec3f(.148,.182,.026),fresh);
        body = mix(body,velvet*(1.+.234*tips.value+.105*grit.value),moss);
        cavity = mix(cavity,.84+.13*chip.value,moss);
        rough = mix(rough,.918,moss);
        coat *= 1.-moss;
        let pad = .0028*rind.grad+.00162*chip.grad+.00081*tips.grad;
        let padLoss = .0028*.0028*rind.lost+.00162*.00162*chip.lost+.00081*.00081*tips.lost;
        // A pixel covering both soft tips and exposed stone also loses
        // the difference between their two mean slopes.
        lost = mix(lost,padLoss,moss)+moss*(1.-moss)*dot(pad-grad,pad-grad);
        grad = mix(grad,pad,moss);
        height = mix(height,.0051+.0028*rind.value+.00162*chip.value+.00081*tips.value,moss);
    }
    let ns = normalize(n-detail*(basis*grad));
    let r = mix(.8,rough,detail);
    let r4 = r*r*r*r + .5*detail*detail*lost;
    return Karst(mix(clean,body,detail),ns,min(1.,sqrt(sqrt(r4))),
                 mix(1.,cavity,detail),coat,detail*height,moss);
}
