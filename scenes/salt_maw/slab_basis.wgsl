// The same partition of unity moves a column out of the bed and
// distributes its detached volume. One basis integrates to one cell.
fn slab_basis(x:vec2f)->f32 {
    let r=abs(x);
    let a=1.5-r;
    let w=select(.5*a*a,.75-r*r,r<vec2f(.5));
    return w.x*w.y;
}
