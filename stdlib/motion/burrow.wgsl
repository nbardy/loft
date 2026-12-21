// The caller binds BurrowSpine from the burrow schedule. Interpolate by
// arc station, never by world height. A tangent continuation at either end
// allows a mouth to emerge from a negative station with no kink at zero.
struct BurrowStation { origin:vec4f, axis:vec4f, across:vec4f }
struct BurrowFrame { p:vec3f, across:vec3f, front:vec3f, axis:vec3f }
fn burrow_pose(metres:f32,pose:u32)->BurrowFrame {
    // The first interval stores the uniform station spacing in metres.
    // Using 25 cm here clamps a longer spine before its head.
    let spacing=max(.25,BurrowSpine[321u*pose+1u].origin.w);
    let q=clamp(metres/spacing,0.,320.);
    let i=min(u32(q),319u);
    let u=q-f32(i);
    let a=BurrowSpine[321u*pose+i];
    let b=BurrowSpine[321u*pose+i+1u];
    let axis=normalize(mix(a.axis.xyz,b.axis.xyz,u));
    let heading=mix(a.across.xyz,b.across.xyz,u);
    let side=normalize(heading-axis*dot(heading,axis));
    let p=mix(a.origin.xyz,b.origin.xyz,u*u*(3.-2.*u))
        +spacing*u*(1.-u)*((1.-u)*a.axis.xyz-u*b.axis.xyz);
    return BurrowFrame(p+(metres-spacing*q)*axis,side,cross(side,axis),axis);
}
fn burrow_frame(metres:f32)->BurrowFrame {
    return burrow_pose(metres,0u);
}
// Only valid on the extended table produced by fitted_burrow.
struct BurrowDrive { curve:vec4f,base:vec4f,twist:vec4f }
fn burrow_drive(pose:u32)->BurrowDrive {
    let d=BurrowSpine[100794u+pose];
    return BurrowDrive(d.origin,d.axis,d.across);
}
