// SPDX-License-Identifier: Apache-2.0
//@import "common_abi.wgsl"
//@import "../../stdlib/character/continuum_shape_macro.wgsl"
//@import "../../stdlib/character/living_huy.wgsl"

@group(1) @binding(0) var<storage, read> HeadGeom: array<vec4f>;
@group(1) @binding(1) var<storage, read> MacroAgeExprBuf: array<vec4f>;
@group(2) @binding(0) var<storage, read_write> PosedOut: array<vec4f>;

fn hh2_contact(p: vec3f, lid: f32) -> vec3f {
    let q = p - hh2_eye_center(p.x > 0.0);
    let contact = huy_lid_contact_push_mm(q, HH2_GLOBE_MM, HH2_CAP_Z_MM, HH2_CORNEA_MM);
    return p + lid * (contact - q);
}

@compute @workgroup_size(64)
fn hh2_rig_cs(@builtin(global_invocation_id) id: vec3u) {
    let tier = 1u + hh2_tier();
    let h = bitcast<vec4u>(HeadGeom[tier]);
    let m = bitcast<vec4u>(MacroAgeExprBuf[tier]);
    let s = hh2_subject();
    let i = id.x;
    let dst = 4u*i;
    if dst+3u >= arrayLength(&PosedOut) || i >= h.z { return; }
    let g = h.x + s*h.y + h.w*i;
    let k = m.x + s*m.y + m.w*i;
    if !hh2_valid(bitcast<vec4u>(HeadGeom[0]),0x4847454du,5u,arrayLength(&HeadGeom)) ||
       !hh2_valid(bitcast<vec4u>(MacroAgeExprBuf[0]),0x48524947u,5u,arrayLength(&MacroAgeExprBuf)) ||
       g+2u >= arrayLength(&HeadGeom) || k+2u >= arrayLength(&MacroAgeExprBuf) ||
       m.z != h.z || m.w != 3u || h.w != 3u { return; }

    let pos = HeadGeom[g];
    let normal_ao = HeadGeom[g+1u];
    let mask = HeadGeom[g+2u]; // upper lip, lower lip, ear, exterior
    let delta = MacroAgeExprBuf[k];
    let end_n = MacroAgeExprBuf[k+1u];
    let t = hh2_expr();
    var p = shpm_lid_sweep(pos.xyz,t,delta.xyz,.035*delta.w);
    var n = normalize(mix(normal_ao.xyz,end_n.xyz,t));
    let has_tusks = huy_has_tusks(s);
    // The orc-trained tangent residual has a nonzero mean even at zero weights.
    // Gate the entire displacement, including the mean, on both CPU and GPU.
    if has_tusks { p += t*shpm_tusk_drape_delta(MacroAgeExprBuf[k+2u].xyz,1u); }
    let lid = delta.w;
    if lid > 0.0 { p = hh2_contact(p,lid); }

    var crease = 0.0;
    let skin = mask.w*(1.0-max(max(mask.x,mask.y),max(mask.z,lid)));
    if skin > 0.0 {
        let bias = array<vec3f,5>(vec3f(.2,.25,.05),vec3f(.55,.55,.25),
            vec3f(.65,-.4,-.6),vec3f(.8,1,1),vec3f(.4,-.65,-.7))[s];
        let a = SHPM_Archetype(vec3f(0,1.14,3.94),vec3f(0),bias.x,bias.y,bias.z,
            array<f32,5>(-.20,.05,-.40,.15,-.58)[s],select(0.0,1.0,s==2u),select(0.0,1.0,has_tusks));
        let angry = select(0.0,t,has_tusks);
        let muscle = SHPM_Expression(t-angry,.32*t,.12*t,angry,.85*angry,.27*t);
        // The archive contains the fitted neutral. Keep the orbital rim,
        // mucosa, and drape fixed while adding a fraction of the signed
        // plane residual. Never reapply the jaw or pinna transform.
        let folds = shpm_eval_kivrim_strain(pos.xyz,a,hh2_age(),muscle);
        let live = shpm_macro_with_folds(pos.xyz,normal_ao.xyz,a,hh2_age(),muscle,folds);
        let n0 = normalize(normal_ao.xyz);
        let fg = folds.fold_mm.yzw;
        let fold_dn = n0*dot(n0,fg)-fg;
        let orbital = distance(pos.xyz,hh2_eye_center(pos.x>0.));
        let bone = .16*smoothstep(.2,1.,skin)*smoothstep(8.,24.,orbital);
        // The bony guard must not erase crow's feet or double-count their height.
        let fold = smoothstep(.15,.85,skin)*(1.-smoothstep(0.,.05,lid));
        let gain = mix(.68,.88,smoothstep(45.,74.,hh2_age()));
        p += bone*(live.delta_mm-n0*folds.fold_mm.x)
           + .45*fold*smoothstep(12.,17.,orbital)*n0*folds.fold_mm.x;
        n = normalize(n+bone*(live.anatomy.d_normal-fold_dn)+gain*fold*fold_dn);
        crease = saturate(skin*live.anatomy.crease_sharpness);
    }
    PosedOut[dst] = vec4f(p,normal_ao.w);
    PosedOut[dst+1u] = vec4f(n,pos.w);
    PosedOut[dst+2u] = vec4f(pos.xyz,crease);
    PosedOut[dst+3u] = vec4f(mask.xyz,end_n.w);
}
