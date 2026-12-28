//@import "../../stdlib/motion/parabolic_path.wgsl" as path
//@import "scarp.wgsl" as dune
// Free continuation through the receiving face. Evaluate it in the
// same frame chart that will hold the constrained shot after contact.
struct Station { origin:vec4f, axis:vec4f, across:vec4f }
@group(1) @binding(0) var<storage,read_write> BurrowSpine:array<Station>;
@group(1) @binding(1) var<storage,read> Rigging:array<vec4f>;
@group(1) @binding(2) var<storage,read> FlightStamp:array<vec4f>;
@compute @workgroup_size(128) fn sample_free(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=41409u || Rigging[1].x<=4.5 || FlightStamp[9].x<.5 {return;}
    if i>=41088u {
        let q=.25*f32(i-41088u);
        BurrowSpine[321u+i]=Station(vec4f(q,0.,0.,q),vec4f(1.,0.,0.,0.),vec4f(0.,0.,1.,0.));
        if i==41088u {
            BurrowSpine[100923u]=Station(vec4f(64.,0.,0.,0.),vec4f(0.),vec4f(0.,0.,0.,.47*Rigging[1].y));
        }
        return;
    }
    let profile=Rigging[7];
    let vx=profile.y*cos(profile.z);
    let vy=profile.y*sin(profile.z);
    let b=vy/vx;
    let k=9.81/(vx*vx);
    let x0= -24.;
    let y0=dune::slip_face(vec2f(x0,0.),profile.x);
    let tick=i/321u;
    let t=dune::feel_time(tick);
    let elapsed=t-2.4;
    let locked=Rigging[1].x>5.5;
    let s=select(path::arc(vx*elapsed,b,k),profile.y*elapsed,locked);
    let q=.25*f32(i%321u);
    let omega=dune::coast(Rigging[4].z,Rigging[6],Rigging[9].x);
    var roll=profile.w+select(omega*(elapsed-vy/9.81),
        dune::thread_roll(Rigging[4],s-path::arc(b/k,b,k)),locked);
    if Rigging[1].x>6.5 {roll=profile.w;}
    let p=path::sample_arc(max(0.,s+q-64.),b,k);
    let up=vec3f(-p.w,p.z,0.);
    let side=sin(roll)*up+vec3f(0.,0.,cos(roll));
    let centre=vec3f(p.xy+vec2f(x0,y0),0.);
    BurrowSpine[321u+i]=Station(vec4f(centre,q),vec4f(p.zw,0.,0.),vec4f(side,roll));
    if i%321u==0u {
        let length_m=path::arc(dune::receiver(x0,y0,profile.x,b,k),b,k);
        // The contact probe starts in clear air. Even at minimum
        // launch speed the folded tip is already above the ridge.
        let breath=dune::gape(s,length_m,Rigging[10].z);
        let reach=Rigging[1].y*(.47+.53*breath);
        BurrowSpine[100795u+tick]=Station(vec4f(64.,breath,0.,s),
            vec4f(centre,0.),vec4f(0.,0.,0.,reach));
    }
}
