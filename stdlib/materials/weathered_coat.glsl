// Optional layer after rolledAlloy. One object unit spans a major panel.
// A chart coordinate of zero is continuous. ±1 denotes a manufactured edge.
uniform highp sampler2D wearMap;

void wearCoat(inout Alloy a,vec3 p,vec3 n,vec2 chart,float strength){
    vec3 w=n*n;
    w=w*w*w;
    w/=max(1.e-8,w.x+w.y+w.z);
    // Blend gradients in object coordinates. The three deposits have
    // different offsets, so their independent variances use squared weights.
    vec3 uv=p/.637;
    vec4 x=texture(wearMap,uv.zy+vec2(.297,.094));
    vec4 y=texture(wearMap,uv.zx+vec2(.749,.614));
    vec4 z=texture(wearMap,uv.xy+vec2(.129,.856));
    x.rg=(255.*x.rg-128.)/320.;
    y.rg=(255.*y.rg-128.)/320.;
    z.rg=(255.*z.rg-128.)/320.;
    // All derivative-dependent reads precede this exit. Bypassed surfaces
    // keep their exact input tangent and roughness, including clear glazing.
    if(strength<=0.)return;
    vec3 energy=vec3(x.b,y.b,z.b)*(255./1536.);
    vec3 lost=max(vec3(0.),energy-vec3(dot(x.rg,x.rg),dot(y.rg,y.rg),dot(z.rg,z.rg)));
    vec3 gradient=w.x*vec3(0.,x.g,x.r)+w.y*vec3(y.g,0.,y.r)+w.z*vec3(z.r,z.g,0.);
    gradient-=n*dot(gradient,n);
    // Seams admit moisture. Keep most of a sound panel undisturbed.
    float edge=smoothstep(.63,.985,max(abs(chart.x),abs(chart.y)));
    float gain=strength*(.78+.22*edge);
    float area=dot(w,vec3(x.a,y.a,z.a));
    float bed=gain*area;
    float shoulder=gain*min(1.,5.8*length(gradient))*(1.-area);
    vec3 steel=vec3(.184,.141,.102)*(.64+.36*a.metal);
    a.base=mix(a.base,steel,bed*.89);
    a.base=mix(a.base,vec3(.55,.578,.595),.22*shoulder);
    a.metal=mix(a.metal,.48,.84*bed);
    a.metal=mix(a.metal,.98,shoulder*.73);
    a.occlusion*=1.-.32*bed;
    a.normal=normalize(a.normal-gain*gradient);
    a.tangent=normalize(a.tangent-dot(a.normal,a.tangent)*a.normal);
    // Add only the variance that the filtered gradient cannot carry.
    float r=clamp(a.rough+.16*bed-.099*shoulder,.103,.84);
    a.rough=min(1.,sqrt(sqrt(r*r*r*r+.5*gain*gain*dot(w*w,lost))));
}
