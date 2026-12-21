// Keep both the support of the bilinear bed and the original grid in
// its neighbourhood. Only the outer samples open out into the long view.
fn desert_position(grid:vec2f,settings:vec4f)->vec2f {
    let p=grid*(.49+.000050*grid*grid);
    let edge=saturate((abs(grid)-vec2f(76,72))/vec2f(52,24));
    let distant=sign(grid)*edge*edge*edge*vec2f(238,286);
    // The camera-side dune needs the fine mesh. The back and the two
    // sides recede into haze and can afford longer triangles.
    // A long lens can be beyond the near edge of the mesh. Stretch
    // only the last four rows beyond the crest, or the bottom of the
    // image sees the sky through the end of the desert.
    let near=saturate((grid.y-92.)/4.);
    let z=select(distant.y,212.*near*near*near,grid.y>0.);
    return p+saturate(settings.z)*vec2f(distant.x,z);
}
fn dune_blade(x:f32,z:f32,h:f32,lee:f32)->f32 {
    let lip=sqrt(z*z+.12);
    let slope=mix(.278,.594,smoothstep(-.6,.6,z));
    let d=max(0.,h-(lip-.31)*slope);
    let comb=.153*sin(.41*x+.23*z)+.083*cos(.936*x-.28*z);
    let f=grain3(vec3f(x*.69,z*.47,1.26))-.5;
    return (d+(.24*f+comb)*smoothstep(.0,1.24,d))*lee;
}
fn ridge_line(p:vec2f,offset:f32)->vec2f {
    let x=p.x-offset;
    let small=grain3(vec3f(p*vec2f(.128,.082),4.9))-.5;
    let scallop=2.5*sin(.137*x+.84)+.63*cos(.322*x+.395)+.78*small;
    let z=52.+.136*x+scallop+1.9*cos(.061*x);
    let left=exp(-.0055*(x+13.)*(x+13.));
    let right=exp(-.008*(x-22.)*(x-22.));
    let h=.83+5.61*left+2.82*right+.26*small;
    return vec2f(z,h);
}
fn foredune(p:vec2f,offset:f32)->f32 {
    let shape=ridge_line(p,offset);
    let x=p.x-offset;
    let left=exp(-.0055*(x+13.)*(x+13.));
    let right=exp(-.008*(x-22.)*(x-22.));
    let gap=p.y-shape.x;
    let crest=dune_blade(x,gap,shape.y,1.);
    let split=dune_blade(x+7.,gap-5.61+.284*x,1.43+.78*left,.91);
    let low=dune_blade(x-16.,p.y-72.+.24*x+1.4*cos(.21*x),.98+1.16*right,.87);
    return max(crest,max(split,low));
}
fn ergs(p:vec2f)->f32 {
    let rock=grain3(vec3f(p*vec2f(.019,.026),5.47));
    let slope=grain3(vec3f(p*vec2f(.013,.024),1.13));
    let fold=p.y+.249*p.x+12.*sin(p.x*.034)+11.*rock;
    let phase=.0187*fold;
    let crest=fract(phase+.69);
    let back=min(crest/.714,(1.-crest)/.286);
    let variation=grain3(vec3f(p*vec2f(.052,.044),1.98));
    let range_m=2.91+9.24*slope+1.31*variation;
    let higher=7.*smoothstep(139.,275.,length(p));
    return (range_m+higher)*back+.89*variation;
}
fn scenic_height(p:vec2f,base:f32,settings:vec4f)->f32 {
    var y=base;
    // Guard the next vertex too. The row at 37.19 m is outside the
    // deposit stencil but shares a triangle with its last active row.
    if settings.x>0. && p.y>38.5 {
        let mask=smoothstep(38.5,46.,p.y)*(1.-smoothstep(72.,89.,p.y));
        let front=foredune(p,settings.y);
        y+=mask*(front*settings.x-.78*base*saturate(settings.x));
    }
    let far=max(-p.y,.73*abs(p.x));
    if settings.z>0. && far>58. {
        let mask=smoothstep(58.,93.,far);
        y+=mask*(settings.z*ergs(p)-.59*base*saturate(settings.z));
    }
    if leaping() && settings.z>0. {
        // Stagger two transverse ridges between the toe and the coarse
        // far field. Never shade over a triangle that the bed can move.
        let outside=max(-p.y-38.5,p.x-52.);
        if outside>0. {
            let drift=p.y+.37*p.x;
            let head=p.x-.37*p.y;
            let horn=7.4*sin(.063*drift+.31)+2.7*sin(.14*drift);
            let first=head-76.-horn;
            let second=head-126.+12.*cos(.054*drift-.21);
            let a=8.2+2.95*sin(.073*drift)-max(-.36*first,.592*first);
            let b=13.6+4.26*cos(.054*drift)-max(-.274*second,.516*second);
            let weight=smoothstep(0.,18.,outside)*(1.-smoothstep(11.,53.,p.y));
            let high=max(a,b)*settings.z;
            y+=weight*max(0.,high-.87*y);
        }
    }
    return y;
}
