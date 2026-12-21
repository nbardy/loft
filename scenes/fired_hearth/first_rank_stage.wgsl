{{VIEW}}
struct RankPoint { pos_w:vec4f, vel_r:vec4f }
struct BodyVolume { a:vec4f, b:vec4f }
@group(1) @binding(0) var<storage,read> RagdollNodes:array<RankPoint>;
@group(1) @binding(1) var<storage,read> RagdollColliders:array<BodyVolume>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn limb(p:vec3f)->f32 {
    var best=100.;
    for(var c=1u;c<8u;c+=2u){
        let k=RagdollColliders[c];
        let a=p-k.a.xyz;
        let ab=k.b.xyz-k.a.xyz;
        let u=saturate(dot(a,ab)/max(1e-6,dot(ab,ab)));
        best=min(best,length(a-u*ab)-mix(k.a.w,k.b.w,u));
    }
    return best;
}
fn ground(p:vec3f)->vec3f {
    let tile=abs(fract(p.xz*2.+.5)-.5);
    let grid=1.-smoothstep(.002,.014,min(tile.x,tile.y));
    let stripe=1.-smoothstep(.009,.022,abs(p.z-2.85));
    var col=mix(vec3f(.052,.079,.093),vec3f(.11,.154,.171),grid);
    col=mix(col,vec3f(.69,.38,.14),stripe*.71);
    var shade=0.;
    for(var n=0u;n<36u;n++){
        let node=RagdollNodes[n];
        let q=p-node.pos_w.xyz;
        let d=q.xz+.38*q.y*vec2f(.8,-1.1);
        let w=node.vel_r.w+.12*max(-q.y,0.);
        shade+=.8*exp(-dot(d,d)/(w*w))/(1.-2.2*q.y);
    }
    let groundGap=max(0.,limb(p));
    return col*exp(-shade)*(1.-.85*exp(-3.8*groundGap));
}
struct StagePixel { @location(0) color:vec4f, @builtin(frag_depth) depth:f32 }
@fragment fn stage(@builtin(position) px:vec4f)->StagePixel {
    let size=vec2f(frame.size.xy);
    let q=(2.*px.xy-size)/size.y*vec2f(1,-1);
    let rd=rankBasis()*normalize(vec3f(q*rankTan,1));
    let floorT=min(96.,eyeRank.y/max(-rd.y,.0001));
    var t=.1;
    for(var i=0;i<72;i++){
        let p=eyeRank+t*rd;
        let d=limb(p);
        if d<.0006 {
            let h=vec2f(.001,0);
            let n=normalize(vec3f(limb(p+h.xyy)-limb(p-h.xyy),limb(p+h.yxy)-limb(p-h.yxy),limb(p+h.yyx)-limb(p-h.yyx)));
            let mark=1.-smoothstep(.003,.013,abs(fract(p.y*2.+.5)-.5));
            let albedo=mix(vec3f(.23,.247,.31),vec3f(.58,.65,.78),mark);
            let clip=ragdoll_clip(p);
            return StagePixel(vec4f(ragdoll_lit(p,n,-rd,albedo,.63,0.),1),clip.z/clip.w);
        }
        t+=.69*d;
        if t>=floorT {break;}
    }
    let p=eyeRank+rd*floorT;
    let clip=ragdoll_clip(p);
    let fade=smoothstep(4.,14.,distance(p,aimRank));
    return StagePixel(vec4f(mix(ground(p),vec3f(.017,.023,.033),fade),1),clip.z/clip.w);
}
