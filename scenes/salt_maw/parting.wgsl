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

// The fine rectangle of sculpt owns the support of all 64×48
// donor columns, including the outer one-and-a-half cells.
fn bed_point(i:u32)->vec3f {
    let x=25u+2u*(i%64u);
    return Shell[150721u+x+257u*(49u+2u*(i/64u))].pos.xyz;
}

const DT=1./24.;

// Floor displacement includes the coarse sand as well as the loaded
// support. Each 24 Hz interval lies on one linear patch segment.
fn lift(j:u32,p:vec2f)->f32 {
    let t=f32(j/3072u);
    return Support[j].x-Support[j-3072u].x
        +sand_patch_sample(p,.5*t*DT,{{DOMAIN}}()).x
        -sand_patch_sample(p,.5*(t-1.)*DT,{{DOMAIN}}()).x;
}

// Solve y(t) = h - v*t - g*t^2/2 = 0 in the moving floor frame.
// A gap can close and open in the same tick. The second cut starts
// a new free flight even if both endpoint gaps are positive.
fn impact(h:f32,v:f32)->f32 {
    if h<=0. {return 0.;}
    let s=sqrt(v*v+19.62*h);
    if v>=0. {return 2.*h/(v+s);}
    return (s-v)/9.81;
}
fn flight_start(j:u32,floor_speed:f32)->f32 {
    let pre=Roof[j-3072u];
    let land=impact(pre.y,pre.z+floor_speed);
    if land>DT {return -1.;}
    // Invert the first downward speed recorded by undercut. The
    // substep centroid sets the start of the new unsupported span.
    return max(land,DT-clamp((Roof[j].z+floor_speed)/9.81,0.,DT));
}

fn flow(j:u32,p:vec2f,since:f32)->vec4f {
    var index=j;
    var age=since;
    if index<3072u || Roof[index].y<=0. {return vec4f(0.);}
    var speed=lift(index,p)/DT;
    var start=flight_start(index,speed);
    while start<0. && index>=6144u {
        index-=3072u;
        age+=DT;
        speed=lift(index,p)/DT;
        start=flight_start(index,speed);
    }
    age=max(0.,age-max(0.,start));
    let impulse=length(vec2f(speed,min(2.2,9.81*age)));
    let slip=vec2f(Breach[index].y+Breach[index-select(0u,1u,index%64u>0u)].y,
                   Breach[index].z+Breach[index-select(0u,64u,index%3072u>=64u)].z);
    return vec4f(age,min(3.2,impulse),.5*slip);
}

// x = upper thickness, y = its world top, z = downward speed,
// w = drop to the retained floor including the opening below the sand.
fn layer(i:u32,k:u32,u:f32,limit:f32)->vec4f {
    let a=3072u*k+i;
    let b=a+3072u;
    let pre=Roof[a];
    let post=Roof[b];
    let p=bed_point(i);
    let intact=vec4f(0.,p.y,0.,0.);
    CapFlow[i]=vec4f(0.);
    if max(pre.y,post.y)<=0. {return intact;}
    let rise=lift(b,p.xz);
    let speed=rise/DT;
    let dt=u*DT;
    let old=impact(pre.y,pre.z+speed);
    let start=flight_start(b,speed);
    let depth=4.2+Breach[a].x;
    let upper=max(0.,depth-pre.x);
    let next=max(0.,4.2+Breach[b].x-post.x);
    var h=mix(upper,next,u);
    var top=p.y;
    let span=mix(pre.y,post.y,u);
    var gap=span+4.905*dt*(DT-dt);
    var v=pre.z+9.81*dt;
    var born=b;
    var since=dt;
    if post.y<=0. || (start>=0. && dt<start) {
        if dt>=old {return intact;}
        gap=max(0.,pre.y-dt*(pre.z+speed+4.905*dt));
        // A newly exposed floor may be metres lower than the old
        // surface. Advance the last wafer from its old top, not the floor.
        let change=Breach[b].x-Breach[a].x+post.y-pre.y+rise;
        top=p.y-u*change-dt*(pre.z+4.905*dt);
        let debit=Breach[b].w-Breach[a].w;
        h=select(upper,upper*(1.-u),debit>0. && debit+1.e-5>=upper);
        born=a;
        since+=DT;
    }else if start>=0. {
        let duration=DT-start;
        let elapsed=dt-start;
        let opened=post.y+4.905*duration*duration;
        gap=max(0.,opened*saturate(elapsed/max(1.e-7,duration))-4.905*elapsed*elapsed);
        v=-speed+9.81*elapsed;
        // The pocket is already missing at separation. Counting it
        // in the cap and in the intake would double its opacity.
        h=mix(max(0.,depth-post.x-opened),next,u);
    }else{
        top+=gap-span;
    }
    // The remaining upper slab cannot exceed the column after
    // erosion, even when the withdrawing lip consumes only part.
    h=min(h,max(0.,4.2+mix(Breach[a].x,Breach[b].x,u)));
    // The failed fraction can occupy a range of release strains
    // within one 72 cm cell. Split that mass before interpolation.
    // A strong neighbour can no longer remove an intact column.
    let opening=limit+.08*h;
    let failed=smoothstep(.5*opening,1.5*opening,gap);
    if failed<=0. || h<=0. {return intact;}
    // Excavation can open a gap much faster than an intact cap
    // can dilate. Its exposed surface travels with the bed until
    // gravitational strain or undercutting separates the grains.
    // An exponential distribution of failure strains has mean 1%.
    let flight=flow(born,p.xz,since);
    let strain=4.905*flight.x*flight.x/max(.018,h);
    let cut=smoothstep(.16,.49,gap/max(.018,h));
    let loose=failed*(1.-(1.-cut)*exp(-100.*strain));
    if loose<=0. {return intact;}
    // Subtract the void that sculpt actually added. The free
    // trajectory sets the optical top and the fracture, but only
    // the interpolated void is present in the mesh at this time.
    CapFlow[i]=flight;
    let drop=loose*(h+span);
    return vec4f(h*loose,max(top,p.y-drop+h*loose),v,drop);
}

// The upper row contains falling sand. The lower row resolves
// only the packed material exposed along the unsupported edge.
// Both use the same finite volume. Do not advance the lower row's
// release clock when the column above it is still supported.
fn scarp(i:u32,k:u32,u:f32)->vec4f {
    let p=bed_point(i);
    let cap=Caps[i];
    let y=p.y-cap.w;
    let cell=vec2i(i32(i%64u),i32(i/64u));
    var thickness=0.;
    for(var a=0;a<9;a++){
        let ij=cell+vec2i(a%3-1,a/3-1);
        if a==4 || any(ij<vec2i(0)) || any(ij>=vec2i(64,48)) {continue;}
        let j=u32(ij.x+64*ij.y);
        let side=Caps[j].w-cap.w;
        if side<=0. {continue;}
        let q=bed_point(j);
        let excess=y-(q.y-Caps[j].w)-.62*distance(p.xz,q.xz);
        // Partition the oversteep step between the solid and the
        // granular representation. A shared corner is paid once.
        thickness=max(thickness,.5*min(side,excess));
    }
    let a=i+3072u*k;
    let material=4.2+mix(Breach[a].x,Breach[a+3072u].x,u);
    let rests=min(thickness,max(0.,material-cap.x));
    return vec4f(rests,y,0.,rests);
}

// A one-cell packed shelf projects as a straight cliff at grazing
// incidence. Distribute the same visible mineral with the separable
// 1:2:1 footprint. Each pair exchanges equal and opposite depths up
// to the receiver's remaining stock. Stay on the supported side.
var<workgroup> ledge:array<f32,3072>;

fn margin(i:u32,k:u32,u:f32)->f32 {
    let a=i+3072u*k;
    return max(0.,4.2+mix(Breach[a].x,Breach[a+3072u].x,u)-Caps[i].x-ledge[i]);
}

fn bank(i:u32,k:u32,u:f32)->vec4f {
    let cell=vec2i(i32(i%64u),i32(i/64u));
    let room=margin(i,k,u);
    let paid=ledge[i];
    var transfer=0.;
    for(var a=0;a<9;a++){
        let ij=cell+vec2i(a%3-1,a/3-1);
        if a==4 || any(ij<vec2i(0)) || any(ij>=vec2i(64,48)) {continue;}
        let j=u32(ij.x+64*ij.y);
        if ledge[j]==paid {continue;}
        let weight=select(.0625,.125,any(ij==cell));
        let solid=1.-smoothstep(0.,.62*.72,max(Caps[i].w,Caps[j].w));
        transfer+=weight*solid*clamp(ledge[j]-paid,-margin(j,k,u),room);
    }
    let rests=paid+transfer;
    return vec4f(rests,bed_point(i).y-Caps[i].w,0.,rests);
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
        if cap.x>0. {mask|=1u<<i;}
    }
    // The entire bed is owned by this one workgroup. The next
    // stencil reads only finished upper rows, never a neighbour's output.
    storageBarrier();
    for(var i=0u;i<24u;i++){
        let cell=24u*lane+i;
        ledge[cell]=scarp(cell,u32(t),fract(t)).x;
    }
    workgroupBarrier();
    var rim=0u;
    for(var i=0u;i<24u;i++){
        let cell=24u*lane+i;
        let base=bank(cell,u32(t),fract(t));
        Caps[3072u+cell]=base;
        if base.x>0. {rim|=1u<<i;}
    }
    sizes[lane]=countOneBits(mask)+countOneBits(rim);
    workgroupBarrier();
    var start=0u;
    for(var i=0u;i<lane;i++){start+=sizes[i];}
    if lane==127u {CapCells[0]=start+sizes[lane];}
    while mask!=0u {
        start++;
        CapCells[start]=24u*lane+countTrailingZeros(mask);
        mask&=mask-1u;
    }
    while rim!=0u {
        start++;
        CapCells[start]=3072u+24u*lane+countTrailingZeros(rim);
        rim&=rim-1u;
    }
}
