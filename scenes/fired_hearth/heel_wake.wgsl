//@import "../salt_maw/turbulence.wgsl" as cloud
//@import "../salt_maw/aerosol.wgsl" as dust
//@import "../../stdlib/noise/value3.wgsl" as noise

// At z = 0 the bottom of the curling sheet crosses both hind prints.
// Transport the pulses along with the dust. Each foot leaves a broader,
// fainter trace as it gets farther from the contact.
fn grains(p:vec3f,air:vec4f,step:vec4f)->f32 {
    let height=.103+1.13*p.y+.106*p.z;
    if height<0. || p.z< -.32 || p.z>7.39 {return 0.;}
    let s=max(0.,p.z);
    let phase=step.y+.49-p.z/step.z-.045;
    let beat=cos(6.2831853*phase);
    let pulse=.77+.23*(2.*beat*beat-1.);
    let veil=cloud::fog(p,step.x,air,dust::WindTunnel[2].x,dust::WindTunnel[3])*pulse;
    let lean=select(-1.,1.,p.x>=0.);
    let land=.5+.5*lean*beat;
    let width=.40+.205*s;
    let u=vec2f((abs(p.x)-1.)/width,height/(.64+.23*s));
    let base=1.-smoothstep(.06,4.84,dot(u,u));
    var sand=0.;
    if base>0. {
        let parcel=p-vec3f(0,0,1.4*step.x);
        let a=noise::grain3(parcel*2.12);
        let b=noise::grain3(parcel*5.44+vec3f(1.17*a));
        let grit=smoothstep(.23,1.11,a+.61*b);
        sand=base*(.39+land*land)*(.071+.625*grit)/(.84+.29*s);
    }
    let edge=smoothstep(-.32,.18,p.z)*(1.-smoothstep(5.84,7.39,p.z));
    // Keep the contact in the existing low dust pass. Transfer to
    // the suspended sheet over the first stride, after the heel lifts.
    let thrown=smoothstep(.113,.81,p.z/step.z);
    return thrown*(veil+sand*edge)*smoothstep(0.,.11,height);
}

// One lane per chord, starting at the sunward side. All the opacity
// comes from suspended grains. The interior admits transmitted light.
@compute @workgroup_size(64) fn crosswind(@builtin(global_invocation_id) id:vec3u) {
    let air=dust::WindTunnel[0];
    if air.y<=0. {return;}
    let step=dust::WindTunnel[1];
    let j=id.x;
    let y=(f32(j%160u)-79.5)/16.;
    let z=(f32(j/160u)-7.5)/16.;
    var tau=0.;
    for(var x=0u;x<160u;x++) {
        let p=vec3f((f32(x)-79.5)/16.,y,z);
        let d=grains(p,air,step);
        let extinct=d*.116;
        let light=exp(-tau-.5*extinct);
        let i=dust::offset+160u*j+x;
        dust::HazeField[i]=vec2u(dust::encode(vec2f(d,d*light)),0u);
        tau+=extinct;
    }
}
