// The shared vertex entry keeps ribbon positions identical in the shadow and beauty passes.
{{RIBBONS}}
{{FIBER}}
{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{SURFACE}}
{{GROOM}}

@fragment fn pelt(in: FurVertex) -> SceneFurOut {
    if frame.cold.x == LOFT_NONCE { discard; }
    let t = normalize(in.tangent);
    let v = normalize(frame.eye.xyz-in.world_pos);
    let b = fd_unit_or(cross(t,v),normalize(in.binormal));
    let local = transpose(mat3x3f(t,-b,cross(b,t)));
    let h = clamp(in.strand_uv.x,-.96,.96);
    let tip = saturate(in.strand_uv.y);
    let n = normalize(in.face_n*sqrt(1.-h*h)+in.binormal*h);
    let tag = vec2u(0xfc000000u | in.strand_id,0u);
    if {{AOV_MODE}}u == 1u { return SceneFurOut(vec4f(.5*n+.5,1),tag); }

    let seed = in.pelt_seed;
    let damp = 1.-smoothstep(.13,.52,in.world_pos.y);
    let pitch = max(length(dpdx(in.world_pos)),length(dpdy(in.world_pos)));
    var clayColor = vec3f(0);
    var coatWeight = 0.;
    var coatRough = .21;
    var mud = 0.;
    if damp > 0. {
        let finish = fur_surface(in.world_pos,n,pitch,2u);
        clayColor = finish.base_color;
        coatWeight = damp*finish.coat;
        coatRough = finish.coat_rough;
        mud = damp*smoothstep(.30,.75,finish.roughness);
    }
    let silver = smoothstep(.20,.86,seed)*(.47+.53*tip);
    // Filter the within-ribbon fibres over the actual fragment footprint.
    let strand = 3.7*h+.25*sin(12.*tip+6.28*seed);
    let detail = cos(6.283185*strand)*exp(-5.*fwidth(strand)*fwidth(strand));
    let pigment = mix(vec3f(.032,.030,.028),vec3f(.22,.232,.225),silver);
    let base = mix(mix(pigment,vec3f(.081,.084,.039),.42*in.moss_w),clayColor*.47,mud)*(.91+.09*detail);
    if {{AOV_MODE}}u == 2u { return SceneFurOut(vec4f(base,1),tag); }
    var fiber = hair_defaults();
    fiber.sigma_a = hair_sigma_from_melanin(mix(.93,.035,silver)+.30*mud,.042*(1.-silver));
    fiber.beta_m = mix(.48,.32,coatWeight);
    fiber.beta_n = mix(.58,.43,coatWeight);
    fiber.h = clamp(h+.05*detail,-.96,.96);
    let rimAccess = smoothstep(-.32,.16,dot(normalize(in.world_pos.xz+vec2f(.001)),normalize(vec2f(-.48,-.55))));
    let ao = in.self_ao;
    let shadow = mix(.18,1.,fur_pcf_shadow(in.world_pos,n,in.clip.xy));
    let dirs = array(normalize(frame.sun.xyz),normalize(vec3f(-.51,.38,-.77)),normalize(vec3f(.42,-.62,.66)),normalize(vec3f(.48,-.18,-.86)));
    let lights = array(vec3f(1.02,1.30,1.47)*shadow,vec3f(.83,2.00,2.50)*(.29+.71*rimAccess),vec3f(.90,.64,.38),vec3f(.34,.19,.085));
    var c = base*vec3f(.24,.30,.30)*ao;
    let coatFrame = transpose(openpbr_frame(n,t));
    let coatV = coatFrame*v;
    for(var i=0;i<4;i++){
        // hair_scattering already carries the projected measure for a cylinder.
        let l = dirs[i];
        let scatter = hair_scattering(fiber,local*v,local*l);
        let coatL = coatFrame*l;
        if coatWeight > 0. && min(coatV.z,coatL.z) > 0. {
            let halfDir = normalize(coatL+coatV);
            let fresnel = op_schlick(vec3f(.021),dot(halfDir,coatV));
            c += lights[i]*ao*coatWeight*fresnel*op_dv(coatV,coatL,halfDir,vec2f(coatRough*coatRough))*coatL.z;
        }
        c += lights[i]*(base*(.13+.50*max(dot(n,l),0.)) + .46*scatter*(.89+.11*detail)*(1.-.65*damp))*ao;
    }
    return SceneFurOut(vec4f(c,1),tag);
}
