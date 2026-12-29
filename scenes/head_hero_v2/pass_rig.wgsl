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
    let orbital = distance(pos.xyz,eye);
    let a = HH2_SHAPES[s];
    let skin = smoothstep(.2,.95,mask.w);
    // The lid pin constrains positions only. Carry exterior skin through
    // the tarsal shelf and feather fractional lip and ear weights for shading.
    var fold_weight = skin*(1.-saturate(mask.x+mask.y+mask.z));
    // HeadGeom already contains the neutral skull, jaw and pinna. Only
    // the independent wide residual belongs on these triangles. Even a
    // fractional CC lid weight pins the entire vertex to the fitted sweep.
    if skin>0. && orbital>22. && lid==0. && all(mask.xyz==vec3f(0)) {
        let n0 = normalize(normal_ao.xyz);
        // shpm_planes includes the registered lip seal and orbital ramp
        // in its gradient. A second fade would break the complementary split.
        let meso = shpm_eval_mesoscale(pos.xyz,n0,a,hh2_age(),hh2_muscle(t,a));
        p += skin*meso.disp_mm*n0;
        n = normalize(n+skin*meso.d_normal);
        p = shpm_globe_guard_mm(p,eye,HH2_GLOBE_MM,HH2_CAP_Z_MM,HH2_CORNEA_MM,SHPM_GLOBE_CLEAR_MM);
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
