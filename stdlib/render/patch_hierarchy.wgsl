// Keys are normalized to the supplied scene bounding box before Morton sorting.
fn interleave(x:u32)->u32 {
    var t=x&1023u; t=(t|(t<<16u))&0x030000ffu;t=(t|(t<<8u))&0x0300f00fu;
    t=(t|(t<<4u))&0x030c30c3u;return (t|(t<<2u))&0x09249249u;
}
fn less_key(a:Key,b:Key)->bool { return a.code<b.code || (a.code==b.code && a.id<b.id); }
// One workgroup owns this retained hierarchy. Each storageBarrier covers every
// producer for its next level, including the final publication of the root.
fn build_hierarchy(lane:u32){
    for(var i=lane;i<NPATCH;i+=256u){
        let p=Patches[i];let c=(p.p[0].xyz+p.p[1].xyz+p.p[2].xyz+p.p[3].xyz)*.25;
        let v=vec3u(saturate((c-PATCH_BOUNDS_MIN)/PATCH_BOUNDS_EXTENT)*1023);
        let code=interleave(v.x)|(interleave(v.y)<<1u)|(interleave(v.z)<<2u);
        Keys[i]=Key(select(0xffffffffu,code,p.n[0].w>0),i);
    }
    storageBarrier();
    for(var k=2u;k<=NPATCH;k*=2u){for(var j=k/2u;j>0u;j/=2u){
        for(var pair=lane;pair<NPATCH/2u;pair+=256u){
            let i=(pair/j)*2u*j+(pair%j);let o=i+j;let a=Keys[i];let b=Keys[o];
            if less_key(b,a)==((i&k)==0u){Keys[i]=b;Keys[o]=a;}
        }
        storageBarrier();
    }}
    for(var i=lane;i<NPATCH;i+=256u){
        let id=Keys[i].id;let p=Patches[id];
        var lo=min(min(p.p[0].xyz,p.p[1].xyz),min(p.p[2].xyz,p.p[3].xyz))-.00005;
        var hi=max(max(p.p[0].xyz,p.p[1].xyz),max(p.p[2].xyz,p.p[3].xyz))+.00005;
        if p.n[0].w==0 {lo=vec3f(1e6);hi=vec3f(-1e6);}
        Nodes[NPATCH+i]=Node(lo,id,hi,0u);
    }
    storageBarrier();
    for(var base=NPATCH/2u;base>0u;base/=2u){
        for(var j=lane;j<base;j+=256u){
            let i=base+j;let a=Nodes[2u*i];let b=Nodes[2u*i+1u];
            Nodes[i]=Node(min(a.lo,b.lo),0u,max(a.hi,b.hi),0u);
        }
        storageBarrier();
    }
    if lane==0u {Nodes[1].pad=1u;}
}
