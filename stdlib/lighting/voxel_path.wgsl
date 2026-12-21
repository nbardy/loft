// Optical depth in a piecewise constant medium, starting at a cell
// centre. Provide extinction_at(cell:vec3i) in inverse metres. The
// direction is a world-space unit vector and cell widths are in metres.
fn voxel_depth(start:vec3i,direction:vec3f,spacing:vec3f,extent:vec3i)->f32 {
    let delta=spacing/max(vec3f(1.e-20),abs(direction));
    let step_cell=vec3i(sign(direction));
    var crossing=.5*delta;
    var cell=start;
    var t=0.;
    var depth=0.;
    for(var k=0;k<extent.x+extent.y+extent.z;k++){
        let end=min(crossing.x,min(crossing.y,crossing.z));
        depth+=extinction_at(cell)*(end-t);
        // At a shared edge a ray enters both next cells at once.
        let axes=crossing<=vec3f(end);
        cell+=select(vec3i(0),step_cell,axes);
        if any(cell<vec3i(0)) || any(cell>=extent) {break;}
        crossing+=select(vec3f(0.),delta,axes);
        t=end;
    }
    return depth;
}
