// Hemisphere leading a cylindrical cutter. Inputs in metres, N, W and s.
// Cut volume of one advance, evaluated as a difference of polynomials
// before rounding. A short stroke remains measurable far into the bore.
fn swept_cut(start:f32,travel:f32,r:f32)->f32{
    let a=clamp(start,0.,r);
    let h=clamp(travel,0.,r-a);
    return 3.14159265*(h*(a*(2.*r-a)+h*(r-a-h/3.))+r*r*(travel-h));
}
// tool = radius, speed limit, ram drag coefficient, mobilisation distance
// soil = density, gravity, initial bearing pressure, depth factor
// work = compaction surcharge, retained fraction, radius factor, lift factor
fn bore_work(x:f32,dx:f32,dt:f32,tool:vec4f,soil:vec4f,work:vec4f)->f32{
    // Gauss on [0,1] integrated over the actual swept area of the dome.
    let p=x+dx*vec4f(.0694318442,.3300094782,.6699905218,.9305681558);
    let r=tool.x;
    let u=min(p,vec4f(r));
    let chord=sqrt(max(vec4f(0.),u*(2.*r-u)));
    let weight=soil.x*soil.y;
    let mobilised=smoothstep(vec4f(0.),vec4f(max(1.e-6,tool.w)),p);
    let stress=soil.z+weight*mobilised*(soil.w*p+work.z*chord);
    let escape=weight*work.w*(1.-work.y)*p;
    let f=3.14159265*chord*chord*((1.+work.x)*stress+escape);
    let v=dx/dt;
    let drag=.5*soil.x*tool.z*v*v*swept_cut(x,dx,r);
    return dx*dot(f,vec4f(.17392742,.32607258,.32607258,.17392742))+drag;
}
// Return advance, total swept volume, loose volume and work used.
// Feed force acts through the accepted stroke. No power and no force
// means no cut, including on first touch where the area vanishes.
fn bore_step(x:f32,dt:f32,power:f32,thrust:f32,tool:vec4f,soil:vec4f,work:vec4f)->vec4f{
    if dt<=0. || tool.x<=0. || tool.y<=0. || (power<=0. && thrust<=0.) {return vec4f(0);}
    let supply=max(0.,power)*dt;
    var hi=tool.y*dt;
    var dx=hi;
    var spent=bore_work(x,hi,dt,tool,soil,work);
    if spent>supply+hi*thrust {
        dx=0.;
        spent=0.;
        for(var j=0u;j<14u;j++){
            let sample=.5*(hi+dx);
            let cost=bore_work(x,sample,dt,tool,soil,work);
            if cost<=supply+sample*thrust {dx=sample;spent=cost;}
            else {hi=sample;}
        }
    }
    let vol=swept_cut(x,dx,tool.x);
    return vec4f(dx,vol,vol*(1.-work.y),spent);
}
