// Apply the same shift and scale at every radius on this meridian.
// weights and axes specify the strength and orientation in radians of
// a twofold and a threefold cross-section. The polar area is unchanged.
// Returns the new angle and radial multiplier.
fn ovalize(angle:f32,weights:vec2f,axes:vec2f)->vec2f {
    let w=weights*(.54/max(.54,abs(weights.x)+abs(weights.y)));
    let k=vec2f(2.,3.);
    let phase=k*(angle-axes);
    let jacobian=1.+dot(w,cos(phase));
    return vec2f(angle+dot(w,sin(phase)/k),inverseSqrt(jacobian));
}
