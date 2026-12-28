// Use the inner return at y = 416. Its three tips clear the bed at
// different times even while the equivalent projected radius is steady.
struct Station { origin:vec4f, axis:vec4f, across:vec4f }
@group(1) @binding(0) var<storage,read_write> Aperture:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> BurrowSpine:array<Station>;
@group(1) @binding(3) var<storage,read> SkinTrace:array<vec4f>;

var<workgroup> enabled:u32;
var<workgroup> middle:vec3f;
var<workgroup> rim:array<vec3f,80>;
var<workgroup> spoke:array<vec2f,80>;

@compute @workgroup_size(80) fn measure(
    @builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) lane:u32){
    let i=group.x;
    if lane==0u {enabled=select(0u,1u,FlightStamp[9].x>.5 && FlightStamp[45].x>0.);}
    if workgroupUniformLoad(&enabled)==0u {return;}
    let station=321u*(1u+i)+295u;
    let axis=BurrowSpine[station].axis.xyz;
    let base=i*8720u+108u*80u;
    if lane==0u {
        let before=station-321u*min(i,1u);
        let speed=12.*dot(axis,BurrowSpine[station].origin.xyz-BurrowSpine[before].origin.xyz);
        let origin=SkinTrace[base].xyz;
        var twice_area=vec3f(0.);
        var centre=vec3f(0.);
        var last=vec3f(0.);
        for(var j=1u;j<80u;j++){
            let p=SkinTrace[base+j].xyz-origin;
            twice_area+=cross(last,p);
            centre+=p;
            last=p;
        }
        let radius=sqrt(abs(dot(axis,twice_area))*.1591549431);
        middle=origin+centre/80.;
        Aperture[2u*i]=vec4f(middle,radius);
        Aperture[2u*i+1u]=vec4f(axis,max(0.,speed));
    }
    workgroupBarrier();
    let delta=SkinTrace[base+lane].xyz-middle;
    rim[lane]=vec3f(dot(delta.xy,vec2f(-axis.y,axis.x)),delta.z,dot(delta,axis));
    workgroupBarrier();

    // Material samples bunch at the tips. Intersect the polygon with
    // uniform angular rays, retaining the first forward hit on each.
    // Half-open edges count a ray through a vertex once.
    let theta=f32(lane)*(6.28318530718/80.);
    let ray=vec2f(cos(theta),sin(theta));
    let normal=vec2f(-ray.y,ray.x);
    var a=rim[79u];
    var side=dot(normal,a.xy);
    var hit=vec2f(0.);
    for(var j=0u;j<80u;j++){
        let b=rim[j];
        let next=dot(normal,b.xy);
        if ((side<0.)!=(next<0.)) {
            let point=mix(a,b,side/(side-next));
            let r=dot(ray,point.xy);
            if r>0. && (hit.x==0. || r<hit.x) {hit=vec2f(r,point.z);}
        }
        a=b;
        side=next;
    }
    spoke[lane]=hit;
    workgroupBarrier();
    // Keep the measured edge for intake. Pressure spreads across adjacent
    // columns (triangular window, RMS arc 0.67 m at a 3 m radius).
    var broad=vec2f(0.);
    for(var j=0u;j<13u;j++){
        broad+=spoke[(lane+74u+j)%80u]*(7.-abs(f32(j)-6.));
    }
    Aperture[626u+80u*i+lane]=vec4f(hit,broad/49.);
}
