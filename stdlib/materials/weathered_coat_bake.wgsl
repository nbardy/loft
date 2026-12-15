// Periodic enamel pits, matching coatWear(307) in weathered_coat.js.
// Average the raw slope moments in float. Packed bytes are output only.
@group(1) @binding(0) var<storage,read_write> Wear:array<u32>;
@group(1) @binding(1) var<storage,read_write> WearMoments:array<vec4f>;
var<workgroup> ready:u32;
var<workgroup> relief:array<vec2f,100>;
var<workgroup> tile:array<vec4f,64>;

fn wear_random(x:u32,y:u32)->f32 {
    var h=(x*0x45d9f3bu)^(y*0x119de1f3u)^307u;
    h=(h^(h>>16u))*0x7feb352du;
    h=(h^(h>>15u))*0x846ca68bu;
    return f32((h^(h>>16u))>>8u)/16777216.;
}

fn grain(p:vec2f,s:u32)->f32 {
    let q=p/f32(s);
    let mask=vec2u(512u/s-1u);
    let lo=vec2u(vec2i(floor(q))) & mask;
    let hi=(lo+1u) & mask;
    let f=fract(q);
    let w=f*f*(3.-2.*f);
    return mix(mix(wear_random(lo.x,lo.y),wear_random(hi.x,lo.y),w.x),
               mix(wear_random(lo.x,hi.y),wear_random(hi.x,hi.y),w.x),w.y)-.5;
}

fn pit_profile(cell:vec2u)->vec2f {
    let p=vec2f(cell);
    let uv=p+vec2f(18.*grain(p+vec2f(26,0),32u),13.*grain(p+vec2f(0,134),16u));
    let cluster=grain(uv,64u)+.62*grain(uv+vec2f(78,-202),16u)+.33*grain(uv-vec2f(43,0),8u);
    let pit=grain(uv,4u)+.61*grain(p,2u);
    let grit=wear_random(cell.x,cell.y)-.5;
    let depth=cluster+.42*pit+.19*grit-.407;
    let loss=saturate(8.5*depth+.45);
    let ridge=saturate(1.-12.*abs(depth+.057));
    return vec2f(.127*ridge-loss*(.32+.21*pit+.15*grit)+.021*grit,loss);
}

fn publish(side:u32,p:vec2u,m:vec4f) {
    let start=(1048576u-4u*side*side)/3u;
    let scaled=vec4f(128.+320.*m.xy,min(255.,1536.*m.z),255.*m.w);
    let b=vec4u(vec4i(floor(scaled+.5))) & vec4u(255u);
    Wear[start+p.x+side*p.y]=b.x|(b.y<<8u)|(b.z<<16u)|(b.w<<24u);
}

// A lane retains the top left of its square at each reduction. No other
// lane reads or overwrites that square until the next workgroup barrier.
fn publish_tile(side:u32,p:vec2u,lane:u32,value:vec4f) {
    tile[lane]=value;
    publish(side,p,value);
    for(var step_size=1u;step_size<=4u;step_size*=2u) {
        workgroupBarrier();
        let span=2u*step_size;
        if ((p.x|p.y) & (span-1u))==0u {
            let m=.25*(tile[lane]+tile[lane+step_size]+tile[lane+8u*step_size]+tile[lane+9u*step_size]);
            tile[lane]=m;
            publish(side/span,p/span,m);
        }
    }
}

@compute @workgroup_size(8,8)
fn deposit_wear(@builtin(workgroup_id) group:vec3u,@builtin(local_invocation_id) lid:vec3u,
                @builtin(local_invocation_index) lane:u32) {
    if lane==0u {ready=u32(WearMoments[4096].x);}
    if workgroupUniformLoad(&ready)!=0u {return;}
    // Recompute a one-texel halo so central differences cross tile edges
    // without waiting on any other workgroup.
    let origin=group.xy*8u;
    for(var i=lane;i<100u;i+=64u) {
        let p=(origin+vec2u(i%10u,i/10u)+511u) & vec2u(511u);
        relief[i]=pit_profile(p);
    }
    workgroupBarrier();
    let k=11u+lid.x+10u*lid.y;
    let d=.5*vec2f(relief[k+1u].x-relief[k-1u].x,relief[k+10u].x-relief[k-10u].x);
    publish_tile(512u,origin+lid.xy,lane,vec4f(d,dot(d,d),relief[k].y));
    if lane==0u {WearMoments[group.x+64u*group.y]=tile[0];}
}

@compute @workgroup_size(8,8)
fn reduce_wear(@builtin(local_invocation_id) lid:vec3u,@builtin(local_invocation_index) lane:u32) {
    if lane==0u {ready=u32(WearMoments[4096].x);}
    if workgroupUniformLoad(&ready)!=0u {return;}
    // Each lane owns an 8x8 square of the 64² level. Finish 32² and 16²
    // locally, then share the 8² level for the last three reductions.
    var total=vec4f(0.);
    for(var i=0u;i<4u;i++) {
        let p=2u*lid.xy+vec2u(i%2u,i/2u);
        var sum=vec4f(0.);
        for(var j=0u;j<4u;j++) {
            let q=2u*p+vec2u(j%2u,j/2u);
            let k=2u*q.x+128u*q.y;
            let m=.25*(WearMoments[k]+WearMoments[k+1u]+WearMoments[k+64u]+WearMoments[k+65u]);
            publish(32u,q,m);
            sum+=m;
        }
        publish(16u,p,.25*sum);
        total+=.25*sum;
    }
    publish_tile(8u,lid.xy,lane,.25*total);
    if lane==0u {WearMoments[4096]=vec4f(1.);}
}
