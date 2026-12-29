// SPDX-License-Identifier: Apache-2.0
//@import "understory.wgsl"

// These two load passes join the terrain and plant generators.
@compute @workgroup_size(8,8,1) fn rest_cs(@builtin(global_invocation_id) ij:vec3u) {
    if ij.x>=256u || ij.y>=340u { return; }
    let k = ij.x+ij.y*256u;
    var r:Record;
    if k<86185u { r=bake_corner(k); }
    if k>=86272u && k<86668u { r=branch_segment(k-86272u); }
    if k>=BANK_MASK_BASE && k<BANK_MASK_BASE+BANK_TILES.x*BANK_TILES.y { r.p=bank_mask(k-BANK_MASK_BASE); }
    textureStore(RestOut,rest_px(k),r.p);
    textureStore(RestOut,rest_px(k)+vec2i(1,0),r.n);
}

@compute @workgroup_size(64) fn grow_flora(@builtin(global_invocation_id) id:vec3u) {
    if id.x<2296u { InstWrite[id.x]=place(id.x); }
    if id.x>=17850u { return; }
    let corners = array(vec2f(0,0),vec2f(1,0),vec2f(1,1),vec2f(0,1));
    for(var j=0u;j<4u;j++) { FloraWrite[4u*id.x+j]=grow_pair(id.x,corners[j]); }
}
