// The cloud deck, terminator and path of reflected sunlight live in
// planet coordinates. The sun above the bridge is also the ocean light.
const earthAxis=vec3f(.302521,-.946770,-.109664);
const earthRadius=.929;
fn weather(n:vec3f,footprint:f32)->vec2f {
    // Slant-view footprint cuts the unresolved octaves at the horizon.
    // Anchor everything in a common wind field before adding the small cells.
    let wind=vec3f(n.x-.33*n.z,n.y*.72,n.z+.27*n.x);
    let a=grain3(wind*12.);
    let b=grain3(wind*38.+vec3f(a,.41,-a));
    let f=wind*104.+vec3f(a-b,b-.7,a*.52)*4.2;
    let q=f+vec3f(grain3(f*.68),grain3(f*.53+1.43),grain3(f*.61+6.2))*1.03;
    var t=q;
    var cover=0.;
    var density=.352;
    var freq=104.;
    for(var i=0;i<7;i++){
        let band=1.-smoothstep(.31,1.13,footprint*freq);
        if band<=.001 {break;}
        let h=grain3(t)-.5;
        cover+=h*density*band;
        t=vec3f(-.8*t.z+.6*t.x,.8*t.x+.6*t.z,t.y)*2.124+vec3f(h*.17,.06,-.11);
        density*=.875;
        freq*=2.124;
    }
    let fronts=.185*(a-.47)+.22*(b-.45);
    let cumulus=smoothstep(-.051,.242,cover+fronts);
    let streak=vec3f(wind.x*.57,wind.y*2.1,wind.z*1.4)*613.+5.*b;
    let high=grain3(streak)*.52+.48*grain3(streak*2.4);
    return vec2f(cumulus,.47*high*high*smoothstep(.41,.72,b));
}
fn ground(rd:vec3f,uv:vec2f)->vec3f {
    let axis=normalize(earthAxis);
    let ray=skySphere(rd,axis,earthRadius,.0007);
    let dist=dot(rd,axis)-sqrt(1.-earthRadius*earthRadius);
    let sun=sunRay();
    var night=vec3f(0.);
    if ray.w<1. {night=nightSky(rd);}
    let skyTint=vec3f(.063,.248,.593);
    let rim=exp(-abs(dist)*327.);
    let halo=exp(-abs(dist)*71.);
    let day=saturate(dot(ray.xyz,sun)*1.13+.156);
    let air=(.23+.77*day)*(skyTint*(.34*halo+1.04*rim)+vec3f(.52,.53,.47)*pow(rim,2.8));
    if ray.w<.001 {return night+air;}
    let n=ray.xyz;
    let nv=saturate(dot(n,-rd));
    let fp=pixelAngle()*.15/(.13+nv);
    let cloud=weather(n,fp);
    let projected=sun-n*dot(n,sun);
    let shade=weather(n+.0011*projected,fp*1.14).x;
    let alignment=saturate(dot(reflect(rd,n),sun));
    let shine=.32*pow(alignment,31.)+2.47*pow(alignment,247.);
    let glitter=grain3(n*2241.)-.5;
    let sea=vec3f(.009,.042,.084)*(.53+.47*grain3(n*43.))+vec3f(1.13,.705,.312)*shine*(1.+glitter);
    let cirrus=vec3f(.346,.427,.539)*cloud.y;
    let side=saturate(.43+1.46*(cloud.x-shade)+.294*(cloud.x-.5)+glitter*.24);
    let lit=mix(vec3f(.053,.091,.172),vec3f(.78,.79,.786),side);
    let sunset=vec3f(.989,.521,.196)*(.14+.78*pow(alignment,17.));
    let groundCol=mix(sea*(1.-.68*shade),lit,cloud.x)+cirrus;
    let haze=exp(-6.3*nv);
    let body=mix(groundCol,vec3f(.311,.463,.717)+sunset,.012+.94*haze)*(.076+.675*day)+sunset*shine*.021;
    return mix(night,body,ray.w)+air;
}
fn fieldLight(n:vec3f,r:vec3f,rough:f32)->FieldLight {
    let axis=normalize(earthAxis);
    let blue=vec3f(.267,.423,.659);
    let irrad=mix(vec3f(.036,.044,.069),blue,.67*sq(.5+.5*dot(axis,n)));
    let reflected=diskLight(r,axis,earthRadius,rough,blue,vec3f(.014,.021,.039));
    let rim=exp(-sq((dot(r,axis)-.374)/(.019+rough*rough*.75)));
    let sky=reflected+vec3f(.256,.52,.879)*rim*(1.-rough);
    return FieldLight(vec3f(3.69,3.057,2.283),.081,vec3f(.77,.49,-.91),vec3f(.84,1.02,1.52),irrad,sky);
}
fn localRadiance(p:vec3f,v:vec3f,c:Coat,id:f32,l:vec3f,vis:f32,ao:f32)->vec3f {
    // Soft warm return from the radiator cage on the adjacent mechanical band.
    let toTail=vec3f(0,0,-1.69)-p;
    let heat=exp(-6.3*length(toTail))*saturate(dot(c.n,normalize(toTail))+.42);
    return vec3f(2.74,.821,.13)*heat*ao;
}

// Standalone stills are self-contained and have no host-supplied bank.
fn rolledLayer(c:Coat,p:vec3f,ng:vec3f,fp:f32,detail:f32,alloy:bool,paint:bool,polish:f32,arm:bool,az:f32)->Coat {
    return planished(c,p,fp,detail);
}
