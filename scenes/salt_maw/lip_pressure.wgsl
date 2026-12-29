{{NOISE}}
{{DEPOSIT}}
{{SCARP}}
{{FOOTPRINT}}
@group(1) @binding(0) var<storage,read_write> Support:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> Aperture:array<vec4f>;
@group(1) @binding(3) var<storage,read> SkinTrace:array<vec4f>;
@group(1) @binding(4) var<storage,read> SandPatch:array<vec2f>;
{{PATCH}}

var<workgroup> section:array<vec4f,80>;
var<workgroup> run:u32;
fn chart(p:vec3f,across:vec2f)->vec2f {
    return vec2f(dot(across,p.xy),p.z);
}

// One group per half tick. The projecting meridian is evaluated once
// for the whole bank, from the actual outer rim and its inner return.
@compute @workgroup_size(128) fn load_rim(
    @builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) lane:u32) {
    if lane==0u {run=select(0u,1u,FlightStamp[9].x>.5 && FlightStamp[45].x>0.);}
    if workgroupUniformLoad(&run)==0u {return;}
    let t=group.x;
    let interval=(max(1u,t)-1u)/2u;
    let u=select(.25,.75,t%2u==0u);
    let k=interval*2u;
    let lip=mix(Aperture[k],Aperture[k+2u],u);
    let motion=mix(Aperture[k+1u],Aperture[k+3u],u);
    let axis=normalize(motion.xyz);
    let across=vec2f(-axis.y,axis.x);
    if lane<80u {
        let a=interval*8720u+8000u+lane;
        let outer=mix(SkinTrace[a].xyz,SkinTrace[a+8720u].xyz,u);
        let inner=mix(SkinTrace[a+640u].xyz,SkinTrace[a+9360u].xyz,u);
        section[lane]=vec4f(chart(outer-lip.xyz,across),chart(inner-lip.xyz,across));
    }
    workgroupBarrier();
    let enabled=FlightStamp[45].w>0. && t>0u && axis.y>0. && motion.w>0.;
    let reach=5.6+clamp(FlightStamp[43].y*.84,0.,12.);
    for(var i=lane;i<3072u;i+=128u){
        let index=t*3072u+i;
        Support[index]=vec4f(0.);
        if !enabled {continue;}
        let p=vec2f(-27.,0.)+.72*(vec2f(f32(i%64u),f32(i/64u))-vec2f(31.5,23.5));
        let base=face_level(p,FlightStamp[39].x,sand_base(p))+
            FlightStamp[45].x*sand_patch_sample(p,(f32(t)-.5)/48.,FlightStamp[0]).x;
        let d=vec3f(p.x,base,p.y)-lip.xyz;
        let s=dot(d,axis);
        if s<=-2.35 || s>=reach {continue;}
        // Use the measured static spreading ratio only as a prior.
        // The finite source spans more than a cell even at contact.
        let h=sqrt(1.44+.691375*s*s);
        let r=chart(d,across);
        var a=section[79]-vec4f(r,r);
        var fraction=vec2f(0.);
        for(var j=0u;j<80u;j++){
            let b=section[j]-vec4f(r,r);
            fraction+=vec2f(stress_edge(a.xy,b.xy,h),stress_edge(a.zw,b.zw,h));
            a=b;
        }
        let fill=saturate(abs(fraction));
        let column=smoothstep(-2.35,2.35,s)*(1.-smoothstep(.72*reach,reach,s));
        let ram=motion.w*axis.y;
        let push=.5*ram*ram*column*max(0.,fill.x-fill.y);
        // xy are integrated by collapse. z is pressure per bulk density
        // [m²/s²], w is the fraction of support lost inside the bevel.
        Support[index]=vec4f(0.,0.,FlightStamp[45].x*push,fill.y*column);
    }
}
