{{GEOMETRY}}
{{TYPES}}
@group(1) @binding(0) var<storage,read> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read_write> Nodes:array<Node>;
@group(1) @binding(2) var<storage,read_write> TlasKeys:array<vec2u>;
@group(1) @binding(3) var<storage,read> TlasReady:array<u32>;
fn spread(x:u32)->u32 {
    var v=(x|(x<<16u))&0x030000ffu;v=(v|(v<<8u))&0x0300f00fu;
    v=(v|(v<<4u))&0x030c30c3u;return (v|(v<<2u))&0x09249249u;
}
fn bounds(id:u32)->Node {
    let p=Patches[id];
    if id<MACRO {return patch_box(p,id);}
    if p.n[0].w==0. {return empty_node();}
    let b=Nodes[2u*CAPACITY+1024u*prototype_index(p)+1u];let mat=basis(p);
    let center=.5*(b.lo+b.hi);let c=p.p[0].xyz+mat[0]*center.x+mat[1]*center.y+mat[2]*center.z;let e=.5*(b.hi-b.lo);
    let r=abs(mat[0])*e.x+abs(mat[1])*e.y+abs(mat[2])*e.z+.00002;
    return Node(c-r,0,c+r,id);
}
@compute @workgroup_size(64) fn centroids(@builtin(global_invocation_id) g:vec3u){
    if TlasReady[0]!=0u {return;}
    let b=bounds(g.x);let q=vec3u(1023.*saturate((.5*(b.lo+b.hi)-vec3f(-18,-2,-53))/vec3f(36,22,60)));
    let key=spread(q.x)|(spread(q.y)<<1u)|(spread(q.z)<<2u);
    TlasKeys[g.x]=vec2u(select(0x3fffffffu,key,b.id!=EMPTY),g.x);
}
@compute @workgroup_size(256) fn subtrees(@builtin(workgroup_id) g:vec3u,@builtin(local_invocation_index) lane:u32){
    if TlasReady[0]!=0u {return;}
    let rank=256u*g.x+lane;let id=TlasKeys[CAPACITY+rank].y;
    Nodes[CAPACITY+rank]=bounds(id);storageBarrier();
    for(var w=128u;w!=0u;w/=2u){
        if lane<w {let i=w*(g.x+2048u)+lane;let child=2u*i;Nodes[i]=combine(Nodes[child],Nodes[child+1u],child);}
        storageBarrier();
    }
}
@compute @workgroup_size(256) fn forest(@builtin(local_invocation_index) lane:u32){
    if TlasReady[0]!=0u {return;}
    for(var w=1024u;w!=0u;w/=2u){
        for(var j=lane;j<w;j+=256u){let i=w+j;Nodes[i]=combine(Nodes[i*2u],Nodes[i*2u+1u],i*2u);}
        storageBarrier();
    }
}
