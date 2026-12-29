// The full bed feeds all three views. A centroid test hid entire
// triangles even when the camera and the sun could see half the face.
@group(1) @binding(0) var<storage,read_write> QuadBvh:array<vec4u>;
@group(1) @binding(1) var<storage,read> BedCut:array<f32>;
@compute @workgroup_size(128) fn trim(@builtin(global_invocation_id) id:vec3u){
    let options={{OPTIONS}}();
    if {{COUPLING}}()<=0. || frame.eye.w<0. || frame.eye.w>6. || options.x<=0. || options.y<=0. {return;}
    // Each lane owns one tile and all eight triangles in its leaf.
    // patches.wgsl leaves tiles [41472,49152) empty, i.e. 184320 free
    // vertex rows. Reserve 8*16384 of them for signed corner distances.
    let node=2u*(65536u+49152u+id.x);
    if QuadBvh[node].w==0u {return;}
    let first=QuadBvh[node-1u].w&0x3fffffffu;
    let base=4u*65536u+24u*41472u+8u*id.x;
    var count=0u;
    var partial=false;
    var signs:array<vec3f,8>;
    for(var j=0u;j<8u;j++){
        let k=first+3u*j;
        let a=QuadBvh[k].w-150721u;
        let b=QuadBvh[k+1u].w-150721u;
        let c=QuadBvh[k+2u].w-150721u;
        let cut=vec3f(BedCut[a],BedCut[b],BedCut[c]);
        signs[j]=cut;
        if all(cut<vec3f(0.)) {count++;}
        else if any(cut<vec3f(0.)) {partial=true;}
    }
    if count==8u {QuadBvh[node].w=0u;return;}
    if count==0u && !partial {return;}
    for(var j=0u;j<8u;j++){
        QuadBvh[base+j]=vec4u(bitcast<vec3u>(signs[j]),0u);
    }
    // Leave the original corners and barycentric chart intact.
    QuadBvh[node].w=0x80000000u|(base<<8u)|8u;
}
