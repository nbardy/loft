struct GrowthNode { site_light:vec4f, topology:vec4f }
struct PipeSection { axis_radius:vec4f, seam_arc:vec4f, fork:vec4f }
@group(1) @binding(0) var<storage,read> TreeNodes:array<GrowthNode>;
@group(2) @binding(0) var<storage,read_write> Pipes:array<PipeSection>;

fn pipe_unit(v:vec3f, fallback:vec3f)->vec3f {
    return select(fallback,v*inverseSqrt(max(dot(v,v),1e-16)),dot(v,v)>1e-16);
}
// Three-point Gauss-Legendre integration of the Hermite spline speed.
fn pipe_speed(t:f32,chord:vec3f,a:vec3f,b:vec3f)->f32 {
    return length(mix(a,b,t)+6.*t*(1.-t)*(chord-.5*(a+b)));
}
@compute @workgroup_size(1) fn size_pipes() {
    let count=min(arrayLength(&Pipes),arrayLength(&TreeNodes));
    let exponent=f32({{EXPONENT}});
    for(var i=0u;i<count;i++) {Pipes[i]=PipeSection(vec4f(0),vec4f(0),vec4f(-1,0,0,0));}
    // Parents precede children: one reverse traversal conserves pipe load
    // without float atomics, recursion, or a depth limit.
    for(var j=count;j>0u;j--) {
        let i=j-1u; let n=TreeNodes[i];
        if n.topology.y==0 {continue;}
        var s=Pipes[i];
        if s.fork.z==0 {s.fork.y=pow(max(n.topology.z,1e-6),exponent);}
        s.axis_radius.w=pow(s.fork.y,1./exponent); Pipes[i]=s;
        if i==0u {continue;}
        let parent=u32(n.topology.x);
        var f=Pipes[parent].fork;
        let axis=n.topology.y==2.;
        var primary=f.x<0;
        if f.x>=0 {
            let other=u32(f.x); let other_axis=TreeNodes[other].topology.y==2.;
            primary=(axis && !other_axis) || (axis==other_axis && s.fork.y>Pipes[other].fork.y);
        }
        if primary {f.x=f32(i);}
        Pipes[parent].fork=vec4f(f.x,f.y+s.fork.y,f.z+1.,0);
    }
    for(var i=0u;i<count;i++) {
        let node=TreeNodes[i]; if node.topology.y==0 {continue;}
        let p=u32(node.topology.x); let center=node.site_light.xyz;
        var incoming=pipe_unit(center-TreeNodes[p].site_light.xyz,vec3f(0,1,0));
        let main=Pipes[i].fork.x; var outgoing=incoming;
        if main>=0 {outgoing=pipe_unit(TreeNodes[u32(main)].site_light.xyz-center,incoming);}
        let axis=pipe_unit(incoming+outgoing,outgoing);
        var seam=vec3f(1,0,0); var arc=0.;
        if i!=0u {
            let prev=Pipes[p]; let v=cross(prev.axis_radius.xyz,axis);
            let old=prev.seam_arc.xyz;
            // Shortest-arc (Bishop) transport. At an exact reversal the old
            // transverse vector remains a valid seam on the reversed axis.
            seam=old+cross(v,old)+cross(v,cross(v,old))/max(1e-8,1.+dot(prev.axis_radius.xyz,axis));
            let delta=center-TreeNodes[p].site_light.xyz; let span=length(delta);
            let start=select(incoming,prev.axis_radius.xyz,prev.fork.x==f32(i));
            let a=start*span; let b=axis*span;
            arc=prev.seam_arc.w+(5.*pipe_speed(.112701665,delta,a,b)
                +8.*pipe_speed(.5,delta,a,b)+5.*pipe_speed(.887298335,delta,a,b))/18.;
        } else if abs(axis.x)>.9 {seam=vec3f(0,0,1);}
        // Limit the radius derivative on a fork to preserve monotone taper.
        let radius=Pipes[i].axis_radius.w;
        var slope=0.;
        if main>=0. {
            let c=u32(main); let next_radius=Pipes[c].axis_radius.w;
            slope=(next_radius-radius)/max(1e-6,distance(center,TreeNodes[c].site_light.xyz));
            if i!=0u && Pipes[p].fork.x==f32(i) {
                let previous=(radius-Pipes[p].axis_radius.w)/max(1e-6,distance(center,TreeNodes[p].site_light.xyz));
                slope=select(0.,sign(slope)*min(abs(previous),abs(slope)),previous*slope>0.);
            }
        }
        Pipes[i].fork.w=slope;
        Pipes[i].axis_radius=vec4f(axis,radius);
        Pipes[i].seam_arc=vec4f(normalize(seam-axis*dot(axis,seam)),arc);
    }
}
