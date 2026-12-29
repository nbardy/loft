// SPDX-License-Identifier: Apache-2.0
//@import "../../stdlib/lighting/canopy_bake.wgsl"

// Reuse the canopy grid's bindings, traversal and emission convention. Only
// the incident lighting changes here, leaving other scenes' cg_return intact.
@compute @workgroup_size(8, 8, 1)
fn rav_return_cs(@builtin(global_invocation_id) id: vec3u) {
    let vox = textureLoad(Vox, id.xy, 0);
    if vox.a <= 0.002 {
        textureStore(ExitantOut, id.xy, vec4f(0.0));
        return;
    }
    let c = vec3i(cg_unaddr(id.xy, CG_DIMS));
    let start = (vec3f(c) + 0.5) * 0.5;
    var sky = cg_trace(Coarse, CG_COARSE_DIMS, start, vec3f(0.0, 1.0, 0.0)).a;
    for (var j = 0u; j < 8u; j++) {
        sky += cg_trace(Coarse, CG_COARSE_DIMS, start, cg_upper(j)).a;
    }
    let dx = vec3i(1, 0, 0);
    let dy = vec3i(0, 1, 0);
    let dz = vec3i(0, 0, 1);
    let n = rc_safe_norm(vec3f(cg_opacity(c-dx) - cg_opacity(c+dx),
                              cg_opacity(c-dy) - cg_opacity(c+dy),
                              cg_opacity(c-dz) - cg_opacity(c+dz)));
    // Match SUN in ravine_common, then sample the high opening over the sandbar.
    let suns = array(vec3f(0.2994018, 0.7584845, -0.5788435), normalize(vec3f(0.18, 0.88, -0.15)));
    let weights = array(0.70, 0.30);
    var solar = 0.0;
    for (var i = 0u; i < 2u; i++) {
        let vis = cg_trace(Coarse, CG_COARSE_DIMS, start, suns[i]).a;
        solar += weights[i] * vis * (0.28 + 0.72 * max(dot(n, suns[i]), 0.0));
    }
    let diffuse = min(vox.rgb, vec3f(vox.a));
    let emission = vox.rgb - diffuse;
    let irradiance = vec3f(1.45 * sky / 9.0) + vec3f(4.25, 3.72, 2.78) * solar;
    textureStore(ExitantOut, id.xy, vec4f(diffuse * irradiance + emission, vox.a));
}
