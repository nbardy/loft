// SPDX-License-Identifier: Apache-2.0
// Canonical 53 GNM Head v4 facial landmark vertex IDs, mirror slots, rest-space
// coordinates (mm, +X subject-left, +Y up, +Z anterior), and 8 anatomical region
// anchors verified against out/character-weights/gnm_head.npz `mirror_indices`.
//
// Binding-free reusable stdlib module (0 storage bindings, 0 holes).
//
// Mirror-audit corrections vs raw Dropsit (Dec 29, 2026) article notes:
//   - Upper lid medial R: 7268 -> 7269 (exact mirror_indices[1141] == 7269)
//   - Upper lid lateral R: 11035 -> 7279 (exact mirror_indices[1151] == 7279)
//   - Nostril inner R:     8103 -> 8102 (exact mirror_indices[1974] == 8102)
//   - Mouth corner L:      4572 -> 4573 (exact mirror_indices[10701] == 4573;
//                                        sits in both upper_lip_region & lower_lip_region)
//   - Lip seam outer R:   10803 -> 10787 (exact mirror_indices[4659] == 10787;
//                                         matches lower_lip wet ring 4 seam)

const GNM_LANDMARK_COUNT: u32 = 53u;
const GNM_HEAD_V4_VERTS: u32 = 17821u;
const GNM_HEAD_V4_QUADS: u32 = 17662u;
const GNM_HOCKEY_MASK_VERTS: u32 = 4592u;
const GNM_HOCKEY_MASK_QUADS: u32 = 4430u;

// Compact 8-region anatomical partition of GNM Head v4 (matches skin_wrap.wgsl region_id).
const GNM_REGION_FOREHEAD_BROW: u32 = 0u;
const GNM_REGION_ORBITAL: u32 = 1u;
const GNM_REGION_NOSE: u32 = 2u;
const GNM_REGION_CHEEK_MALAR: u32 = 3u;
const GNM_REGION_UPPER_LIP: u32 = 4u;
const GNM_REGION_LOWER_LIP: u32 = 5u;
const GNM_REGION_JAW_CHIN: u32 = 6u;
const GNM_REGION_RIGID_SHELL: u32 = 7u;
const GNM_REGION_COUNT: u32 = 8u;

// Canonical landmark slot indices (0..52).
const GNM_LM_BROW_MEDIAL_L: u32 = 0u;
const GNM_LM_BROW_MEDIAL_R: u32 = 1u;
const GNM_LM_BROW_MID_L: u32 = 2u;
const GNM_LM_BROW_MID_R: u32 = 3u;
const GNM_LM_BROW_LATERAL_L: u32 = 4u;
const GNM_LM_BROW_LATERAL_R: u32 = 5u;
const GNM_LM_EYE_INNER_L: u32 = 6u;
const GNM_LM_EYE_INNER_R: u32 = 7u;
const GNM_LM_EYE_OUTER_L: u32 = 8u;
const GNM_LM_EYE_OUTER_R: u32 = 9u;
const GNM_LM_UPPER_LID_INNER_L: u32 = 10u;
const GNM_LM_UPPER_LID_INNER_R: u32 = 11u;
const GNM_LM_UPPER_LID_MID_L: u32 = 12u;
const GNM_LM_UPPER_LID_MID_R: u32 = 13u;
const GNM_LM_UPPER_LID_OUTER_L: u32 = 14u;
const GNM_LM_UPPER_LID_OUTER_R: u32 = 15u;
const GNM_LM_LOWER_LID_INNER_L: u32 = 16u;
const GNM_LM_LOWER_LID_INNER_R: u32 = 17u;
const GNM_LM_LOWER_LID_MID_L: u32 = 18u;
const GNM_LM_LOWER_LID_MID_R: u32 = 19u;
const GNM_LM_LOWER_LID_OUTER_L: u32 = 20u;
const GNM_LM_LOWER_LID_OUTER_R: u32 = 21u;
const GNM_LM_NOSE_TIP: u32 = 22u;
const GNM_LM_NOSTRIL_INNER_L: u32 = 23u;
const GNM_LM_NOSTRIL_INNER_R: u32 = 24u;
const GNM_LM_NOSTRIL_OUTER_L: u32 = 25u;
const GNM_LM_NOSTRIL_OUTER_R: u32 = 26u;
const GNM_LM_MOUTH_CORNER_L: u32 = 27u;
const GNM_LM_MOUTH_CORNER_R: u32 = 28u;
const GNM_LM_UPPER_LIP_INNER_L: u32 = 29u;
const GNM_LM_UPPER_LIP_INNER_R: u32 = 30u;
const GNM_LM_UPPER_LIP_OUTER_L: u32 = 31u;
const GNM_LM_UPPER_LIP_OUTER_R: u32 = 32u;
const GNM_LM_UPPER_LIP_CENTER: u32 = 33u;
const GNM_LM_LOWER_LIP_INNER_L: u32 = 34u;
const GNM_LM_LOWER_LIP_INNER_R: u32 = 35u;
const GNM_LM_LOWER_LIP_OUTER_L: u32 = 36u;
const GNM_LM_LOWER_LIP_OUTER_R: u32 = 37u;
const GNM_LM_LOWER_LIP_CENTER: u32 = 38u;
const GNM_LM_LIP_SEAM_INNER_L: u32 = 39u;
const GNM_LM_LIP_SEAM_INNER_R: u32 = 40u;
const GNM_LM_LIP_SEAM_OUTER_L: u32 = 41u;
const GNM_LM_LIP_SEAM_OUTER_R: u32 = 42u;
const GNM_LM_LIP_SEAM_CENTER: u32 = 43u;
const GNM_LM_CHEEKBONE_L: u32 = 44u;
const GNM_LM_CHEEKBONE_R: u32 = 45u;
const GNM_LM_JAW_GONION_L: u32 = 46u;
const GNM_LM_JAW_GONION_R: u32 = 47u;
const GNM_LM_JAW_MID_L: u32 = 48u;
const GNM_LM_JAW_MID_R: u32 = 49u;
const GNM_LM_JAW_FRONT_L: u32 = 50u;
const GNM_LM_JAW_FRONT_R: u32 = 51u;
const GNM_LM_CHIN_CENTER: u32 = 52u;

// Exact 53 GNM Head v4 vertex IDs (all unique, all inside hockey_mask, strictly mirror-closed).
const GNM_LANDMARK_VIDS: array<u32, 53> = array<u32, 53>(
    // Brow ridges (6)
    1440u, 7568u, 965u, 7093u, 1450u, 7578u,
    // Inner eye corners (2)
    1287u, 7415u,
    // Outer eye corners (2)
    1297u, 7425u,
    // Upper eyelids (6)
    1141u, 7269u, 1144u, 7272u, 1151u, 7279u,
    // Lower eyelids (6)
    612u, 6740u, 604u, 6732u, 594u, 6722u,
    // Nose tip (1)
    12296u,
    // Nostrils (4)
    1974u, 8102u, 472u, 6600u,
    // Mouth corners (2)
    4573u, 10701u,
    // Upper lip (5)
    4606u, 10734u, 4605u, 10733u, 12276u,
    // Lower lip (5)
    4585u, 10713u, 4595u, 10723u, 12270u,
    // Lip seam (5)
    4647u, 10775u, 4659u, 10787u, 12282u,
    // Cheekbones (2)
    686u, 6814u,
    // Jawline (6)
    711u, 6839u, 3899u, 10027u, 3857u, 9985u,
    // Chin (1)
    12258u
);

// Mirror slot permutation (involution: mirror[mirror[i]] == i; fixed points are midline).
const GNM_LANDMARK_MIRROR_SLOT: array<u32, 53> = array<u32, 53>(
    1u, 0u, 3u, 2u, 5u, 4u,
    7u, 6u,
    9u, 8u,
    11u, 10u, 13u, 12u, 15u, 14u,
    17u, 16u, 19u, 18u, 21u, 20u,
    22u,
    24u, 23u, 26u, 25u,
    28u, 27u,
    30u, 29u, 32u, 31u, 33u,
    35u, 34u, 37u, 36u, 38u,
    40u, 39u, 42u, 41u, 43u,
    45u, 44u,
    47u, 46u, 49u, 48u, 51u, 50u,
    52u
);

// Anatomical region ID (0..6) for each canonical landmark slot.
const GNM_LANDMARK_REGION: array<u32, 53> = array<u32, 53>(
    0u, 0u, 0u, 0u, 0u, 0u,
    1u, 1u,
    1u, 1u,
    1u, 1u, 1u, 1u, 1u, 1u,
    1u, 1u, 1u, 1u, 1u, 1u,
    2u,
    2u, 2u, 2u, 2u,
    4u, 4u,
    4u, 4u, 4u, 4u, 4u,
    5u, 5u, 5u, 5u, 5u,
    5u, 5u, 5u, 5u, 4u,
    3u, 3u,
    6u, 6u, 6u, 6u, 6u, 6u,
    6u
);

// Ordered 7-point mouth seam from subject-right (-X) to subject-left (+X).
// Vertex IDs: 10701, 10787, 10775, 12282, 4647, 4659, 4573.
const GNM_MOUTH_SEAM_SLOTS: array<u32, 7> = array<u32, 7>(
    28u, 42u, 40u, 43u, 39u, 41u, 27u
);

// Canonical GNM Head v4 neutral template coordinates in millimetres (+Y up, +Z anterior).
const GNM_LANDMARK_REST_MM: array<vec3f, 53> = array<vec3f, 53>(
    vec3f( 17.146, 317.478, 123.241), // [ 0] brow_medial_l   (1440)
    vec3f(-17.137, 317.493, 123.204), // [ 1] brow_medial_r   (7568)
    vec3f( 29.883, 319.780, 120.677), // [ 2] brow_mid_l      (965)
    vec3f(-29.866, 319.770, 120.665), // [ 3] brow_mid_r      (7093)
    vec3f( 43.261, 317.762, 114.631), // [ 4] brow_lateral_l  (1450)
    vec3f(-43.234, 317.679, 114.624), // [ 5] brow_lateral_r  (7578)
    vec3f( 19.403, 300.087, 109.635), // [ 6] eye_inner_l     (1287)
    vec3f(-19.382, 300.133, 109.609), // [ 7] eye_inner_r     (7415)
    vec3f( 43.964, 300.375, 105.825), // [ 8] eye_outer_l     (1297)
    vec3f(-43.994, 300.442, 105.883), // [ 9] eye_outer_r     (7425)
    vec3f( 24.041, 305.393, 114.722), // [10] upper_lid_in_l  (1141)
    vec3f(-23.986, 305.408, 114.741), // [11] upper_lid_in_r  (7269)
    vec3f( 30.656, 307.097, 116.376), // [12] upper_lid_mid_l (1144)
    vec3f(-30.618, 307.153, 116.381), // [13] upper_lid_mid_r (7272)
    vec3f( 37.320, 305.923, 115.050), // [14] upper_lid_out_l (1151)
    vec3f(-37.291, 306.002, 115.039), // [15] upper_lid_out_r (7279)
    vec3f( 24.216, 297.853, 112.853), // [16] lower_lid_in_l  (612)
    vec3f(-24.184, 297.877, 112.848), // [17] lower_lid_in_r  (6740)
    vec3f( 30.358, 297.053, 113.584), // [18] lower_lid_mid_l (604)
    vec3f(-30.318, 297.068, 113.589), // [19] lower_lid_mid_r (6732)
    vec3f( 36.983, 297.074, 112.010), // [20] lower_lid_out_l (594)
    vec3f(-36.951, 297.083, 112.045), // [21] lower_lid_out_r (6722)
    vec3f(  0.098, 268.344, 146.502), // [22] nose_tip        (12296)
    vec3f( 11.134, 261.757, 136.272), // [23] nostril_inner_l (1974)
    vec3f(-11.021, 261.799, 136.266), // [24] nostril_inner_r (8102)
    vec3f( 15.589, 258.644, 128.617), // [25] nostril_outer_l (472)
    vec3f(-15.502, 258.685, 128.567), // [26] nostril_outer_r (6600)
    vec3f( 24.335, 230.943, 119.577), // [27] mouth_corner_l  (4573)
    vec3f(-24.108, 230.871, 119.595), // [28] mouth_corner_r  (10701)
    vec3f(  6.374, 240.501, 133.888), // [29] upper_lip_in_l  (4606)
    vec3f( -6.336, 240.543, 133.870), // [30] upper_lip_in_r  (10734)
    vec3f( 13.861, 238.075, 130.378), // [31] upper_lip_out_l (4605)
    vec3f(-13.749, 238.020, 130.361), // [32] upper_lip_out_r (10733)
    vec3f(  0.018, 239.609, 134.806), // [33] upper_lip_ctr   (12276)
    vec3f(  8.957, 223.601, 131.572), // [34] lower_lip_in_l  (4585)
    vec3f( -8.949, 223.681, 131.599), // [35] lower_lip_in_r  (10713)
    vec3f( 15.457, 225.099, 127.500), // [36] lower_lip_out_l (4595)
    vec3f(-15.406, 225.227, 127.510), // [37] lower_lip_out_r (10723)
    vec3f(  0.008, 223.305, 133.194), // [38] lower_lip_ctr   (12270)
    vec3f(  7.952, 232.817, 129.978), // [39] lip_seam_in_l   (4647)
    vec3f( -7.991, 232.822, 129.933), // [40] lip_seam_in_r   (10775)
    vec3f( 13.899, 232.488, 126.563), // [41] lip_seam_out_l  (4659)
    vec3f(-13.907, 232.465, 126.506), // [42] lip_seam_out_r  (10787)
    vec3f(  0.037, 232.307, 131.251), // [43] lip_seam_ctr    (12282)
    vec3f( 44.934, 271.155, 112.688), // [44] cheekbone_l     (686)
    vec3f(-44.949, 271.065, 112.750), // [45] cheekbone_r     (6814)
    vec3f( 61.163, 226.697,  78.620), // [46] jaw_gonion_l    (711)
    vec3f(-61.156, 226.565,  78.556), // [47] jaw_gonion_r    (6839)
    vec3f( 52.180, 211.506,  86.241), // [48] jaw_mid_l       (3899)
    vec3f(-52.131, 211.448,  86.269), // [49] jaw_mid_r       (10027)
    vec3f( 34.422, 197.008,  99.555), // [50] jaw_front_l     (3857)
    vec3f(-34.340, 196.971,  99.606), // [51] jaw_front_r     (9985)
    vec3f(  0.032, 192.257, 124.799)  // [52] chin_center     (12258)
);

// Anatomical region bounding spheres: xyz = centroid (mm), w = p95 radius (mm).
// Derived directly from GNM Head v4's 20 official facial vertex groups + cranial shell.
const GNM_REGION_ANCHORS_MM: array<vec4f, 8> = array<vec4f, 8>(
    vec4f(-0.030, 318.558, 103.746,  97.117), // 0: forehead_brow
    vec4f( 0.018, 299.240, 110.585,  52.303), // 1: orbital
    vec4f( 0.049, 274.906, 129.147,  30.008), // 2: nose
    vec4f( 0.005, 254.713, 107.987,  73.902), // 3: cheek_malar
    vec4f( 0.051, 237.347, 124.839,  33.069), // 4: upper_lip
    vec4f( 0.033, 221.516, 123.052,  31.524), // 5: lower_lip
    vec4f( 0.012, 221.872,  86.429,  84.015), // 6: jaw_chin
    vec4f(-0.054, 240.182,   5.517, 168.650)  // 7: rigid_shell
);

struct GnmAnatomicalAnchors {
    brow_center_mm: vec3f,
    eye_left_mm: vec3f,
    eye_right_mm: vec3f,
    nose_tip_mm: vec3f,
    mouth_center_mm: vec3f,
    mouth_left_mm: vec3f,
    mouth_right_mm: vec3f,
    cheek_left_mm: vec3f,
    cheek_right_mm: vec3f,
    chin_mm: vec3f,
    ipd_mm: f32,
    face_height_mm: f32,
}

fn gnm_landmark_vid(slot: u32) -> u32 {
    var tbl = GNM_LANDMARK_VIDS;
    return tbl[min(slot, GNM_LANDMARK_COUNT - 1u)];
}

fn gnm_landmark_mirror_slot(slot: u32) -> u32 {
    var tbl = GNM_LANDMARK_MIRROR_SLOT;
    return tbl[min(slot, GNM_LANDMARK_COUNT - 1u)];
}

fn gnm_landmark_mirror_vid(slot: u32) -> u32 {
    return gnm_landmark_vid(gnm_landmark_mirror_slot(slot));
}

fn gnm_landmark_region(slot: u32) -> u32 {
    var tbl = GNM_LANDMARK_REGION;
    return tbl[min(slot, GNM_LANDMARK_COUNT - 1u)];
}

fn gnm_landmark_rest_mm(slot: u32) -> vec3f {
    var tbl = GNM_LANDMARK_REST_MM;
    return tbl[min(slot, GNM_LANDMARK_COUNT - 1u)];
}

fn gnm_is_midline_landmark(slot: u32) -> bool {
    let s = min(slot, GNM_LANDMARK_COUNT - 1u);
    return gnm_landmark_mirror_slot(s) == s;
}

fn gnm_mouth_seam_slot(index_r_to_l: u32) -> u32 {
    var tbl = GNM_MOUTH_SEAM_SLOTS;
    return tbl[min(index_r_to_l, 6u)];
}

fn gnm_mouth_seam_vid(index_r_to_l: u32) -> u32 {
    return gnm_landmark_vid(gnm_mouth_seam_slot(index_r_to_l));
}

fn gnm_region_anchor_mm(region_id: u32) -> vec4f {
    var tbl = GNM_REGION_ANCHORS_MM;
    return tbl[min(region_id, GNM_REGION_COUNT - 1u)];
}

// Smooth spherical membership weight around an anatomical region anchor in GNM rest mm.
fn gnm_region_weight_mm(p_mm: vec3f, region_id: u32, softness_mm: f32) -> f32 {
    let anchor = gnm_region_anchor_mm(region_id);
    let d = distance(p_mm, anchor.xyz);
    let s = max(softness_mm, 1e-3);
    return 1.0 - smoothstep(max(0.0, anchor.w - s), anchor.w + s, d);
}

// Eye aperture centroid from the 8 canonical landmarks around each eye (+X = left).
fn gnm_eye_anchor_mm(left: bool) -> vec3f {
    return select(
        vec3f(-30.841, 301.396, 112.517),
        vec3f( 30.868, 301.357, 112.507),
        left
    );
}

// Canonical landmark-derived anchor bundle for shader framing, region masks, and sculpt rigs.
fn gnm_rest_anchors_mm() -> GnmAnatomicalAnchors {
    let eye_l = gnm_eye_anchor_mm(true);
    let eye_r = gnm_eye_anchor_mm(false);
    let brow = vec3f(0.009, 318.327, 119.507);
    let chin = GNM_LANDMARK_REST_MM[GNM_LM_CHIN_CENTER];
    return GnmAnatomicalAnchors(
        brow,
        eye_l,
        eye_r,
        GNM_LANDMARK_REST_MM[GNM_LM_NOSE_TIP],
        vec3f(0.037, 231.707, 129.928),
        GNM_LANDMARK_REST_MM[GNM_LM_MOUTH_CORNER_L],
        GNM_LANDMARK_REST_MM[GNM_LM_MOUTH_CORNER_R],
        GNM_LANDMARK_REST_MM[GNM_LM_CHEEKBONE_L],
        GNM_LANDMARK_REST_MM[GNM_LM_CHEEKBONE_R],
        chin,
        distance(eye_l, eye_r),
        brow.y - chin.y
    );
}

// Normalize a GNM rest-space position into canonical face coordinates:
//   x in units of half-IPD (~30.85 mm), y = 0 at mouth seam and +1 at brow center,
//   z = 0 at eye plane and +1 at nose tip.
fn gnm_canonical_face_coords(p_mm: vec3f) -> vec3f {
    let a = gnm_rest_anchors_mm();
    let eye_mid = 0.5 * (a.eye_left_mm + a.eye_right_mm);
    let half_ipd = max(0.5 * a.ipd_mm, 1.0);
    let brow_mouth = max(a.brow_center_mm.y - a.mouth_center_mm.y, 1.0);
    let nose_depth = max(a.nose_tip_mm.z - eye_mid.z, 1.0);
    return vec3f(
        (p_mm.x - eye_mid.x) / half_ipd,
        (p_mm.y - a.mouth_center_mm.y) / brow_mouth,
        (p_mm.z - eye_mid.z) / nose_depth
    );
}
