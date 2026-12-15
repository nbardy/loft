{{VIEW}}
{{GEOMETRY}}
const SKIP=vec4f(0.,0.,-1.,1.);
fn castLight(id:u32,close:bool)->vec4f {
    camera();
    if noHull() || (id>=1098954u && id<1114218u && !hangar) || (close && shadowWindow.z<=0.) {return SKIP;}
    let q=sunFrame*position(corner(Corners[id]));
    let crop=select(vec3f(0.,0.,1.),shadowWindow,close);
    return vec4f((q.xy-crop.xy)/(2.72*crop.z),.5-.125*q.z,1.);
}
@vertex fn sun(@builtin(vertex_index) id:u32)->@builtin(position) vec4f {return castLight(id,false);}
@vertex fn cropSun(@builtin(vertex_index) id:u32)->@builtin(position) vec4f {return castLight(id,true);}
@vertex fn lensDepth(@builtin(vertex_index) id:u32)->@builtin(position) vec4f {
    camera();
    if noHull() || (id>=1098954u && id<1114218u && !hangar) || (id>=1114218u && (Lens[0].w==0. || channel!=0)) {return SKIP;}
    return project(position(corner(Corners[id])),0.);
}
@fragment fn depthOnly() {}
