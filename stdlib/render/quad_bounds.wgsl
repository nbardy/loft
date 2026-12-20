@group(1) @binding(0) var<storage,read_write> QuadBvh:array<vec4u>;
const QUAD_LEAF=0x80000000u;
fn bound_pair(node:u32,lo:vec3f,left:u32,hi:vec3f,right:u32) {
    QuadBvh[2u*node-1u]=vec4u(bitcast<vec3u>(lo),left);
    QuadBvh[2u*node]=vec4u(bitcast<vec3u>(hi),right);
}
fn empty_tile(node:u32){
    // The slab test sorts its intersections, including inverted bounds.
    // A zero-count packet stays empty even when the ray hits the origin.
    bound_pair(node,vec3f(0.),QUAD_LEAF,vec3f(0.),0u);
}
fn merge_tiles(node:u32) {
    let left=4u*node-1u;
    let a=QuadBvh[left];
    let b=QuadBvh[left+1u];
    let c=QuadBvh[left+2u];
    let d=QuadBvh[left+3u];
    if b.w==0u && d.w==0u {empty_tile(node);return;}
    let x=bitcast<vec3f>(a.xyz);
    let y=bitcast<vec3f>(b.xyz);
    let u=bitcast<vec3f>(c.xyz);
    let v=bitcast<vec3f>(d.xyz);
    let lo=select(select(min(x,u),x,d.w==0u),u,b.w==0u);
    let hi=select(select(max(y,v),y,d.w==0u),v,b.w==0u);
    bound_pair(node,lo,left,hi,left+2u);
}
