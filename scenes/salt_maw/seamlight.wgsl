// A strip of warm sky grazing the mantle. Give it the scene's sun
// attenuation and solve the occlusion within each exposed arc separately.
fn warm_arc(i:u32,p:Node,n:vec3f,eps:f32,beam:f32,direct:f32,ctl:vec4f)->vec4f {
    let sun=key();
    let turn=stop_settings().z;
    let side=vec3f(sin(turn),0.,cos(turn));
    let axis=sun*cos(ctl.y)+side*sin(ctl.y);
    let tangent=side*cos(ctl.y)-sun*sin(ctl.y);
    let amount=arc_light(vec2f(dot(n,axis),dot(n,tangent)),ctl.z);
    let j=241u*(i/241u)+(i%241u+120u)%240u;
    let ring=normalize(p.pos.xyz-Shell[j].pos.xyz);
    let envelope=arc_light(vec2f(dot(ring,axis),dot(ring,tangent)),ctl.z).mean;
    let strength=ctl.x*smoothstep(.017,.278,envelope)*smoothstep(.08,1.95,-p.uv.y);
    let count=u32(round(ctl.w));
    // A zero on a back face or behind the barn door spends no rays.
    if strength<=0. || amount.mean<=0. {
        return vec4f(amount.mean,0.,envelope,0.);
    }
    var open=0.;
    let haze={{ARC_SCREEN}}();
    for(var k=0u;k<count;k++){
        let ray=arc_sample(amount,(f32(k)+.5)/f32(count));
        let d=axis*ray.x+tangent*ray.y;
        var visible=1.;
        if haze.x>0. {
            // Work in horizontal distance times height, so a ray at
            // the zenith has a finite, unambiguous answer.
            let flat=length(d.xz);
            let gap=(p.pos.y-haze.y)*flat+haze.x*d.y;
            let width=max(.000001,haze.z*flat);
            visible=smoothstep(-width,width,gap);
            if visible<=0. {continue;}
        }
        let blocked=intersectMesh(p.pos.xyz+eps*n,d,.25*eps,900.,true);
        if blocked.tri==0u {open+=visible;}
    }
    let exposure=amount.mean*open/f32(count);
    let shade=1.-.948*smoothstep(.005,.265,direct);
    return vec4f(amount.mean,exposure,envelope,exposure*strength*shade*beam);
}
