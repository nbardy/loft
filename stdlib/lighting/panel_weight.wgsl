// Normalising rows independently violates reciprocity and can create
// energy when a large patch faces several tiny ones. One symmetric bound
// applies to both directions. Every row stays at or below one.
fn weight(i:u32,j:u32)->f32 {
    return factor(i,j)/max(1.,max(ViewSums[i].once.w,ViewSums[j].once.w));
}
