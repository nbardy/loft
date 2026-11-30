{{GEOMETRY}}
struct Key { code:u32,id:u32 }
struct Node { lo:vec3f, id:u32, hi:vec3f, pad:u32 }
@group(1) @binding(0) var<storage,read> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read_write> {{OUTPUT}}:array<Key>;
@group(1) @binding(2) var<storage,read> {{INPUT}}:array<Key>;
@group(1) @binding(3) var<storage,read_write> Nodes:array<Node>;
var<workgroup> keys:array<Key,128>;
fn interleave(x:u32)->u32 {
    var t=x&1023u; t=(t|(t<<16u))&0x030000ffu;t=(t|(t<<8u))&0x0300f00fu;
    t=(t|(t<<4u))&0x030c30c3u;return (t|(t<<2u))&0x09249249u;
}
fn less_key(a:Key,b:Key)->bool { return a.code<b.code || (a.code==b.code && a.id<b.id); }
@compute @workgroup_size(128) fn sort_tiles(@builtin(global_invocation_id) gid:vec3u,@builtin(local_invocation_index) l:u32){
    let i=gid.x; let p=Patches[i]; let center=(p.p[0].xyz+p.p[1].xyz+p.p[2].xyz+p.p[3].xyz)*0.25;
    let v=vec3u(saturate((center-vec3f(-18,-1,-27))/vec3f(36,19,35))*1023);
    let code=interleave(v.x)|(interleave(v.y)<<1u)|(interleave(v.z)<<2u);
    keys[l]=Key(select(0xffffffffu,code,p.n[0].w>0),i);
    workgroupBarrier();
    for(var k=2u;k<=128u;k*=2u){ for(var j=k/2u;j>0u;j/=2u){
        let other=l^j; let a=keys[l]; let b=keys[other]; workgroupBarrier();
        if less_key(b,a)==(((l&k)==0u)==(l<other)) { keys[l]=b; }
        workgroupBarrier();
    }}
    {{OUTPUT}}[i]=keys[l];
}
@compute @workgroup_size(128) fn merge_runs(@builtin(global_invocation_id) gid:vec3u){
    let i=gid.x; let run={{RUN}}u; let start=(i/run)*run; let peer=start^run;
    let k={{INPUT}}[i]; var lo=0u; var hi=run;
    while lo<hi { let mid=(lo+hi)/2u; if less_key({{INPUT}}[peer+mid],k){lo=mid+1u;}else{hi=mid;} }
    {{OUTPUT}}[min(start,peer)+(i-start)+lo]=k;
}
fn merge_node(i:u32){
    let a=Nodes[2u*i]; let b=Nodes[2u*i+1u];
    Nodes[i]=Node(min(a.lo,b.lo),0u,max(a.hi,b.hi),0u);
}
@compute @workgroup_size(128) fn bottom(@builtin(global_invocation_id) gid:vec3u,@builtin(local_invocation_index) l:u32){
    let i=gid.x; let id={{INPUT}}[i].id; let p=Patches[id];
    var lo=min(min(p.p[0].xyz,p.p[1].xyz),min(p.p[2].xyz,p.p[3].xyz))-0.00005;
    var hi=max(max(p.p[0].xyz,p.p[1].xyz),max(p.p[2].xyz,p.p[3].xyz))+0.00005;
    if p.n[0].w==0 {lo=vec3f(1e6); hi=vec3f(-1e6);}
    Nodes[NPATCH+i]=Node(lo,id,hi,0u);
    for(var k=2u;k<=128u;k*=2u){ storageBarrier(); if (l%k)==0u {merge_node((NPATCH+i)/k);} }
}
@compute @workgroup_size(128) fn upper(@builtin(local_invocation_index) l:u32){
    for(var base=256u;base>=1u;base/=2u){
        for(var j=l;j<base;j+=128u){merge_node(base+j);}
        storageBarrier();
    }
}
