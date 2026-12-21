// Integrate the thin drift outside the simulation. Clip to the first
// visible surface. A view looking across the gap cannot pick up light
// from the reverse side of the bank.
fn crest_dust(eye:vec3f,ray:vec3f,end:f32,t:f32,settings:vec4f,wind:vec2f)->f32 {
    if settings.x<=0. {return 0.;}
    let inv=1./select(ray,vec3f(.000001),abs(ray)<vec3f(.000001));
    let a=(vec3f(-61.,-2.,38.5)-eye)*inv;
    let b=(vec3f(61.,15.,71.)-eye)*inv;
    let lo=min(a,b);
    let hi=max(a,b);
    let near=max(.25,max(lo.x,max(lo.y,lo.z)));
    let far=min(end,min(hi.x,min(hi.y,hi.z)));
    if near>=far {return 0.;}
    var tau=0.;
    let dt=(far-near)/28.;
    for(var j=0u;j<28u;j++){
        let p=eye+ray*(near+(f32(j)+.5)*dt);
        let profile=ridge_line(p.xz,settings.y);
        let delta=p.z-profile.x;
        if abs(delta)>6.5 || p.y>settings.x*profile.y+4. {continue;}
        let base=sand_base(p.xz);
        let gap=p.y-scenic_height(p.xz,base,settings);
        if gap>2.87 {continue;}
        let moving=p.xz-wind*t;
        let eddy=grain3(vec3f(.51*moving.x,.37*moving.y,1.4*p.y));
        let gust=grain3(vec3f(1.18*moving.x,1.78*p.y,1.91*moving.y));
        let weight=.38+.79*eddy+.45*gust;
        let vertical=max(0.,gap-.083*(eddy+gust-1.));
        let profile_weight=exp(-.5*delta*delta/(2.2*2.2)-vertical/.41);
        tau+=.098*profile_weight*weight*dt;
    }
    return tau*saturate(settings.x);
}
