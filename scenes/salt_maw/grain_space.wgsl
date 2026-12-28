// A stable sun-aligned cell is 0.25 m across. Keep its projection fixed
// on the failing bank as the three lips move through it. z increases
// away from the sun, so a prefix is the path to the source.
fn sand_cell(p:vec3f)->vec3f {
    let l=key();
    let side=normalize(cross(vec3f(0,1,0),l));
    let v=p-vec3f(-27.,{{CLIFF}}().x-4.,0.);
    return 63.5+4.*vec3f(dot(v,side),dot(v,cross(l,side)),-dot(v,l));
}
fn sand_index(cell:vec3u)->u32 {
    return cell.x+128u*cell.y+16384u*cell.z;
}
