// SPDX-License-Identifier: Apache-2.0
//@import "common_abi.wgsl"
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
    let fitted = p;
    let eye = hh2_eye_center(pos.x>0.);
    let a = HH2_SHAPES[s];
    let skin = smoothstep(.2,.95,mask.w);
    let lip_w = saturate(mask.x+mask.y);
    let ear_w = saturate(mask.z);
    // The lid pin constrains positions only. Carry exterior skin through
    // the tarsal shelf and feather fractional lip and ear weights for shading.
    var fold_weight = skin*(1.-saturate(mask.x+mask.y+mask.z));
    // Unlock controlled per-subject orbital, nasal, lip-roll, and ear-cartilage
    // displacement inside the 22 mm orbital zone while strictly keeping lid
    // margins locked to fitted curves and > 0.14 mm swept globe clearance.
    if skin>0. {
        let n0 = normalize(normal_ao.xyz);
        let age_s = shpm_eval_aging(hh2_age());
        let muscle = hh2_muscle(t,a);
        let frames = shpm_meso_frames(pos.xyz,a);
        let free_lid = 1.-smoothstep(0.,.35,lid);
        var disp_mm = 0.;
        var dn = vec3f(0);
        // Broad facial planes outside the orbital/lip guards.
        let w_meso = skin*free_lid*(1.-lip_w)*(1.-ear_w);
        if w_meso>0. {
            let meso = shpm_eval_mesoscale(pos.xyz,n0,a,hh2_age(),muscle);
            disp_mm += w_meso*meso.disp_mm;
            dn += w_meso*meso.d_normal;
        }
        // Unlocked per-subject upper-lid hood, supratarsal furrow, lower-lid bag & tear trough.
        let pe = frames.p_eye;
        let w_orb = skin*free_lid*(1.-ear_w);
        if w_orb>0. && pe.x>14. && pe.x<49. && pe.y>270. && pe.y<320. {
            let orb = shpm_orbital_relief(pe,a,age_s,muscle);
            let orb_m = shpm_relief(.65*shpm_scale_grad(orb.height,frames.jac_e),n0,0.);
            disp_mm += w_orb*clamp(orb_m.disp_mm,-1.4,1.6);
            dn += w_orb*orb_m.d_normal;
        }
        // Unlocked per-subject alar wing, nasal dome, columella & philtrum geometry.
        let pf = frames.p_face;
        let w_nose = skin*free_lid*(1.-lip_w);
        if w_nose>0. && pf.x<28. && pf.y>238. && pf.y<299. && pf.z>115. {
            let nose = shpm_nasal_relief(pf,a,age_s,muscle);
            let nose_m = shpm_relief(.55*shpm_scale_grad(nose.height,frames.jac_f),n0,0.);
            disp_mm += w_nose*clamp(nose_m.disp_mm,-1.0,1.2);
            dn += w_nose*nose_m.d_normal;
        }
        // Controlled per-subject anterior vermilion roll, guarded away from the closed seal & corners.
        if lip_w>0. {
            let lip_gain = (.35*a.fullness-.30*age_s.deflation+.28*a.silvan-.12*a.orc)*(1.-.45*muscle.smile);
            let lip_mask = lip_w*smoothstep(2.4,5.2,abs(pos.y-232.))*smoothstep(122.,130.,pos.z)
                         * (1.-smoothstep(11.,17.5,abs(pos.x)));
            disp_mm += skin*clamp(lip_gain*lip_mask,-.35,.75);
        }
        // Controlled per-subject ear cartilage relief using signed one-ring curvature in pos.w.
        if ear_w>0. {
            let ear_gain = 1.2*(.45+.45*a.silvan+.30*a.orc+.25*age_s.deflation);
            disp_mm += skin*clamp(-pos.w*ear_gain,-.45,.60)*ear_w*smoothstep(55.,66.,abs(pos.x));
        }
        if lid>0. {
            disp_mm = clamp(disp_mm,-.18,.18);
        }
        p += disp_mm*n0;
        n = normalize(n+dn);
        if lid==0. {
            p = shpm_globe_guard_mm(p,eye,HH2_GLOBE_MM,HH2_CAP_Z_MM,HH2_CORNEA_MM,SHPM_GLOBE_CLEAR_MM);
        }
    }
    // Last position operation. The optical curves use these same two
    // swept endpoints, with the smaller HUY clearance on the lid itself.
    if lid>0. { p = hh2_contact(p,lid); }
    if hh2_audit()==5u {
        // The triangle probe does not consume the skin mask. Expose errors
        // after all rig operations, including on occluded lid vertices.
        let q = p-eye;
        let r2 = dot(q.xy,q.xy);
        let front = max(sqrt(max(0.,HH2_GLOBE_MM*HH2_GLOBE_MM-r2)),
            HH2_CAP_Z_MM+sqrt(max(0.,HH2_CORNEA_MM*HH2_CORNEA_MM-r2)));
        let clear = r2>=42. || q.z-front>=.14;
        let locked = lid==0. || (clear && distance(p,fitted)<=.25);
        fold_weight = select(1.,0.,locked && dot(n,normal_ao.xyz)>0.);
    }
    PosedOut[dst] = vec4f(p,normal_ao.w);
    PosedOut[dst+1u] = vec4f(n,pos.w);
    PosedOut[dst+2u] = vec4f(pos.xyz,fold_weight);
    // Only dental tissue consumes the tooth weight. The skin component
    // carries the metric correction to the pigment edge in this slot.
    PosedOut[dst+3u] = vec4f(mask.xyz,end_n.w+MacroAgeExprBuf[k+2u].w);
}
