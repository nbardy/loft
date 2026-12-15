{{VIEW}}
{{GRID}}
{{FIELD}}
@group(1) @binding(6) var<storage,read_write> Radiance:array<atomic<u32>>;

// One dispatch per level. Read only children in the previous range.
// The two successive slabs are each a four-cell footprint. Compose
// their transmittance, symmetrising the colour for both ray directions.
fn rgReduce(grid:u32,level:u32,i:u32) {
    let size=rgSize(level);
    if i>=size.x*size.y*size.z {return;}
    let p=vec3u(i%size.x,(i/size.x)%size.y,i/(size.x*size.y));
    let child=size*2u;
    let base=rgBase(grid,level-1u)+rgIndex(child,2u*p);
    var sum=vec4f(0.);
    for(var j=0u;j<8u;j++){
        let offset=(j&1u)+child.x*(((j>>1u)&1u)+child.y*(j>>2u));
        let word=atomicLoad(&Radiance[base+offset]);
        if word!=0u {sum+=rgDecode(word);}
    }
    let mean=.125*sum;
    let result=mean*(2.-mean.a);
    atomicStore(&Radiance[rgBase(grid,level)+i],rgEncode(result));
}

@compute @workgroup_size(128)
fn emptyField(@builtin(global_invocation_id) id:vec3u) {
    if !rgActive(id.y) {return;}
    atomicStore(&Radiance[rgBase(id.y,0u)+id.x],0u);
}

@compute @workgroup_size(128)
fn halfField(@builtin(global_invocation_id) id:vec3u) {
    if rgActive(id.y) {rgReduce(id.y,1u,id.x);}
}
@compute @workgroup_size(128)
fn quarterField(@builtin(global_invocation_id) id:vec3u) {
    if rgActive(id.y) {rgReduce(id.y,2u,id.x);}
}
@compute @workgroup_size(128)
fn eighthField(@builtin(global_invocation_id) id:vec3u) {
    if rgActive(id.y) {rgReduce(id.y,3u,id.x);}
}
