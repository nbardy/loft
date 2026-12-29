// A packed interval with internal optical length z intercepts
// 1-exp(-z) of its footprint. Normalize by the optically thin
// area. Occlusion changes cross section without changing mass.
fn open_area(z:f32)->f32 {
    if z<.025 {return 1.-z*(.5-z*(1./6.-z/24.));}
    return (1.-exp(-z))/z;
}
