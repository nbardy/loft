// Runions, Lane & Prusinkiewicz (2007), nearest-owner competition.
// Light-weighted buds and subtree shedding adapt Palubicki et al. (2009).
struct GrowthNode { site_light:vec4f, topology:vec4f }
@group(1) @binding(0) var<storage,read> SeedNodes:array<GrowthNode>;
@group(1) @binding(1) var<storage,read> Attractors:array<vec4f>;
@group(2) @binding(0) var<storage,read_write> TreeNodes:array<GrowthNode>;
var<workgroup> owner:array<u32,{{MARKERS}}>;
var<workgroup> next_id:u32;
var<workgroup> slots:array<u32,64>;
const CONSUMED=0xffffffffu;
const UNCLAIMED=0xfffffffeu;

@compute @workgroup_size(64)
fn grow_crown(@builtin(local_invocation_index) lane:u32) {
    let capacity=arrayLength(&TreeNodes);
    let initial=min(capacity,arrayLength(&SeedNodes));
    let markers=min(u32({{MARKERS}}),arrayLength(&Attractors));
    for(var i=lane;i<capacity;i+=64u) {
        var n:GrowthNode;
        if i<initial {n=SeedNodes[i]; n.topology.w=0.;}
        TreeNodes[i]=n;
    }
    for(var a=lane;a<markers;a+=64u) {owner[a]=UNCLAIMED;}
    if lane==0u {next_id=initial;}
    storageBarrier(); workgroupBarrier();
    for(var year=0u;year<{{ROUNDS}}u;year++) {
        let old_count=workgroupUniformLoad(&next_id);
        for(var a=lane;a<markers;a+=64u) {
            if owner[a]==CONSUMED {continue;}
            let p=Attractors[a].xyz;
            var best=f32({{INFLUENCE}})*f32({{INFLUENCE}});
            var who=UNCLAIMED;
            for(var j=0u;j<old_count;j++) {
                let n=TreeNodes[j];
                if n.topology.y==0 {continue;}
                let delta=p-n.site_light.xyz; let d2=dot(delta,delta);
                if d2<f32({{KILL}})*f32({{KILL}}) {who=CONSUMED;break;}
                if n.topology.y==1 && d2<best {best=d2;who=j;}
            }
            owner[a]=who;
        }
        workgroupBarrier();
        for(var base=0u;base<old_count;base+=64u) {
            let i=base+lane;
            var child:GrowthNode;
            var spawn=0u;
            if i<old_count {
                let node=TreeNodes[i]; var dir=vec3f(0); var light=0.; var count=0.;
                if node.topology.y==1 {
                    for(var a=0u;a<markers;a++) {
                        if owner[a]!=i {continue;}
                        let marker=Attractors[a]; let sky=clamp(marker.w,0.,1.);
                        dir+=normalize(marker.xyz-node.site_light.xyz)*sky;
                        light+=sky; count+=1.;
                    }
                }
                if light>1e-6 && dot(dir,dir)>1e-10 {
                    let sky=light/count;
                    let aim=normalize(dir)+vec3f(0,f32({{PHOTO}})*sky-f32({{DROOP}})*(1.-sky),0);
                    let p=node.site_light.xyz+f32({{STEP}})*normalize(aim);
                    child=GrowthNode(vec4f(p,sky),vec4f(f32(i),1,node.topology.z,0));
                    spawn=1u;
                }
            }
            slots[lane]=spawn;
            workgroupBarrier();
            // Prefix by parent index. Atomic append would change the next year's ties.
            if lane==0u {
                var cursor=next_id;
                for(var k=0u;k<64u;k++) {
                    let valid=slots[k]; slots[k]=cursor; cursor+=valid;
                }
                next_id=min(capacity,cursor);
            }
            workgroupBarrier();
            if spawn!=0u && slots[lane]<capacity {TreeNodes[slots[lane]]=child;}
            workgroupBarrier();
        }
        storageBarrier();
    }
    // Mean light captured by a whole subtree determines its fate. Leave the
    // first dead internode at the cut and remove all wood distal to that stub.
    if lane==0u {
        for(var j=next_id;j>0u;j--) {
            let i=j-1u; var n=TreeNodes[i];
            if n.topology.y==0 {continue;}
            let samples=1.+n.topology.w;
            if i>0u {
                let parent=u32(n.topology.x);
                TreeNodes[parent].site_light.w+=n.site_light.w;
                TreeNodes[parent].topology.w+=samples;
            }
            TreeNodes[i].site_light.w=n.site_light.w/samples;
            TreeNodes[i].topology.w=0.;
        }
        for(var i=1u;i<next_id;i++) {
            var n=TreeNodes[i]; let p=TreeNodes[u32(n.topology.x)];
            if p.topology.y==0 || p.topology.y==3 {n.topology.y=0.;}
            else if n.topology.y==1 && n.site_light.w<f32({{SHADE}}) {
                n.topology.y=3.;
            }
            TreeNodes[i]=n;
        }
    }
}
