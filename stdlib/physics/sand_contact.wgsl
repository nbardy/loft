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
