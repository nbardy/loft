fn env_radiance(p:vec3f,w:vec3f)->vec3f {
    let sky=canopy_sky(w,ZENITH);
    // Distant unresolved needle fans; geometry supplies near and middle ranks.
    let dome=w.xz/max(0.095,0.48+w.y);
    let leaves=fb(dome*8.3+vec2f(1.17,-2.4))+0.19*(fb(dome*85)-0.5);
    let opening=smoothstep(.412,.504,leaves+.13*w.y);
    // At eye level the opposite bank continues into forest. Above its crown
    // the same angular gaps open onto the bright overcast vault.
    let skyline=-.014+.074*fb(vec2f(w.x,w.z)*7.2);
    let crown=smoothstep(skyline-.035,skyline+.075,w.y);
    return mix(vec3f(0.095,0.132,0.035)*(0.6+leaves),mix(vec3f(.18,.197,.144)*(1+.50*leaves),sky*2.15,crown),opening)*mix(0.32,1.0,smoothstep(-0.18,0.04,w.y));
}
fn mist_color(p:vec3f,rd:vec3f,d:f32,c:vec3f)->vec3f {
    let tau=max(0.0,d-3.4)*.024; let gap=canopy_gap(0.65,2.0+1.7*noise(p.xz*0.18),0.65);
    let scatter=canopy_mist(rd,OPENING,0.15+0.85*gap,tau,ZENITH*0.78);
    return c*exp(-tau)+scatter+vec3f(0.21,0.21,0.205)*(1-exp(-tau))*gap;
}


fn incoming_sky(p:vec3f,d:vec3f)->vec3f {
    if d.y<0 {return vec3f(.018,.022,.013);}
    let gap=canopy_gap(d.y,sky_lai(p,d),.74);
    let projected=p.xz+d.xz*max(0.0,6.8-p.y)/max(.15,d.y);
    let window=creek_window(projected);
    // Where the creek opens directly to the sky, the distant tree line no
    // longer lies above the receiver. The resolved branches still occlude it.
    let sky=mix(env_radiance(p,d),canopy_sky(d,ZENITH)*1.45,.54*(1-smoothstep(.40,1.12,window)));
    // Directional radiance, before the receiver cosine. The low-frequency
    // canopy term integrates first and subsequent orders of leaf scatter.
    return canopy_light_field(d,d,sky,gap,vec3f(.12,.27,.083),PI);
}
