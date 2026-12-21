// Three eroded scarps. Use direction, not screen position, to keep
// the skyline registered through an orbit or a narrow crop.
fn distantPlain(rd:vec3f,l:vec3f,density:f32)->vec3f {
    let az=vec3f(rd.x,0,rd.z)/max(.001,length(rd.xz));
    let y=rd.y;
    let glint=pow(saturate(dot(rd,l)),6.);
    let haze=vec3f(1.58,1.23,.79)+glint*vec3f(1.8,1.14,.47);
    let sky=mix(haze,vec3f(.185,.381,.622),smoothstep(-.024,.277,y));
    if y>.16 {return sky;}
    let grit=grain3(az*137.)-.5;
    let peak=.046+.079*grain3(az*7.)+.022*grain3(az*29.)+.009*grit;
    let shelf=.012+.062*smoothstep(.22,.8,grain3(az*11.+3.))+.013*grain3(az*48.)+.007*grit;
    let hill=-.018+.056*grain3(az*13.+11.)+.011*grain3(az*66.);
    let strata=grain3(az*42.+vec3f(0,194.*y,0));
    let rock=mix(vec3f(.25,.166,.177),vec3f(.81,.393,.163),strata);
    var land=mix(vec3f(.286,.357,.54),sky,smoothstep(peak-.0015,peak+.0015,y));
    land=mix(rock*.62,land,smoothstep(shelf-.001,shelf+.001,y));
    land=mix(rock,land,smoothstep(hill-.001,hill+.001,y));
    let veil=(1.-smoothstep(-.064,.15,y))*(1.-smoothstep(peak-.002,peak+.002,y));
    return mix(land,haze,veil*(1.-exp(-.56*density)));
}

// Integrate only through the procession, stopping at the first opaque hit.
// The near edge of a foot stays clear while its wake veils the far leg.
fn dustLight(col:vec3f,ro:vec3f,rd:vec3f,l:vec3f,t:f32,cfg:vec4f)->vec3f {
    if min(ro.y,ro.y+t*rd.y)>2.2 {return col;}
    let mid=-dot(ro,rd);
    let a=max(0.,mid-9.);
    let b=min(t,mid+9.);
    if b<=a {return col;}
    let ds=(b-a)/24.;
    var tau=0.;
    for(var i=0;i<24;i++){
        let p=ro+rd*(a+(f32(i)+.5)*ds);
        if p.y>2.2 || abs(p.z)>7. || abs(p.x)>9. {continue;}
        let fore=p.x<1.4;
        let j=legPose(fore,legPhase(p,fore),p.z>0.);
        let off=vec2f(p.x,abs(p.z))-j.heel.xz;
        let q=(off-vec2f(.35+p.y,0))*vec2f(.51,.83);
        var cloud=exp(-dot(q,q))*(1.-.44*j.lift);
        if controls().y>.5 && rankDust(p) {
            for(var k=0u;k<rankCount;k++){
                let w=(p.xz-rankOrigin(k).xz-vec2f(.43+p.y,0))*vec2f(.85,1.32);
                cloud+=1.09*exp(-dot(w,w)-.94*p.y);
            }
        }
        let drift=p-vec3f(.34*sin(6.283185*controls().x),0,0);
        let eddy=grain3(drift*1.75)+.41*grain3(drift*5.8);
        tau+=ds*cloud*exp(-p.y*1.66)*smoothstep(.36,.97,eddy);
    }
    let dust=mix(vec3f(1.123,.51,.187),vec3f(1.26,.425,.108),morning());
    let glow=dust*(.73+.64*pow(saturate(dot(rd,l)),3.))*cfg.x;
    return mix(col,glow,1.-exp(-tau*mix(.61,.78,morning())*cfg.z));
}
