// Additional surface gradients for close inspection of rolled stock.
// RGB stores mean U,V and the raw second moment. A is signed displacement.
uniform highp sampler2D scoring;

vec3 scDie(vec3 uv,vec3 w,out vec2 response){
    vec4 x=texture(scoring,uv.zy),y=texture(scoring,uv.zx),z=texture(scoring,uv.xy);
    // Each chart has a different mean slope near ties. Mix residuals
    // after subtracting the mean so a chart change adds no false grit.
    vec3 spread=max(vec3(0.),vec3(x.b,y.b,z.b)-
                    vec3(dot(x.rg,x.rg),dot(y.rg,y.rg),dot(z.rg,z.rg)));
    response=vec2(dot(w*w,spread),dot(w,vec3(x.a,y.a,z.a)));
    return w.x*vec3(0.,x.g,x.r)+w.y*vec3(y.g,0.,y.r)+w.z*vec3(z.r,z.g,0.);
}

void scoreAlloy(inout Alloy a,vec3 p,vec3 gn,vec3 pigment,vec2 chart,float strength,float polish){
    vec3 w=gn*gn;
    w=w*w*w;
    w/=max(1.e-8,w.x+w.y+w.z);
    vec3 phase=pigment*vec3(2.37,4.13,1.67);
    vec2 broad,fine;
    vec3 cut=scDie(p/.416+phase,w,broad);
    vec3 hair=scDie(p/.109-phase.zxy,w,fine);
    // One primary texel spans .000203 units. The stock shader already
    // supplies the distant finish beyond a eight-texel footprint.
    float fp=sqrt(length(cross(dFdx(p),dFdy(p))));
    float amount=strength*(1.-.48*polish)*(1.-smoothstep(.00038,.00168,fp));
    float rim=max(smoothstep(.78,.995,max(abs(chart.x),abs(chart.y))),
                  smoothstep(.12,.42,length(a.normal-gn)));
    float mark=broad.y+.58*fine.y;
    float pit=smoothstep(1.,2.3,-mark);
    float gain=amount*(1.14+.43*rim)*mix(1.,.29+.71*rim,pit);
    vec3 slope=gain*(cut+.64*hair);
    slope-=gn*dot(gn,slope);
    a.normal=normalize(a.normal-slope);
    a.tangent=normalize(a.tangent-a.normal*dot(a.normal,a.tangent));

    // Broken oxide scatters in the trench. A compacted ridge exposes
    // smoother metal and only catches light at its own reflection angle.
    float lip=gain*clamp(mark*1.85,0.,1.);
    float bed=gain*clamp(-mark,0.,1.);
    a.base*=1.+.39*lip-.30*bed;
    a.occlusion*=1.-.26*bed;
    a.metal=mix(a.metal,.98,min(.86,lip));
    float rough=clamp(a.rough+.113*bed-.151*lip,.09,.85);
    float residual=.5*gain*gain*(broad.x+.64*.64*fine.x);
    a.rough=min(1.,sqrt(sqrt(rough*rough*rough*rough+residual)));
}
