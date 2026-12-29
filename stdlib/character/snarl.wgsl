// SPDX-License-Identifier: Apache-2.0
//@import "../noise/value3.wgsl"
//@import "../noise/bcc_field.wgsl"
// Each crown has its own transverse frame, incisal height and stable ID.
// Move only the free edge. The first third stays embedded in the gum.
fn snarl_crown(p: vec3f, upper: bool, local: vec2f, height: f32, canine: bool, id: u32) -> vec3f {
    let h = smoothstep(.28,1.,height);
    let tooth = rnd(id+817u);
    let tip = select(.05+.22*tooth,.68,canine);
    let lean = select(-1.,1.,p.x>0.);
    let chip = smoothstep(.1,2.8,local.x*select(-1.,1.,tooth>.48));
    let cusp = select(-.84+3.5*tooth-2.2*chip,select(6.1,3.55,upper)-.47*length(local),canine);
    let taper = h*tip*height;
    return p+vec3f(-taper*local.x+h*(tooth-.5+select(0.,1.34*lean,canine)),
        select(1.,-1.,upper)*cusp*h,-taper*local.y+h*(2.1*tooth-.65+select(0.,3.2,canine)));
}

fn snarl_arch(p: vec3f, upper: bool, gape_mm: f32) -> vec3f {
    let front = smoothstep(52.,117.,p.z);
    return p+vec3f(.08*p.x*front,select(-.685*gape_mm*front,1.,upper),
                   select(4.7,3.,upper)*front);
}

struct SnarlLip {
    color: vec3f,
    gradient: vec3f,
    wet: f32,
    crack: f32,
}

fn snarl_lip(p: vec3f, lower: f32, fp: f32) -> SnarlLip {
    let warp = bcc_noise(p/3.7,723u);
    let uvw = vec3f(p.x+.63*warp.x,p.y*.17,p.z*.23);
    let vein = bcc_noise(uvw/1.37,727u);
    let fork = bcc_noise((uvw+vec3f(.29*vein.x,.1*p.x,0))/.57,733u);
    let k = 1.-smoothstep(.13,.61,fp);
    let field = vein.x+.26*k*fork.x;
    let crack = smoothstep(.17,.56,-field)*(.68+.32*k);
    let slope = (vein.yzw+.55*k*fork.yzw)*vec3f(.38,.08,.09);
    let saliva = smoothstep(.08,.94,lower)*smoothstep(132.,141.,p.z);
    let wet = saturate(.18+.71*saliva+.24*warp.x+.32*crack);
    let plum = mix(vec3f(.042,.013,.018),vec3f(.071,.029,.042),lower);
    let blood = smoothstep(.22,.65,warp.x)*smoothstep(10.,21.,abs(p.x));
    let color = mix(plum,vec3f(.084,.008,.009),blood)*(.85+.24*warp.x)*(1.-.8*crack);
    return SnarlLip(color,slope*(.55+crack),wet,crack);
}

// Higher mineral stain at the neck, tea-brown fissures at the chipped edge.
fn snarl_enamel(p: vec3f, crown: f32, height: f32) -> vec3f {
    let stain = grain3(p*.76);
    let line = grain3(p*vec3f(3.4,.36,2.1));
    let rot = saturate(.75*(1.-height)+.6*(stain-.25)+.38*smoothstep(.65,.9,line));
    let ivory = mix(vec3f(.62,.46,.245),vec3f(.143,.057,.017),rot);
    return mix(vec3f(.099,.015,.018)*(.47+.68*stain),ivory,smoothstep(.38,.81,crown));
}
