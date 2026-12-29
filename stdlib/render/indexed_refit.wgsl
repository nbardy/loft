// SPDX-License-Identifier: Apache-2.0
// bvhRow, bvhStore and bvhPoint are callbacks into the scene's own tables.
// Threads stride over disjoint blocks. Dependencies between blocks in
// different layers are resolved by dispatch order. Leaves retain original vertex IDs under all deformations.
fn meshRefit(layer:u32,thread:u32,threads:u32) {
    let blocks=bvhRow(layer+1u);
    for(var id=thread;id<blocks.y;id+=threads){
        let desc=bvhRow(blocks.x+(id>>2u))[id&3u];
        for(var i=0u;i<(desc&31u);i++){
            let node=bvhRow((desc>>5u)+(i>>2u))[i&3u];
            let a=bvhRow(node).w;
            let b=bvhRow(node+1u).w;
            var lo=vec3f(1.e30);
            var hi=vec3f(-1.e30);
            if (a&0x80000000u)!=0u {
                // Preserve the clip-table address in the leaf, but never use
                // its tag or row index as a triangle count.
                let count=select(b,b&255u,(b&0x80000000u)!=0u);
                for(var k=0u;k<count*3u;k++){
                    let t=(a&0x3fffffffu)+k;
                    let vertex=bvhRow(t).w;
                    let p=bvhPoint(vertex);
                    bvhStore(t,vec4u(bitcast<vec3u>(p),vertex));
                    lo=min(lo,p);hi=max(hi,p);
                }
                let pad=1.e-6*max(vec3f(1.),max(abs(lo),abs(hi)));
                lo-=pad;hi+=pad;
            }else{
                lo=min(bitcast<vec3f>(bvhRow(a).xyz),bitcast<vec3f>(bvhRow(b).xyz));
                hi=max(bitcast<vec3f>(bvhRow(a+1u).xyz),bitcast<vec3f>(bvhRow(b+1u).xyz));
            }
            bvhStore(node,vec4u(bitcast<vec3u>(lo),a));
            bvhStore(node+1u,vec4u(bitcast<vec3u>(hi),b));
        }
    }
}
