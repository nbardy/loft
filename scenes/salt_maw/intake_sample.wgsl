{{GRAIN_SPACE}}
{{SAND_COLUMN}}

// The prefix is spatial even where the local density vanishes.
// Irradiance is conditional on finding sand, so premultiply it.
fn incident_at(i:u32)->vec4f {
    let bits=IntakeLight[i];
    let sigma=bitcast<f32>(bits.y);
    let code=bits.x>>16u;
    let path=select(0.,bitcast<f32>((code<<13u)+0x33800000u),code!=0u);
    return vec4f(unpack4x8unorm(bits.x).xy*sigma,path,sigma);
}
fn incident_slice(i:u32,x:f32,w:vec3f,back:u32,front:u32)->vec4f {
    let a=mix(incident_at(i-back),incident_at(i-back+1u),x);
    let b=mix(incident_at(i),incident_at(i+1u),x);
    let c=mix(incident_at(i+front),incident_at(i+front+1u),x);
    return w.x*a+w.y*b+w.z*c;
}

fn intake_sample(q:vec3f,mu:f32)->vec4f {
    if any(q<vec3f(0.)) || any(q>=vec3f(127.)) {return vec4f(0.);}
    // Cross the steep vertical gradient with a C1 quadratic spline.
    // Linear reconstruction makes each layer brighten along its own
    // row as a tilted, optically thick crest passes through the grid.
    let cell=vec3u(q+vec3f(0.,.5,0.));
    let i=sand_index(cell);
    let u=q-vec3f(cell);
    let w=vec3f(.5*(.5-u.y)*(.5-u.y),.75-u.y*u.y,.5*(.5+u.y)*(.5+u.y));
    let back=select(0u,128u,cell.y>0u);
    let front=select(0u,128u,cell.y<127u);
    let a=incident_slice(i,u.x,w,back,front);
    let b=incident_slice(i+16384u,u.x,w,back,front);
    let field=mix(a,b,u.z);
    if field.w<=0. {return vec4f(0.);}
    // Integrate the piecewise linear density exactly between cell
    // centres. Blending already-shaded cells repeats a bright band
    // each time an oblique surface cuts through a fresh solar column.
    let half_cell=.125/max(1.e-7,{{VOLUME_SHARE}}());
    let prefix=max(0.,field.z+half_cell*u.z*(1.-u.z)*(a.w-b.w));
    let end=incident_slice(i%16384u+127u*16384u,u.x,w,back,front);
    let total=max(prefix,end.z+half_cell*end.w);
    let flux=column_return(prefix,total,mu);
    let source=SAND_OMEGA*(field.y*vec3f(.181,.107,.061)+.25*vec3f(2.97,2.23,1.51)*field.x*flux);
    return vec4f(source,field.w);
}
