// The upper layer is still in the bed ledger. Use a separate, temporary
// optical representation until it lands on the floor or enters the mouth.
// One lane per 24 cells. Compact only the active cells so each gets a
// stable sample count through a crossing without looking at future rows.
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read_write> Caps:array<vec4f>;
@group(1) @binding(1) var<storage,read_write> CapCells:array<u32>;
@group(1) @binding(2) var<storage,read> Shell:array<Node>;
@group(1) @binding(3) var<storage,read> Breach:array<vec4f>;
@group(1) @binding(4) var<storage,read> Roof:array<vec4f>;
@group(1) @binding(5) var<storage,read> Support:array<vec4f>;
@group(1) @binding(6) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(7) var<storage,read_write> CapFlow:array<vec4f>;
{{PATCH}}
var<workgroup> sizes:array<u32,128>;

// Invert the separable fine knots of sculpt. Every column centre is
// present even where the spacing changes from 36 to 72 centimetres.
fn bed_point(i:u32)->vec3f {
    let u=2*i32(i%64u)-63;
    let x=88+select((u+21*sign(u))/2,u,abs(u)<=21);
    return Shell[150721u+u32(x)+257u*(49u+2u*(i/64u))].pos.xyz;
}

// x = upper thickness, y = its world top, z = downward speed,
// w = signed margin to disaggregation (negative on the loose side).
fn layer(i:u32,k:u32,u:f32,limit:f32)->vec4f {
    let a=3072u*k+i;
    let b=a+3072u;
    let pre=Roof[a];
    let post=Roof[b];
    if max(pre.y,post.y)<=0. {return vec4f(0.,0.,0.,limit);}
    let depth=4.2+Breach[a].x;
    let low=select(pre.x,post.x,pre.y<=0.);
    let h0=max(0.,depth-low);
    var h1=max(0.,4.2+Breach[b].x-post.x);
    let p=bed_point(i);
    var top=p.y;
    var v=mix(select(-Support[a].y,pre.z,pre.y>0.),post.z,u);
    let gap=mix(pre.y,post.y,u);
    if post.y<=0. {
        // The last wafer disappears by loss of thickness. Projecting
        // its top to the newly visible floor would draw a 4 m streak.
        let loss=Breach[b].w-Breach[a].w;
        if loss>0. && loss+1.e-5>=h0 {
            h1=0.;
            let dt=u/24.;
            let floor_delta=sand_patch_sample(p.xz,.5*(f32(k)+u)/24.,{{DOMAIN}}()).x
                     -sand_patch_sample(p.xz,.5*f32(k)/24.,{{DOMAIN}}()).x;
            let moving=Breach[b].x-Breach[a].x-pre.y+Support[b].x-Support[a].x;
            top=p.y-floor_delta-u*moving-dt*(pre.z+4.905*dt);
            v=pre.z+9.81*dt;
        }else{
            h1=h0;
        }
    }
    let h=mix(h0,h1,u);
    // A thin film parts first. No hole unless both the vertical gap
    // and the measured opening beneath the cell allow a free fall.
    return vec4f(h,top,v,limit+.08*h-gap);
}

// Time since the local support failed. Track both the current
// and the previous interval when a wafer disappears. Reconstruct
// the fractional release from its initial relative velocity.
fn flow(i:u32,k:u32,u:f32)->vec4f {
    let a=i+3072u*k;
    var j=a+3072u;
    if Roof[j].y<=0. {j=a;}
    while j>=6144u && Roof[j-3072u].y>0. {j-=3072u;}
    if j<3072u {return vec4f(0.);}
    let p=bed_point(i);
    let tick=j/3072u;
    let d=sand_patch_sample(p.xz,.5*f32(tick)/24.,{{DOMAIN}}()).x
        -sand_patch_sample(p.xz,.5*f32(tick-1u)/24.,{{DOMAIN}}()).x;
    let speed=24.*(d+Support[j].x-Support[j-3072u].x);
    let elapsed=clamp((Roof[j].z+speed)/9.81,0.,1./24.);
    let age=max(0.,(f32(k)+u-f32(tick))/24.+elapsed);
    // Bound the separation speed by the available normal impulse,
    // including the vertical free fall over the first quarter metre.
    let impulse=length(vec2f(speed,min(2.2,9.81*age)));
    let slip=vec2f(Breach[j].y+Breach[j-select(0u,1u,i%64u>0u)].y,
                   Breach[j].z+Breach[j-select(0u,64u,i>=64u)].z);
    return vec4f(age,min(3.2,impulse),.5*slip);
}

@compute @workgroup_size(128) fn loosen(@builtin(local_invocation_index) lane:u32) {
    let limit={{RELEASE}}();
    let t=frame.eye.w*24.;
    if limit<=0. || t<=0. || t>=144. {
        if lane==0u {CapCells[0]=0u;}
        return;
    }
    var mask=0u;
    for(var i=0u;i<24u;i++){
        let cell=24u*lane+i;
        let cap=layer(cell,u32(t),fract(t),limit);
        Caps[cell]=cap;
        CapFlow[cell]=vec4f(0.);
        if cap.x>0. {
            mask|=1u<<i;
            CapFlow[cell]=flow(cell,u32(t),fract(t));
        }
    }
    sizes[lane]=countOneBits(mask);
    workgroupBarrier();
    var start=0u;
    for(var i=0u;i<lane;i++){start+=sizes[i];}
    if lane==127u {CapCells[0]=start+sizes[lane];}
    while mask!=0u {
        start++;
        CapCells[start]=24u*lane+countTrailingZeros(mask);
        mask&=mask-1u;
    }
}
