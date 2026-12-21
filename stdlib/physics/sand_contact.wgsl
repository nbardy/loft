// Support sampled on the same directions at contiguous heights.
// The two levels must both enclose the object between them.
// The caller supplies contact_plane(index) as a unit normal and offset.
fn escape_vector(p:vec3f,base:u32,count:u32,dh:f32,levels:u32,pad:f32,flat:bool)->vec3f {
    let h=clamp(p.y/dh,0.,f32(levels-1u));
    let band=min(levels-2u,u32(h));
    let u=h-f32(band);
    let start=base+band*count;
    var best=1.e6;
    var push=vec3f(0);
    for(var i=0u;i<count;i++){
        let a=contact_plane(start+i);
        let b=contact_plane(start+i+count);
        let delta=b.w-a.w;
        let gap=a.w+u*delta+pad-dot(a.xyz,p);
        if gap<=0. {return vec3f(0);}
        // Height changes the offset too. Project onto the sloped
        // plane of the interpolant, not the original normal alone.
        let slope=select(0.,delta/dh,p.y>0. && p.y<dh*f32(levels-1u));
        let grad=vec3f(a.x,select(a.y-slope,0.,flat),a.z);
        let l2=dot(grad,grad);
        if l2>.001 && gap*gap<best*l2 {
            best=gap*gap/l2;
            push=grad*(gap/l2);
        }
    }
    return push;
}

// The supplied endpoint has entered every plane. The last crossing
// of the frame-linearized gaps fixes both the time and the reaction.
struct Entry { normal:vec3f, speed:f32, fraction:f32, face:u32 }
fn support_gap(p:vec3f,start:u32,count:u32,dh:f32,levels:u32,pad:f32)->vec4f {
    let h=clamp(p.y/dh,0.,f32(levels-1u));
    let band=min(levels-2u,u32(h));
    let a=contact_plane(start+band*count);
    let b=contact_plane(start+(band+1u)*count);
    let delta=b.w-a.w;
    let slope=select(0.,delta/dh,p.y>0. && p.y<dh*f32(levels-1u));
    // Use the same operation order as escape_vector. Two differently
    // rounded signs could lose a hit just before the common knot.
    let g=dot(a.xyz,p)-(a.w+(h-f32(band))*delta+pad);
    return vec4f(a.x,a.y-slope,a.z,g);
}
fn wall_entry(a:vec3f,b:vec3f,base:u32,count:u32,dh:f32,levels:u32,pad:f32,dt:f32,hz:f32)->Entry {
    var result=Entry();
    for(var i=0u;i<count;i++){
        let prior=support_gap(a,base+i-count*levels,count,dh,levels,pad).w;
        let last=support_gap(a,base+i,count,dh,levels,pad).w;
        let outside=mix(last,prior,min(1.,dt*hz));
        if outside<=0. {continue;}
        let stop=support_gap(b,base+i,count,dh,levels,pad);
        let total=outside-stop.w;
        let norm2=dot(stop.xyz,stop.xyz);
        // The caller has already tested the outer tolerance. A
        // positive residual there is a hit at the end only if closing.
        if total<=0. || norm2<=.001 || outside<result.fraction*total {continue;}
        let inv=inverseSqrt(norm2);
        result=Entry(stop.xyz*inv,total*inv/dt,min(1.,outside/total),i);
    }
    return result;
}
