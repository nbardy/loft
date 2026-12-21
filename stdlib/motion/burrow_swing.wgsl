// Each pair of equal and opposite increments preserves the sum exactly.
// Turning the difference about the sum preserves both segment lengths,
// including when the two chords are of slightly different lengths.
struct BurrowStation { origin:vec4f, axis:vec4f, across:vec4f }
@group(1) @binding(0) var<storage,read_write> BurrowSpine:array<BurrowStation>;
var<workgroup> increment:array<vec3f,160>;
fn shift_station(i:u32,change:vec3f,slope:vec3f){
    let p=BurrowSpine[i];
    let t=p.axis.xyz;
    let a=p.across.xyz;
    let b=normalize(t+slope);
    // The shortest swing of the frame avoids a roll of the skin around
    // a straight stretch, for which the paired displacements are zero.
    let v=cross(t,b);
    let q=cross(v,a);
    let side=a+q+cross(v,q)/max(1.e-7,1.+dot(t,b));
    let across=normalize(side-dot(side,b)*b);
    BurrowSpine[i]=BurrowStation(vec4f(p.origin.xyz+change,p.origin.w),vec4f(b,p.axis.w),vec4f(across,p.across.w));
}
@compute @workgroup_size(160) fn swing(@builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) k:u32) {
    let ends=vec2u(round(clamp(4.*{{SPAN}}(),vec2f(0.),vec2f(320.))));
    let i=group.x;
    let base=321u*i;
    let n=max(ends.x,ends.y)-ends.x;
    let pairs=n/2u;
    let first=base+ends.x;
    let last=base+ends.y;
    let t=select((f32(i)-1.)/24.,frame.eye.w,i==0u);
    let leading=BurrowSpine[100794u+i].origin.x;
    let wave=sin(3.141592654*(f32(k)+.5)/f32(max(1u,n)));
    let h=wave*wave;
    let theta=h*{{ANGLE}}(t,leading,h);
    var delta=vec3f(0.);
    if k<pairs && theta!=0. {
        let a=BurrowSpine[first+k+1u].origin.xyz-BurrowSpine[first+k].origin.xyz;
        let b=BurrowSpine[last-k].origin.xyz-BurrowSpine[last-k-1u].origin.xyz;
        let span=length(a+b);
        let r=(a+b)/max(1.e-7,span);
        // A pair of opposite tangents has no unique axis. Ease the
        // motion to rest before the direction can flip through zero.
        let turn=theta*smoothstep(.035,.225,span);
        let swing_vector=cross(r,.5*(a-b));
        let sine=sin(.5*turn);
        delta=sin(turn)*swing_vector+2.*sine*sine*cross(r,swing_vector);
    }
    increment[k]=delta;
    // Both reads of the original spine must precede any in-place write.
    storageBarrier();
    workgroupBarrier();
    if k>=pairs {return;}
    var offset=vec3f(0.);
    for(var j=0u;j<=k;j++){offset+=increment[j];}
    let lo=first+k+1u;
    let hi=last-k-1u;
    // Even span has a single middle vertex. Odd span has a rigid
    // middle link, translated by the sum of the changes on either side.
    var next=vec3f(0.);
    if k+1u<pairs {next=increment[k+1u];}
    else if lo==hi {next=-delta;}
    let slope=2.*(delta+next);
    if all(offset==vec3f(0.)) && all(slope==vec3f(0.)){return;}
    shift_station(lo,offset,slope);
    if lo!=hi {shift_station(hi,offset,-slope);}
}
