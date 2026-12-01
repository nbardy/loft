// Linear RGB absorption coefficients per metre for an amber, tannin-rich creek.
fn tannin_transmittance(metres:f32)->vec3f {return exp(-max(0.0,metres)*vec3f(.35,1.4,3.5));}
fn water_fresnel(mu:f32)->f32 {
    // The sign selects the incident medium. Water-to-air light outside
    // Snell's window is totally internally reflected.
    let eta=select(1.333,1.0/1.333,mu>=0);let c=clamp(abs(mu),0,1);
    let st2=eta*eta*(1-c*c);if st2>=1 {return 1;}
    let ct=sqrt(1-st2);
    let rs=(eta*c-ct)/max(eta*c+ct,1e-6);
    let rp=(c-eta*ct)/max(c+eta*ct,1e-6);
    return .5*(rs*rs+rp*rp);
}
// p=(cross-stream, downstream), relative to an exposed obstruction.
// Return free surface elevation and its exact two slopes.
fn obstacle_wake(p:vec2f,r:f32)->vec3f {
    let x=p.x/r;let z=p.y/r;let v=vec2f(x,z);
    let bow=exp(-2.6*dot(v-vec2f(0,-.83),v-vec2f(0,-.83)));
    let center=sqrt(x*x+.015)-.32*z-.69;
    let a=exp(-6*center*center-.90*(z-1.15)*(z-1.15));
    let d=vec2f(-12*center*x/sqrt(x*x+.015),3.84*center-1.8*(z-1.15));
    return vec3f(.046*r*bow+.023*r*a,-.2392*bow*(v-vec2f(0,-.83))+.023*a*d);
}
fn riffle_foam(chart:vec2f,shear:f32)->f32 {
    let q=chart*vec2f(13,8);let k=vec2i(floor(q));var d=1e3;
    for(var j=-1;j<=1;j++){for(var i=-1;i<=1;i++){
        let cell=k+vec2i(i,j);let h=fract(sin(dot(vec2f(cell),vec2f(41.7,113.9)))*vec2f(2647.3,1583.7));
        let v=q-vec2f(cell)-.5-.52*(h-.5);let r=dot(v,v);
        d=min(d,r);
    }}
    // Aerated water is a connected raft perforated by round clear windows.
    // Sparse downstream bubbles persist as the raft drains away.
    let radius=.18+.18*sin(1.3*chart.y+2.4*chart.x);
    let raft=smoothstep(radius-.05,radius+.07,sqrt(d));
    let bubble=exp(-48*pow(sqrt(d)-.23,2))*(.55+.45*cos(4.2*chart.x));
    return saturate(shear*(.12+.65*raft+.26*bubble));
}
