// SPDX-License-Identifier: Apache-2.0
//@import "common_abi.wgsl"
//@import "../../stdlib/character/uruk_oral_lips.wgsl"

@group(1) @binding(0) var<storage,read> HeadGeom: array<vec4u>;
@group(1) @binding(1) var<storage,read> ExprDeltas: array<u32>;
@group(2) @binding(0) var<storage,read_write> SculptOut: array<vec4f>;

const UR_EXPR_HDR = 16u;
const UR_EXPR_VERTS = 18203u;

fn ur_unpack_i8(b: u32) -> f32 {
    let v = b & 255u;
    return select(f32(v), f32(v) - 256.0, v >= 128u);
}

fn ur_expr_hdr(slot: u32) -> vec4f {
    let base = 4u * min(slot, 3u);
    if base + 3u >= arrayLength(&ExprDeltas) {
        return vec4f(0.0, 0.74, 0.20, 0.0);
    }
    return vec4f(
        bitcast<f32>(ExprDeltas[base]),
        bitcast<f32>(ExprDeltas[base + 1u]),
        bitcast<f32>(ExprDeltas[base + 2u]),
        bitcast<f32>(ExprDeltas[base + 3u])
    );
}

fn ur_expr_sample(slot: u32, vid: u32, scale_mm: f32) -> vec4f {
    let idx = UR_EXPR_HDR + min(slot, 3u) * UR_EXPR_VERTS + vid;
    if idx >= arrayLength(&ExprDeltas) { return vec4f(0.0); }
    let w = ExprDeltas[idx];
    return vec4f(
        ur_unpack_i8(w) * scale_mm,
        ur_unpack_i8(w >> 8u) * scale_mm,
        ur_unpack_i8(w >> 16u) * scale_mm,
        f32((w >> 24u) & 255u) / 255.0
    );
}

fn ur_dentition(p: vec3f, upper: bool, tooth: bool, driver: u32, gape: f32) -> vec3f {
    var q = p;
    if tooth {
        let local = (vec2f(vec2u(driver,driver>>8u)&vec2u(255u))-128.)/16.;
        let height = f32((driver>>16u)&255u)/255.;
        q = ural_crown(p,upper,local,height,(driver&0x1000000u)!=0u,driver>>25u);
    }
    return ural_arch(q,upper,tooth,gape);
}

@compute @workgroup_size(64)
fn ur_rig_cs(@builtin(global_invocation_id) id: vec3u) {
    let i = id.x;
    if i>=arrayLength(&HeadGeom) { return; }
    let row = HeadGeom[i];
    let p = vec3f(vec3u(row.x,row.x>>16u,row.y)&vec3u(65535u))/128.-vec3f(256,0,256);
    let flags = row.y>>16u;
    let tissue = flags&7u;
    let tooth = (flags&32u)!=0u;
    let exterior = (flags&64u)!=0u;
    let ring = f32((flags>>9u)&7u);
    // Negative at the rolled crest, positive only inside the swept tube.
    let code = flags>>12u;
    let nasal = select(0.,(f32(code)-2.)/13.,code!=0u);
    let snarl = ur_snarl();
    let ew = ur_expr_weight();
    let em = ur_expr_mode();
    let s0 = u32(floor(em));
    let s1 = min(s0 + 1u, 3u);
    let tf = fract(em);
    let h0 = ur_expr_hdr(s0);
    let h1 = ur_expr_hdr(s1);
    let expr_gape = mix(h0.x, h1.x, tf);
    let legacy_gape = uruk_gape_mm(snarl,UR_SHAPE);
    let gape = mix(legacy_gape, expr_gape, ew);
    var q: vec3f;
    var wrinkle = 0.0;
    switch tissue {
        case 0u: {
            let jaw = f32(row.w)/65535.;
            // Use Loft's zero-flip anatomical jaw hinge for clean 0..23.5 mm opening,
            // layered with ExprDeltas (brow crush, snarl/howl/yell corners, platysma cords & clay sculpt).
            let snarl_expr = saturate(expr_gape / 23.5);
            let snarl_eff = mix(snarl, snarl_expr, ew);
            q = uruk_skin_position(p,jaw,exterior,snarl_eff,UR_SHAPE);
            if ew > 0.001 {
                let d0 = ur_expr_sample(s0, i, h0.z);
                let d1 = ur_expr_sample(s1, i, h1.z);
                let d_expr = mix(d0, d1, tf);
                q += ew * d_expr.xyz;
                wrinkle = clamp(ew * d_expr.w, 0.0, 0.99);
            }
            if exterior && abs(abs(p.x)-31.)<19. && abs(p.y-302.)<18. && p.z>88. {
                q = shpm_globe_guard_mm(q,uruk_eye_center(p.x>0.,UR_SHAPE),14.60,8.98,7.242,.15);
            }
            if ring>0. && ring<6. {
                q = ural_contact(q+ural_roll(p,jaw,ring,snarl_eff),ring);
                // Gently seal resting Neutral lips (expr_gape < 2 mm) so upper incisors stay hidden.
                let neutral_seal = ew * (1.0 - smoothstep(0.5, 2.5, expr_gape)) * smoothstep(5.5, 1.0, ring);
                if neutral_seal > 0.001 && abs(p.x) < 34.0 && p.z > 98.0 {
                    let mid_w = 1.0 - smoothstep(8.0, 32.0, abs(p.x));
                    let dir = select(-1.0, 1.0, jaw > 0.45);
                    q.y += dir * 2.1 * neutral_seal * mid_w;
                }
            }
        }
        case 1u,2u: { q = p-vec3f(0,0,UR_SHAPE.socket_mm); }
        case 3u,4u: { q = ur_dentition(p,tissue==3u,tooth,row.w,gape); }
        default: { q = p-vec3f(0,.74*gape*smoothstep(48.,107.,p.z),3.); }
    }
    // Pack dynamic per-vertex wrinkle tension [0..0.99] into the fractional lane of .w
    // for skin (tissue==0u); pass_bake copies .w verbatim and u32(.w) stays 0u.
    SculptOut[3u*i] = vec4f(q,f32(tissue)+select(0.0,wrinkle,tissue==0u));
    SculptOut[3u*i+1u] = vec4f(p,bitcast<f32>(row.z));
    let height = f32((row.w>>16u)&255u)/255.;
    SculptOut[3u*i+2u] = vec4f(f32((flags>>3u)&1u),f32((flags>>4u)&1u),
        select(nasal,1.,tooth),select(ring,height,tooth));
}
