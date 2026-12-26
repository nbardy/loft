// Unified Live Real-Time WGSL Contact, Rigid & Dynamic-Strain Rig for Google GNM v4 on Metal GPU.
// Merges:
//   - out/gnm_wave2/lane02_gpu_contact_stack/gnm_contact_rig.wgsl (SE(3) rigids, eyelid/cornea LUT, rank-16 drape + tusk clamp)
//   - out/aaa_face_sprint/gnm_aaa_rig.wgsl (1-ring dynamic expression compression strain packed into OutNormals[i].w)
//
// Units: centimeters (cm); 100% deterministic f32 arithmetic throughout (0 LOC in crates/).
// Vertex count: NUM_VERTS = 17821 -> dispatch 279 workgroups at @workgroup_size(64) (279 * 64 = 17856).
//
// =========================================================================
// PER-PASS BINDING CONTRACT (EVERY pass uses <= 8 total storage bindings)
// =========================================================================
// Module-level bindings (each entry point references ONLY its subset):
//   @group(1) READ storage bindings:
//     binding 0  : Rest        (array<vec4f>, cap 53463  = 17821 * 3; r0.xyz=rest_pos, r0.w=csr_start, r1.x=csr_count)
//     binding 1  : ExprBasis   (array<vec4f>, cap 1494492; xyz=delta_cm, w=mode_idx)
//     binding 2  : ExprWeights (array<f32>,   cap 384)
//     binding 3  : RigidMeta   (array<f32>,   cap 17821; 0=skin, 1=upper_teeth, 2=lower_teeth+tusks, 3=L_eye, 4=R_eye)
//     binding 4  : PoseParams  (array<vec4f>, cap 24; see slot map below)
//     binding 5  : BodyInA     (array<vec4f>, cap 17821; alias BodyRaw)
//     binding 6  : BodyInB     (array<vec4f>, cap 17821; alias BodyRigid)
//     binding 7  : EyeMeta     (array<vec4f>, cap 17821; x=(side<<4)|role, y=bell_w, z=up_w, w=delta_t)
//     binding 8  : EyeLinks    (array<vec4f>, cap 17821; x=nn_up, y=nn_lo, z=y_guard, w=carry_w)
//     binding 9  : CorneaLUT   (array<f32>,   cap 64; axisymmetric R_ext(theta) over [0, PI])
//     binding 10 : BodyInC     (array<vec4f>, cap 17821; alias BodyEye)
//     binding 11 : Stars       (array<f32>,   cap 17822; CSR offsets into Ring)
//     binding 12 : Ring        (array<vec2f>, cap 105972; directed 1-ring triangle pairs (nb.x, nb.y))
//     binding 13 : DrapeMeta   (array<vec4f>, cap 17821; x=drape_idx, y=tusk_clamp_mask, z=skin_ext_flag)
//     binding 14 : DrapeBasis  (array<vec4f>, cap 40000; 17 vec4f per drape vert: mean + 16 tangent modes)
//     binding 15 : BodyIn      (array<vec4f>, cap 17821; alias Body — final post-contact mesh)
//   @group(2) WRITE storage bindings:
//     binding 0  : BodyRaw     (array<vec4f>, cap 17821; xyz=morphed_pos, w=disp_cm)
//     binding 1  : BodyRigid   (array<vec4f>, cap 17821; xyz=rigid_posed_pos, w=disp_cm)
//     binding 2  : BodyEye     (array<vec4f>, cap 17821; xyz=cornea_safe_pos, w=disp_cm)
//     binding 3  : Body        (array<vec4f>, cap 17821; xyz=final_contact_pos, w=disp_cm)
//     binding 4  : OutNormals  (array<vec4f>, cap 17821; alias Normals; xyz=smooth_n, w=floor(ao*1024)+strain)
//
// Entry-point storage-binding breakdown (read + write, excluding FrameUniform):
//   1. morph          (4 total = 3R + 1W):
//        reads  @group(1): [0:Rest, 1:ExprBasis, 2:ExprWeights]
//        writes @group(2): [0:BodyRaw]
//   2. rigid_pose     (5 total = 4R + 1W):
//        reads  @group(1): [0:Rest, 3:RigidMeta, 4:PoseParams, 5:BodyInA (BodyRaw)]
//        writes @group(2): [1:BodyRigid]
//   3. eyelid_cornea  (6 total = 5R + 1W):
//        reads  @group(1): [4:PoseParams, 6:BodyInB (BodyRigid), 7:EyeMeta, 8:EyeLinks, 9:CorneaLUT]
//        writes @group(2): [2:BodyEye]
//   4. drape_tusk     (7 total = 6R + 1W):
//        reads  @group(1): [4:PoseParams, 10:BodyInC (BodyEye), 11:Stars, 12:Ring, 13:DrapeMeta, 14:DrapeBasis]
//        writes @group(2): [3:Body]
//   5. normals_strain (5 total = 4R + 1W):
//        reads  @group(1): [0:Rest, 11:Stars, 12:Ring, 15:BodyIn (Body)]
//        writes @group(2): [4:OutNormals (Normals)]
//
// PoseParams[0..22] layout:
//   [0..2]   : Kabsch jaw SE(3) rows (lower teeth/gums + sculpted orc tusks + tusk cone endpoints)
//   [3..5]   : Left eyeball SE(3) rows (gaze rotation + translation)
//   [6..8]   : Right eyeball SE(3) rows (gaze rotation + translation)
//   [9]      : Left eye (center.xyz, scale)
//   [10]     : Right eye (center.xyz, scale)
//   [11]     : Left eye (forward.xyz, blink_w)
//   [12]     : Right eye (forward.xyz, blink_w)
//   [13..14] : Left tusk round-cone (A_L.xyz, rA_L), (B_L.xyz, rB_L)  [rA_L <= 0.001 gates off on humans]
//   [15..16] : Right tusk round-cone (A_R.xyz, rA_R), (B_R.xyz, rB_R)
//   [17]     : Enable flags (x=rigid, y=eyelid, z=drape, w=tusk)
//   [18]     : Controls (x=eye_clear_bias_cm, y=tusk_clear_cm, z=drape_scale, w=blink_seam_bias)
//   [19..22] : Rank-16 elastic drape coefficients (16 f32 packed into 4 vec4f)
//
// OutNormals[i].w packing contract (matches gnm_face_aaa.wgsl / gnm_face_unified.wgsl):
//   Pack:   OutNormals[i] = vec4f(n, floor(clamp(ao, 0.0, 0.999) * 1024.0) + strain)
//           where strain in [0.0, 0.995] -> zero overflow into integer AO bits.
//   Unpack: ao = floor(n_pack.w) / 1024.0;
//           strain = fract(n_pack.w);
//
// Loft schedule snippet for gnm_hero_unified.loft:
//   pass morph reads [FrameUniform, Rest, ExprBasis, ExprWeights] writes [BodyRaw] {
//     dispatch(rig::morph, 279)
//   }
//   pass rigid_se3 reads [FrameUniform, Rest, RigidMeta, BodyRaw as BodyInA, PoseParams] writes [BodyRigid] {
//     dispatch(rig::rigid_pose, 279)
//   }
//   pass eyelid_cornea reads [FrameUniform, BodyRigid as BodyInB, EyeMeta, EyeLinks, CorneaLUT, PoseParams] writes [BodyEye] {
//     dispatch(rig::eyelid_cornea, 279)
//   }
//   pass drape_tusk reads [FrameUniform, BodyEye as BodyInC, Stars, Ring, DrapeMeta, DrapeBasis, PoseParams] writes [Body] {
//     dispatch(rig::drape_tusk, 279)
//   }
//   pass normals_strain reads [FrameUniform, Body as BodyIn, Rest, Stars, Ring] writes [Normals as OutNormals] {
//     dispatch(rig::normals_strain, 279)
//   }

@group(1) @binding(0)  var<storage, read> Rest: array<vec4f>;
@group(1) @binding(1)  var<storage, read> ExprBasis: array<vec4f>;
@group(1) @binding(2)  var<storage, read> ExprWeights: array<f32>;
@group(1) @binding(3)  var<storage, read> RigidMeta: array<f32>;
@group(1) @binding(4)  var<storage, read> PoseParams: array<vec4f>;
@group(1) @binding(5)  var<storage, read> BodyInA: array<vec4f>;
@group(1) @binding(6)  var<storage, read> BodyInB: array<vec4f>;
@group(1) @binding(7)  var<storage, read> EyeMeta: array<vec4f>;
@group(1) @binding(8)  var<storage, read> EyeLinks: array<vec4f>;
@group(1) @binding(9)  var<storage, read> CorneaLUT: array<f32>;
@group(1) @binding(10) var<storage, read> BodyInC: array<vec4f>;
@group(1) @binding(11) var<storage, read> Stars: array<f32>;
@group(1) @binding(12) var<storage, read> Ring: array<vec2f>;
@group(1) @binding(13) var<storage, read> DrapeMeta: array<vec4f>;
@group(1) @binding(14) var<storage, read> DrapeBasis: array<vec4f>;
@group(1) @binding(15) var<storage, read> BodyIn: array<vec4f>;

@group(2) @binding(0) var<storage, read_write> BodyRaw: array<vec4f>;
@group(2) @binding(1) var<storage, read_write> BodyRigid: array<vec4f>;
@group(2) @binding(2) var<storage, read_write> BodyEye: array<vec4f>;
@group(2) @binding(3) var<storage, read_write> Body: array<vec4f>;
@group(2) @binding(4) var<storage, read_write> OutNormals: array<vec4f>;

const NUM_VERTS: u32 = 17821u;
const PI: f32 = 3.14159265359;

fn unit3(v: vec3f) -> vec3f {
    return v * inverseSqrt(max(dot(v, v), 1e-14));
}

fn apply_rigid_xf(row0: vec4f, row1: vec4f, row2: vec4f, p: vec3f) -> vec3f {
    return vec3f(
        dot(row0.xyz, p) + row0.w,
        dot(row1.xyz, p) + row1.w,
        dot(row2.xyz, p) + row2.w,
    );
}

// =========================================================================
// PASS 1: Lossless 383-mode raw GNM CSR expression morph
// =========================================================================
@compute @workgroup_size(64)
fn morph(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    if i >= NUM_VERTS {
        return;
    }
    let r0 = Rest[i * 3u];
    let r1 = Rest[i * 3u + 1u];
    let start = u32(r0.w);
    let end = start + u32(r1.x);
    var disp = vec3f(0.0);
    for (var j = start; j < end; j++) {
        let entry = ExprBasis[j];
        let w = ExprWeights[u32(entry.w)];
        disp += entry.xyz * w;
    }
    BodyRaw[i] = vec4f(r0.xyz + disp, length(disp));
}

// =========================================================================
// PASS 2: Exact SE(3) Rigid Jaw / Teeth / Tusks / Upper Teeth / Eyes
// =========================================================================
@compute @workgroup_size(64)
fn rigid_pose(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    if i >= NUM_VERTS {
        return;
    }
    let raw = BodyInA[i];
    let enable_rigid = PoseParams[17].x;
    if enable_rigid < 0.5 {
        BodyRigid[i] = raw;
        return;
    }
    let part = u32(round(RigidMeta[i]));
    if part == 0u {
        // Review Item #21: blend tongue (UDIM 1007) toward the SE(3) jaw transform from root to tip
        if abs(Rest[3u * i + 1u].y - 1007.0) < 0.5 {
            let r_pos = Rest[3u * i].xyz;
            let jaw_p = apply_rigid_xf(PoseParams[0], PoseParams[1], PoseParams[2], r_pos);
            let w_tip = smoothstep(5.5, 9.8, r_pos.z) * 0.85;
            // Blend jaw drop onto morph position so tongue drops cleanly with lower incisors!
            let jaw_delta = jaw_p - r_pos;
            let morph_delta = raw.xyz - r_pos;
            let p_tongue = r_pos + mix(morph_delta, jaw_delta + (morph_delta - jaw_delta) * 0.25, w_tip);
            BodyRigid[i] = vec4f(p_tongue, length(p_tongue - r_pos));
            return;
        }
        BodyRigid[i] = raw;
        return;
    }
    let r0 = Rest[i * 3u].xyz;
    var p = r0;
    if part == 1u {
        // Upper teeth & gums: strictly rigid skull frame (0.0000 mm stretch)
        p = r0;
    } else if part == 2u {
        // Lower teeth & gums + sculpted orc tusks: exact Kabsch SE(3) jaw transform
        p = apply_rigid_xf(PoseParams[0], PoseParams[1], PoseParams[2], r0);
    } else if part == 3u {
        // Left eye interior + cornea: strictly rigid SE(3) eyeball (supports gaze)
        p = apply_rigid_xf(PoseParams[3], PoseParams[4], PoseParams[5], r0);
    } else if part == 4u {
        // Right eye interior + cornea: strictly rigid SE(3) eyeball (supports gaze)
        p = apply_rigid_xf(PoseParams[6], PoseParams[7], PoseParams[8], r0);
    }
    BodyRigid[i] = vec4f(p, length(p - r0));
}

// =========================================================================
// PASS 3: 64-Float Cornea-Sliding Eyelid LUT + Tear-Line Blink Seal
// =========================================================================
fn sample_cornea_r(theta: f32) -> f32 {
    let u = clamp(theta * (63.0 / PI), 0.0, 63.0);
    let i0 = u32(floor(u));
    let i1 = min(i0 + 1u, 63u);
    let f = u - f32(i0);
    return mix(CorneaLUT[i0], CorneaLUT[i1], f);
}

fn project_cornea(p_in: vec3f, c: vec3f, s: f32, fwd: vec3f, clear_cm: f32) -> vec3f {
    var q = p_in;
    // Two fixed-point sliding steps track the +1.62 mm cornea bulge cleanly across limbus transitions
    for (var it = 0; it < 2; it++) {
        let rel = q - c;
        let r = length(rel);
        let u = rel / max(r, 1e-6);
        let cos_t = clamp(dot(u, fwd), -1.0, 1.0);
        let th = acos(cos_t);
        let r_surf = s * sample_cornea_r(th);
        let r_min = r_surf + clear_cm;
        if r < r_min {
            let dth = 0.025;
            let dr = s * (sample_cornea_r(min(th + dth, PI)) - sample_cornea_r(max(th - dth, 0.0))) / (2.0 * dth);
            let tang = fwd - u * cos_t;
            let tang_len = length(tang);
            var n_surf = u;
            if tang_len > 1e-5 {
                let e_th = -tang / tang_len;
                n_surf = unit3(u - (dr / max(r_surf, 1e-4)) * e_th);
            }
            let push_dir = unit3(mix(u, n_surf, 0.65));
            let denom = max(dot(push_dir, u), 0.5);
            q = q + push_dir * ((r_min - r) / denom);
        }
    }
    // Exact final unilateral radial clamp -> guaranteed 0 cornea pokes
    let rel2 = q - c;
    let r2 = length(rel2);
    let u2 = rel2 / max(r2, 1e-6);
    let th2 = acos(clamp(dot(u2, fwd), -1.0, 1.0));
    let r_min2 = s * sample_cornea_r(th2) + clear_cm;
    if r2 < r_min2 {
        q = c + u2 * r_min2;
    }
    return q;
}

@compute @workgroup_size(64)
fn eyelid_cornea(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    if i >= NUM_VERTS {
        return;
    }
    let inp = BodyInB[i];
    let enable_eyelid = PoseParams[17].y;
    let emeta = EyeMeta[i];
    let code = u32(round(emeta.x));
    if enable_eyelid < 0.5 || code == 0u {
        BodyEye[i] = inp;
        return;
    }

    let side = code >> 4u;    // 1 = left eye, 2 = right eye
    let role = code & 15u;    // 1=up_margin, 2=lo_margin, 3=canthus, 4=ext_orbital, 5=in_ring_1(wetline), 6=in_rings_2_3
    let bell_w = emeta.y;
    let up_w = emeta.z;
    let delta_t = emeta.w + PoseParams[18].x; // per-vertex target clearance + global eye clearance bias

    let eye_cs = select(PoseParams[10], PoseParams[9], side == 1u);
    let eye_fb = select(PoseParams[12], PoseParams[11], side == 1u);
    let c = eye_cs.xyz;
    let s = eye_cs.w;
    let fwd = unit3(eye_fb.xyz);
    let blink_w = eye_fb.w;
    let bw = smoothstep(0.05, 0.85, blink_w);
    let seam_bias = PoseParams[18].w; // default 0.78 (78% upper / 22% lower closure)

    let links = EyeLinks[i];
    let nn_up = u32(round(links.x));
    let nn_lo = u32(round(links.y));
    let y_guard = links.z;
    let carry_w = links.w;

    let pu_raw = BodyInB[nn_up].xyz;
    let pl_raw = BodyInB[nn_lo].xyz;

    // Anchor target positions for paired upper/lower margin vertices
    let pu_open = project_cornea(pu_raw, c, s, fwd, 0.046 + PoseParams[18].x);
    let pl_open = project_cornea(pl_raw, c, s, fwd, 0.046 + PoseParams[18].x);

    let p_seam_raw = mix(pu_raw, pl_raw, seam_bias);
    let p_seam = project_cornea(p_seam_raw, c, s, fwd, 0.048 + PoseParams[18].x);
    let pu_blink = project_cornea(p_seam + vec3f(0.0, 0.0055, 0.0), c, s, fwd, 0.048 + PoseParams[18].x);
    let pl_blink = project_cornea(p_seam + vec3f(0.0, -0.0055, 0.0), c, s, fwd, 0.048 + PoseParams[18].x);

    let pu_tgt = mix(pu_open, pu_blink, bw);
    let pl_tgt = mix(pl_open, pl_blink, bw);
    let du = pu_tgt - pu_raw;
    let dl = pl_tgt - pl_raw;

    var p = inp.xyz;
    if role == 1u {
        p = pu_tgt;
    } else if role == 2u {
        p = pl_tgt;
    } else if role == 3u {
        // Canthus anchor: enforce strict cornea clearance
        p = project_cornea(p, c, s, fwd, delta_t);
    } else if role == 4u {
        // Exterior orbital patch: smooth geodesic bell propagation + non-crossing guard + cornea slide
        let d_prop = mix(dl, du, up_w);
        p = p + bell_w * d_prop;
        if bw > 0.3 && abs(y_guard) > 1e-4 {
            if y_guard > 0.0 {
                p.y = max(p.y, mix(p.y, p_seam.y + y_guard, bw));
            } else {
                p.y = min(p.y, mix(p.y, p_seam.y + y_guard, bw));
            }
        }
        p = project_cornea(p, c, s, fwd, delta_t);
    } else if role == 5u {
        // Visible wetline (in_ring_1): carry with margin, prevent crossing, strictly clear cornea
        let d_prop = mix(dl, du, up_w);
        p = p + carry_w * d_prop;
        if bw > 0.3 && abs(y_guard) > 1e-4 {
            if y_guard > 0.0 {
                p.y = max(p.y, mix(p.y, p_seam.y + y_guard, bw));
            } else {
                p.y = min(p.y, mix(p.y, p_seam.y + y_guard, bw));
            }
        }
        p = project_cornea(p, c, s, fwd, delta_t);
    } else if role == 6u {
        // Occluded inner socket rings 2..3: carry gently with blink closure only
        let d_prop = mix(dl, du, up_w);
        p = p + carry_w * d_prop * bw;
    }

    BodyEye[i] = vec4f(p, inp.w);
}

// =========================================================================
// PASS 4: Rank-16 Distilled Elastic Drape + Analytic sdRoundCone Tusk Clamp
// =========================================================================
fn sd_round_cone_grad(p: vec3f, a: vec3f, b: vec3f, r1: f32, r2: f32) -> vec4f {
    let ba = b - a;
    let l2 = max(dot(ba, ba), 1e-10);
    let rr = r1 - r2;
    let a2 = max(l2 - rr * rr, 1e-10);
    let il2 = 1.0 / l2;
    let pa = p - a;
    let y = dot(pa, ba);
    let z = y - l2;
    let proj = pa * l2 - ba * y;
    let x2 = dot(proj, proj);
    let y2 = y * y * l2;
    let z2 = z * z * l2;
    let k = sign(rr) * rr * rr * x2;
    if sign(z) * a2 * z2 > k {
        let pb = p - b;
        let d = length(pb);
        return vec4f(pb / max(d, 1e-7), d - r2);
    }
    if sign(y) * a2 * y2 < k {
        let d = length(pa);
        return vec4f(pa / max(d, 1e-7), d - r1);
    }
    let sd = (sqrt(max(x2 * a2 * il2, 0.0)) + y * rr) * il2 - r1;
    let L = sqrt(l2);
    let u_axis = ba / L;
    let rad_vec = pa - (y * il2) * ba;
    let rad_u = unit3(rad_vec);
    let cos_a = sqrt(a2) / L;
    let sin_a = rr / L;
    let grad = unit3(cos_a * rad_u + sin_a * u_axis);
    return vec4f(grad, sd);
}

fn smooth_push_dir(g: vec3f, n_ref: vec3f) -> vec3f {
    let d = dot(g, n_ref);
    let w_fwd = 1.0 / (1.0 + exp(clamp((d - 0.30) / 0.18, -20.0, 20.0)));
    return unit3((1.0 - 0.55 * w_fwd) * g + (1.15 * w_fwd) * n_ref);
}

@compute @workgroup_size(64)
fn drape_tusk(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    if i >= NUM_VERTS {
        return;
    }
    let inp = BodyInC[i];
    let enable_drape = PoseParams[17].z;
    let enable_tusk = PoseParams[17].w;
    let dm = DrapeMeta[i];
    let drape_idx = i32(round(dm.x));
    let tusk_clamp_mask = dm.y;
    let skin_ext_flag = dm.z;

    // Cleanly gate off both drape and tusk clamp on humans (rA_L <= 0.001)
    let has_tusks = PoseParams[13].w > 0.001;
    let do_drape = enable_drape > 0.5 && drape_idx >= 0 && has_tusks;
    let do_tusk = enable_tusk > 0.5 && tusk_clamp_mask > 0.5 && has_tusks;

    if !do_drape && !do_tusk {
        Body[i] = inp;
        return;
    }

    var p = inp.xyz;

    // Compute local orthonormal skin-tangent frame F_v = [T_v, B_v, N_v] live from 1-ring
    let start = u32(Stars[i]);
    let end = u32(Stars[i + 1u]);
    var nsum = vec3f(0.0);
    for (var j = start; j < end; j++) {
        let nb = vec2u(Ring[j]);
        let ea = BodyInC[nb.x].xyz - p;
        let eb = BodyInC[nb.y].xyz - p;
        nsum += cross(ea, eb);
    }
    let N_v = unit3(nsum);

    // 1. Compact Rank-16 Distilled Elastic Drape Warm-Start in Local Skin-Tangent Frame
    if do_drape {
        var ref_vec = vec3f(1.0, 0.0, 0.0);
        if abs(N_v.x) > 0.9 {
            ref_vec = vec3f(0.0, 0.0, 1.0);
        }
        let T_v = unit3(ref_vec - dot(ref_vec, N_v) * N_v);
        let B_v = unit3(cross(N_v, T_v));

        let base = u32(drape_idx) * 17u;
        var d_loc = DrapeBasis[base].xyz; // mean residual in tangent frame
        let c0 = PoseParams[19];
        let c1 = PoseParams[20];
        let c2 = PoseParams[21];
        let c3 = PoseParams[22];

        d_loc += c0.x * DrapeBasis[base + 1u].xyz;
        d_loc += c0.y * DrapeBasis[base + 2u].xyz;
        d_loc += c0.z * DrapeBasis[base + 3u].xyz;
        d_loc += c0.w * DrapeBasis[base + 4u].xyz;
        d_loc += c1.x * DrapeBasis[base + 5u].xyz;
        d_loc += c1.y * DrapeBasis[base + 6u].xyz;
        d_loc += c1.z * DrapeBasis[base + 7u].xyz;
        d_loc += c1.w * DrapeBasis[base + 8u].xyz;
        d_loc += c2.x * DrapeBasis[base + 9u].xyz;
        d_loc += c2.y * DrapeBasis[base + 10u].xyz;
        d_loc += c2.z * DrapeBasis[base + 11u].xyz;
        d_loc += c2.w * DrapeBasis[base + 12u].xyz;
        d_loc += c3.x * DrapeBasis[base + 13u].xyz;
        d_loc += c3.y * DrapeBasis[base + 14u].xyz;
        d_loc += c3.z * DrapeBasis[base + 15u].xyz;
        d_loc += c3.w * DrapeBasis[base + 16u].xyz;

        let drape_scale = PoseParams[18].z;
        p += drape_scale * (T_v * d_loc.x + B_v * d_loc.y + N_v * d_loc.z);
    }

    // 2. 1-Pass Analytic sdRoundCone Unilateral Lip-over-Tusk Clamp (Jaw SE(3)-Coupled Live)
    if do_tusk {
        let A_L = apply_rigid_xf(PoseParams[0], PoseParams[1], PoseParams[2], PoseParams[13].xyz);
        let rA_L = PoseParams[13].w;
        let B_L = apply_rigid_xf(PoseParams[0], PoseParams[1], PoseParams[2], PoseParams[14].xyz);
        let rB_L = PoseParams[14].w;

        let A_R = apply_rigid_xf(PoseParams[0], PoseParams[1], PoseParams[2], PoseParams[15].xyz);
        let rA_R = PoseParams[15].w;
        let B_R = apply_rigid_xf(PoseParams[0], PoseParams[1], PoseParams[2], PoseParams[16].xyz);
        let rB_R = PoseParams[16].w;

        let clear_cm = PoseParams[18].y;
        let cL = sd_round_cone_grad(p, A_L, B_L, rA_L, rB_L);
        let cR = sd_round_cone_grad(p, A_R, B_R, rA_R, rB_R);
        let use_r = cR.w < cL.w;
        let c_min = select(cL, cR, use_r);
        let A_min = select(A_L, A_R, use_r);
        let B_min = select(B_L, B_R, use_r);

        if c_min.w < clear_cm {
            // Lower lip (near tusk root) wraps forward smoothly; upper lip (near fang tip) slides along true cone normal
            let ba_min = B_min - A_min;
            let t_axis = clamp(dot(p - A_min, ba_min) / max(dot(ba_min, ba_min), 1e-6), 0.0, 1.0);
            let upper_tip_w = smoothstep(0.42, 0.72, t_axis);
            let n_guide = select(unit3(vec3f(sign(p.x) * 0.25, 0.0, 1.0)), N_v, skin_ext_flag > 0.5);
            let d_fwd = smooth_push_dir(c_min.xyz, n_guide);
            let d_push = unit3(mix(d_fwd, c_min.xyz, upper_tip_w));
            let step_len = (clear_cm - c_min.w) / max(dot(d_push, c_min.xyz), 0.38);
            p += d_push * step_len;

            // Exact unilateral safety guard on both tusks -> guarantees 0.0000 mm tusk overlap
            let gL = sd_round_cone_grad(p, A_L, B_L, rA_L, rB_L);
            if gL.w < clear_cm {
                p += gL.xyz * (clear_cm - gL.w + 0.002);
            }
            let gR = sd_round_cone_grad(p, A_R, B_R, rA_R, rB_R);
            if gR.w < clear_cm {
                p += gR.xyz * (clear_cm - gR.w + 0.002);
            }
        }
    }

    Body[i] = vec4f(p, inp.w);
}

// =========================================================================
// PASS 5: 1-Ring Smooth Normals + Laplacian Convexity AO + Edge Compression Strain
// =========================================================================
@compute @workgroup_size(64)
fn normals_strain(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    if i >= NUM_VERTS {
        return;
    }
    let p = BodyIn[i].xyz;
    let p_rest = Rest[i * 3u].xyz;
    let start = u32(Stars[i]);
    let end = u32(Stars[i + 1u]);
    var nsum = vec3f(0.0);
    var rest_sum = vec3f(0.0);
    var lap = vec3f(0.0);
    var comp_sum = 0.0;
    var count = 0.0;
    for (var j = start; j < end; j++) {
        let nb = vec2u(Ring[j]);
        let a = BodyIn[nb.x].xyz - p;
        let b = BodyIn[nb.y].xyz - p;
        nsum += cross(a, b);
        let curr_len = sqrt(max(dot(a, a), 1e-12));
        lap += a / curr_len;
        let a_rest = Rest[nb.x * 3u].xyz - p_rest;
        rest_sum += cross(a_rest, Rest[nb.y * 3u].xyz - p_rest);
        let rest_len = sqrt(max(dot(a_rest, a_rest), 1e-12));
        // Positive compression only when skin bunches/folds on the final post-contact mesh
        comp_sum += max(0.0, (rest_len - curr_len) / max(rest_len, 1e-4));
        count += 1.0;
    }
    let n = unit3(nsum);
    let inv_c = 1.0 / max(count, 1.0);
    let ao = clamp(1.0 - max(0.0, dot(lap * inv_c, n)) * 1.15, 0.34, 0.999);
    let strain = clamp((comp_sum * inv_c) * 5.2, 0.0, 0.995);
    // Unpack in fragment/vertex shader: ao = floor(n_pack.w) / 1024.0; strain = fract(n_pack.w);
    OutNormals[i] = vec4f(n, floor(clamp(ao, 0.0, 0.999) * 1024.0) + strain);

    // Fit posed edges to the fold atlas rest frame. F^T F removes rigid motion.
    // The second half of the table leaves the packed normal rows intact.
    let nr = unit3(rest_sum);
    let t = unit3(cross(vec3f(0.0, 1.0, 0.0), nr));
    let b = cross(nr, t);
    var a2 = vec3f(1e-6, 0.0, 1e-6);
    var m0 = vec3f(0.0);
    var m1 = vec3f(0.0);
    for (var j = start; j < end; j++) {
        let k = vec2u(Ring[j]).x;
        let r = Rest[k * 3u].xyz - p_rest;
        let c = BodyIn[k].xyz - p;
        let q = vec2f(dot(r, t), dot(r, b));
        let w = 1.0 / max(dot(r, r), 1e-6);
        a2 += w * vec3f(q.x * q.x, q.x * q.y, q.y * q.y);
        m0 += w * q.x * c;
        m1 += w * q.y * c;
    }
    let dt = max(a2.x * a2.z - a2.y * a2.y, 1e-9);
    let f0 = (m0 * a2.z - m1 * a2.y) / dt;
    let f1 = (m1 * a2.x - m0 * a2.y) / dt;
    OutNormals[NUM_VERTS + i] = vec4f(dot(f0, f0) - 1.0, dot(f0, f1), dot(f1, f1) - 1.0, 0.0);
}
