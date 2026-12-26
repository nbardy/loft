// The density and its premultiplied source terms share a single coordinate
// map. Each shear leaves its two arguments fixed, so det J = 1. For the
// light cache we need the *inverse*: find the world point owned by a texel.
// A fixed world-space length keeps folds from scaling as the box widens.
fn fold_motion()->vec4f {
    let flow={{FOLD_WIND}}();
    let offset=frame.eye.w*vec3f(flow.y+1.65,5.7,flow.z);
    return vec4f(offset,flow.x);
}
{{SHEARS}}
