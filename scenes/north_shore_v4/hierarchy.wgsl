{{GEOMETRY}}
{{TYPES}}
@group(1) @binding(0) var<storage,read> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read_write> Nodes:array<Node>;
@group(1) @binding(2) var<storage,read_write> Keys:array<vec2u>;
var<workgroup> order:array<vec2u,64>;
var<workgroup> box:array<Node,64>;
fn union_node(a:Node,b:Node,link:u32)->Node {
    return Node(min(a.lo,b.lo),link,max(a.hi,b.hi),EMPTY);
}
fn less_key(a:vec2u,b:vec2u)->bool {return a.x<b.x || (a.x==b.x && a.y<b.y);}
@compute @workgroup_size(64) fn blocks(@builtin(workgroup_id) g:vec3u,@builtin(local_invocation_index) lane:u32){
    let start=8192u+128u*g.x;
    if Nodes[start+1u].link!=0u {return;}
    let id=g.x*64u+lane;let p=Patches[id];
    var lo=min(min(p.p[0].xyz,p.p[1].xyz),min(p.p[2].xyz,p.p[3].xyz))-.00005;
    var hi=max(max(p.p[0].xyz,p.p[1].xyz),max(p.p[2].xyz,p.p[3].xyz))+.00005;
    if id>=MACRO {lo=p.p[0].xyz-2.26*p.p[0].w;hi=p.p[0].xyz+2.26*p.p[0].w;}
    var code=morton(.5*(lo+hi),PATCH_BOUNDS_MIN,PATCH_BOUNDS_EXTENT);
    if p.n[0].w==0. {lo=vec3f(1e6);hi=vec3f(-1e6);code=EMPTY;}
    order[lane]=vec2u(code,lane);box[lane]=Node(lo,0u,hi,id);workgroupBarrier();
    for(var k=2u;k<=64u;k*=2u){for(var j=k/2u;j>0u;j/=2u){
        if lane<32u {
            let i=(lane/j)*2u*j+lane%j;let o=i+j;let a=order[i];let b=order[o];
            if less_key(b,a)==((i&k)==0u){order[i]=b;order[o]=a;}
        }
        workgroupBarrier();
    }}
    Nodes[start+64u+lane]=box[order[lane].y];storageBarrier();
    for(var width=32u;width!=0u;width/=2u){
        if lane<width {let i=width+lane;let child=start+2u*i;
            Nodes[start+i]=union_node(Nodes[child],Nodes[child+1u],child);}
        storageBarrier();
    }
}
@compute @workgroup_size(256) fn forest(@builtin(local_invocation_index) lane:u32){
    if Nodes[1].link!=0u {return;}
    for(var i=lane;i<4096u;i+=256u){
        let n=Nodes[8193u+128u*i]; let key=morton((n.lo+n.hi)*.5,PATCH_BOUNDS_MIN,PATCH_BOUNDS_EXTENT);
        Keys[i]=vec2u(select(EMPTY,key,n.lo.x<=n.hi.x),i);
    }
    storageBarrier();
    for(var k=2u;k<=4096u;k*=2u){for(var j=k/2u;j>0u;j/=2u){
        for(var pair=lane;pair<2048u;pair+=256u){
            let i=(pair/j)*2u*j+pair%j;let o=i+j;let a=Keys[i];let b=Keys[o];
            if less_key(b,a)==((i&k)==0u){Keys[i]=b;Keys[o]=a;}
        }
        storageBarrier();
    }}
    for(var i=lane;i<4096u;i+=256u){Nodes[4096u+i]=Nodes[8193u+128u*Keys[i].y];}
    storageBarrier();
    for(var width=2048u;width!=0u;width/=2u){
        for(var j=lane;j<width;j+=256u){let i=width+j;
            Nodes[i]=union_node(Nodes[2u*i],Nodes[2u*i+1u],2u*i);}
        storageBarrier();
    }
}
