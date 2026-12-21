// Include continuum.wgsl, bind the pair produced by bake_continuum_fibre,
// and implement continuum_load. first is 0 for a standalone pair, 2 if
// the host maps the two fibre banks after another Continuum pair.
// uv_m is a rest chart in metres. X crosses growth, Y follows it.
struct FibreSurface {
    albedo:vec3f, normal:vec3f, tangent:vec3f, roughness:f32, transmission:f32,
}

// Value and transverse derivative of a low-frequency comb guide.
// The hair lookup can drift sideways with the lock without changing its
// bank or introducing a seam at a negative chart coordinate.
fn fibre_guide(uv:vec2f,seed:u32)->vec2f {
    let cell=vec2i(floor(uv));
    let w=fract(uv);
    let t=w*w*(3.-2.*w);
    let x=bitcast<u32>(cell.x);
    let y=bitcast<u32>(cell.y);
    let a=continuum_hash(x^seed);
    let b=continuum_hash((x+1u)^seed);
    let lo=vec2f(vec2u(continuum_hash(a^y),continuum_hash(b^y)))/4294967296.;
    let hi=vec2f(vec2u(continuum_hash(a^(y+1u)),continuum_hash(b^(y+1u))))/4294967296.;
    let d=mix(lo,hi,t.y);
    return vec2f(mix(d.x,d.y,t.x)-.5,6.*w.x*(1.-w.x)*(d.y-d.x));
}

// Loose tips cross the undercoat. A column can start at any height,
// so no row of roots is visible. The centre moves at most .305 cells
// and the half width is .154. The profile and its slope close within
// the cell, even where the neighbours start far later or earlier.
fn fur_tips(p:vec2f,seed:u32)->vec2f {
    let col=continuum_hash(bitcast<u32>(i32(floor(p.x)))^seed);
    let y=p.y+f32(col&65535u)/65536.;
    let h=continuum_hash(col^bitcast<u32>(i32(floor(y))));
    let a=vec3f(vec3u(h&1023u,(h>>10u)&1023u,h>>20u))/vec3f(1024.,1024.,4096.)-.5;
    let t=fract(y);
    let centre=.5+.46*a.x+.15*a.y*sin(6.2831853*t);
    let u=(fract(p.x)-centre)/(.154*(1.-.64*t*t));
    let cap=max(0.,1.-u*u)*sin(3.14159265*t);
    return cap*cap*vec2f(1.56*a.z+.67*(t-.45),-3.*u);
}

fn fibre_layer(uv_m:vec2f, flow:vec3f, ng:vec3f, fp:MaterialFootprint,
               dye:vec3f, bank:u32, inputs:ContinuumState, pitch:f32, through:f32)->FibreSurface {
    var tangent=flow-ng*dot(ng,flow);
    if dot(tangent,tangent)<1e-10 {tangent=continuum_surface_frame(ng)[0];}
    tangent=normalize(tangent);
    let across=cross(tangent,ng);
    // A footprint stretched along a hair still resolves its sides. The much
    // lower frequency along the lay needs some filtering at grazing angles.
    let cross_width=length(vec2f(dot(across,fp.dx_m),dot(across,fp.dy_m)));
    let width=max(cross_width,.22*fp.width_m);
    var uv=uv_m;
    let lock_gain=continuum_band_gain(width,174.,292.);
    var swell=0.;
    var loose=0.;
    var ridge=0.;
    var depth=.113;
    if (bank&1u)==0u {
        depth=.151;
        if lock_gain>0. {
            let clump=fibre_guide(uv_m*vec2f(184.,34.),inputs.seed);
            uv.x+=.00138*clump.x;
            let ends=fibre_guide(uv*vec2f(316.,86.),inputs.seed+17u);
            swell=lock_gain*(.572*clump.x+.326*ends.x);
            ridge=lock_gain*(.27*clump.y+.162*ends.y);
        }
        // Only the two free layers can cross the comb. Their profiles
        // are resolved analytically, so no donor variance contains them.
        let high=continuum_band_gain(width,315.,1540.);
        let fine=continuum_band_gain(width,1070.,5180.);
        if high>0. {
            let fan=uv.x+.116*uv.y+.00079*sin(183.*uv.y+94.*uv.x);
            let tips=high*fur_tips(vec2f(fan,uv.y)/vec2f(.00183,.01875),inputs.seed+27u);
            swell+=.83*tips.x;
            ridge+=.51*tips.y;
        }
        if fine>0. {
            let fan=uv.x-.161*uv.y+.00026*sin(521.*uv.y-142.*uv.x);
            let tips=fine*fur_tips(vec2f(fan,uv.y)/vec2f(.00054,.0068),inputs.seed+51u);
            swell+=.93*tips.x;
            ridge+=.44*tips.y;
        }
        // Integral of (3u(1-u²)² sin²(pi t))² over a tapered cell.
        loose=.03175*(.51*.51*(1.-high*high)+.44*.44*(1.-fine*fine));
    } else if lock_gain>0. {
        // The groups remain ordered along the barb, unlike a hair lock.
        let turn=sin(111.*uv.x+23.*uv.y)+.42*sin(252.*uv.x-38.*uv.y);
        let a=1184.*uv.x+1.44*turn+.62*sin(62.*uv.y);
        let b=1783.*uv.x-.76*turn+1.3*sin(81.*uv.x+42.*uv.y);
        swell=lock_gain*depth*(.74*cos(a)+.52*cos(b));
        ridge=-lock_gain*depth*(.74*sin(a)+.52*sin(b));
    }
    let gain=bitcast<f32>(inputs.gain_bits);
    let span=pitch*256.;
    var raw:ContinuumTexel;
    if width>=span {
        raw=continuum_unpack_texel(continuum_load(continuum_level_offset(bank,8u)),gain);
    } else {
        // Random translations only. Turning an individual patch would
        // contradict the direction in the silhouette and shading frame.
        raw=continuum_sample_meso_tri(bank,uv/span,log2(max(1.,width/pitch)),gain,inputs.seed,bank&1u,false);
    }
    let moment=continuum_reconstruct_moments(raw);
    // Fine filaments inside the recorded bundle. Account for rejected
    // slope energy once, in addition to the measured between-hair variance.
    let cycles=1./(2.15*pitch);
    let keep=continuum_band_gain(width,cycles,1.46*cycles);
    let amp=.108;
    var micro=0.;
    if keep>0. {
        let phase=6.2831853*cycles*uv.x+1.71*sin(690.*uv.y);
        micro=amp*keep*sin(phase);
    }
    let rough=continuum_fold_residual_variance(moment.r_eff,.5*amp*amp*(1.-keep*keep));
    // Variance of the macro comb is additional to the deposited bundle.
    let spread=.409*depth*depth*(1.-lock_gain*lock_gain);
    let n=normalize(ng-(moment.mu.x+micro+ridge)*across-moment.mu.y*tangent);
    let t=normalize(tangent-n*dot(tangent,n));
    let colour=saturate(dye*(vec3f(1.+swell)+raw.pigment_phase.rgb));
    return FibreSurface(colour,n,t,continuum_fold_residual_variance(rough,spread+loose),through*(.76+.24*raw.pigment_phase.a));
}

// tip_weight is the macro comb or exposed root mask. Its pigment pair can
// change with age, stripes or a localized patch without touching the bake.
fn continuum_fur_surface(uv_m:vec2f, flow:vec3f, ng:vec3f, fp:MaterialFootprint,
                          root:vec3f, tip:vec3f, tip_weight:f32, inputs:ContinuumState, first:u32)->FibreSurface {
    let dye=mix(root,tip,saturate(tip_weight));
    return fibre_layer(uv_m,flow,ng,fp,dye,first,inputs,bitcast<f32>(inputs.pitch0_bits),.08);
}

// Pass the straightened barb chart, barb direction, shaft direction and
// filtered quill coverage. The dense, translucent vane catches a narrow
// cross-grain reflection. Opaque keratin on the shaft follows the rachis.
fn continuum_feather_surface(uv_m:vec2f, barb:vec3f, shaft:vec3f, ng:vec3f, fp:MaterialFootprint,
                              vane:vec3f, quill:vec3f, coverage:f32, inputs:ContinuumState, first:u32)->FibreSurface {
    let s=fibre_layer(uv_m,barb,ng,fp,vane,first+1u,inputs,bitcast<f32>(inputs.pitch1_bits),.24);
    let n=normalize(mix(s.normal,ng,coverage));
    var axis=shaft-n*dot(n,shaft);
    if dot(axis,axis)<1e-10 {axis=s.tangent;}
    let align=select(-1.,1.,dot(axis,s.tangent)>=0.);
    let t=mix(s.tangent,align*normalize(axis),coverage);
    return FibreSurface(mix(s.albedo,quill,coverage),n,normalize(t-n*dot(t,n)),
                        mix(s.roughness,.34,coverage),s.transmission*(1.-coverage));
}

// Single-scatter anisotropic GGX and diffuse reflection / thin transmission,
// already weighted by abs(N.L). Keratin IOR 1.55. The two axes preserve
// alpha squared, so zooming out widens the glint without adding a second lobe.
fn continuum_fibre_bsdf(s:FibreSurface,v:vec3f,l:vec3f)->vec3f {
    let n=s.normal;
    let nv=dot(n,v);
    let nl=dot(n,l);
    if nv<=0. {return vec3f(0.);}
    let f0=.04652;
    let exitance=(1.-f0)*(1.-pow(1.-saturate(nv),5.));
    // The two interfaces must exchange roles when light and view swap.
    let entrance=(1.-f0)*(1.-pow(1.-saturate(abs(nl)),5.));
    let diffuse=exitance*entrance*s.albedo/3.14159265;
    if nl<=0. {return diffuse*s.transmission*abs(nl);}
    let h=normalize(l+v);
    let fresnel=f0+(1.-f0)*pow(1.-saturate(dot(v,h)),5.);
    let alpha=s.roughness*s.roughness;
    let axis=alpha*vec2f(1.74,1./1.74);
    let b=cross(n,s.tangent);
    let xy=vec2f(dot(h,b),dot(h,s.tangent))/axis;
    let nh=dot(n,h);
    let q=dot(xy,xy)+nh*nh;
    let d=1./(3.14159265*alpha*alpha*q*q);
    let vs=vec2f(dot(v,b),dot(v,s.tangent))*axis;
    let ls=vec2f(dot(l,b),dot(l,s.tangent))*axis;
    let visibility=.5/max(1e-6,nl*sqrt(nv*nv+dot(vs,vs))+nv*sqrt(nl*nl+dot(ls,ls)));
    return (diffuse*(1.-s.transmission)+vec3f(fresnel*d*visibility))*nl;
}
