// SPDX-License-Identifier: Apache-2.0
//@import "../../stdlib/character/portrait_lens.wgsl"
//@import "../../stdlib/character/uruk_anatomy.wgsl"
const UR_SHAPE = UrukShape(6.1,5.8,8.2,23.5,.19);

// Sorted scene parameters begin after the three reserved rows:
// 3: clay, 4: closeup, 5: expr_mode, 6: expr_weight, 7: light_mode, 8: pitch, 9: snarl, 10: yaw.
@group(0) @binding(2) var<storage,read> loft_params: array<vec4f>;
fn ur_clay() -> bool { return loft_params[3].x>=.5; }
fn ur_crop() -> u32 { return u32(round(loft_params[4].x)); }
fn ur_expr_mode() -> f32 { return clamp(loft_params[5].x, 0., 3.); }
fn ur_expr_weight() -> f32 { return saturate(loft_params[6].x); }
fn ur_light() -> u32 { return u32(round(loft_params[7].x)); }
fn ur_pitch() -> f32 { return loft_params[8].x; }
fn ur_snarl() -> f32 { return saturate(loft_params[9].x); }
fn ur_yaw() -> f32 { return loft_params[10].x; }

fn ur_camera(size: vec2f) -> PLENS_Camera {
    // 85 mm square crop. At profile, pivot on the whole skull including
    // the hair curtain so the nose has room at the edge of the frame.
    let turn = smoothstep(0.,90.,abs(ur_yaw()));
    let center = vec4f(0,264,mix(60.,20.,turn),1260.);
    let shots = array<vec4f,7>(center,vec4f(0,223,132,354),
        vec4f(30,310,115,294),vec4f(51,270,111,265),
        vec4f(-12,336,111,285),vec4f(107,262,36,352),vec4f(80,135,112,412));
    let shot = shots[ur_crop()];
    return plens_camera_at(shot.xyz,shot.w,85.,vec2f(ur_yaw(),ur_pitch()),size);
}

@vertex fn ur_screen(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(vec2f(vec2u((i<<1u)&2u,i&2u))*2.-1.,0,1);
}
