struct Seat {
    curve:vec4f, yaw:f32,
    across:vec3f, axis:vec3f, front:vec3f
}
// Solve the chord including the horizontal offset of the working tip.
// Three angular limits keep the approach on the near circular branch.
fn chord(beta:f32,pitch:f32,h:f32,stroke:f32,twist:f32)->Seat {
    let u=cos(twist);
    let v=sin(twist);
    let axis=vec3f(sin(beta),cos(beta)*cos(pitch),cos(beta)*sin(pitch));
    let side=vec3f(cos(beta),-sin(beta)*cos(pitch),-sin(beta)*sin(pitch));
    let face=vec3f(0,-sin(pitch),cos(pitch));
    let vertical=h/cos(pitch);
    let z=vertical*sin(pitch)+axis.z*stroke;
    let x=-sqrt(max(1.,dot(BITE,BITE)-z*z));
    let dx=x-stroke*axis.x;
    let mid=atan2(dx,vertical);
    let half_turn=mid-beta;
    let distance_m=length(vec2f(dx,vertical))*half_turn/max(.001,sin(half_turn));
    let yaw=atan2(BITE.x,BITE.y)-atan2(x,z);
    let curve=vec4f(distance_m,2.*mid-beta,beta,pitch);
    return Seat(curve,yaw,u*side+v*face,axis,u*face-v*side);
}
