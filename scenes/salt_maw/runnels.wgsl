{{NOISE}}
{{RUNOFF}}
{{SEED}}
@group(1) @binding(0) var<storage,read_write> Runnels:array<u32>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> RunoffSurface:array<vec4f>;

const WIDTH=50.2654824574;
fn drainage_force(position:vec2f,layer:u32,mu:f32)->vec2f {
    let q=vec2f(96.*fract(position.x/WIDTH),clamp((position.y+41.4)/.8,0.,63.));
    let corner=min(vec2u(q),vec2u(95u,62u));
    let d=q-vec2f(corner);
    let row=layer*6144u+96u*corner.y;
    let left=row+corner.x;
    let right=row+(corner.x+1u)%96u;
    let a=RunoffSurface[left].xyz;
    let b=RunoffSurface[right].xyz;
    let c=RunoffSurface[left+96u].xyz;
    let e=RunoffSurface[right+96u].xyz;
    let dx=mix(b-a,e-c,d.y)*(96./WIDTH);
    let dy=mix(c-a,e-b,d.x)*1.25;
    return sliding_gravity(dx,dy,mu);
}
@compute @workgroup_size(64) fn drain(@builtin(global_invocation_id) id:vec3u){
    let mobility={{COATING}}();
    if FlightStamp[9].x<.5 || FlightStamp[9].y<.5 || mobility.x*mobility.z<=0. {return;}
    let i=id.x+49152u;
    let rank=(i*5999u)%49152u;
    let u=(f32(rank)+.5)/49152.;
    let depart=1.+1.28*(.5-sin(asin(1.-2.*u)/3.));
    let s=attachment(i,depart);
    let start=max(depart,1.48-.027*s);
    let k=hash_u(i+91411u);
    let a=WIDTH*(f32(thread_id(i))+.5)/768.;
    // Clods have a finite width and irregular edges at pickup. Warp
    // the occupied area before advection, never the moving trajectory.
    let theta=a+.211*sin(5.*a+.19*s)+.134*sin(7.*a-.37*s)+.112*(rnd(k)-.5);
    var location=vec2f(8.*theta,s);
    var speed=vec2f(0.);
    let mu=mobility.w*(.44+.39*rnd(k+3u));
    let tau=.461+.162*rnd(k+5u);
    for(var j=0u;j<=144u;j++){
        let uv=vec2f(fract(location.x/WIDTH),(location.y+41.4)/50.4);
        Runnels[49152u*j+id.x]=pack2x16unorm(uv);
        let t=1.+f32(j)/24.;
        let dt=clamp((t+1./24.)-start,0.,1./24.);
        if j==144u || dt<=0. {continue;}
        let g=mobility.y*drainage_force(location,j,mu);
        let state=slide_step(location,speed,g,tau,dt);
        location=vec2f(state.x,clamp(state.y,-41.4,8.992));
        speed=vec2f(state.z,select(state.w,0.,location.y!=state.y));
    }
}
