//@import "../../stdlib/physics/granular_bearing.wgsl" as bed
//@import "../../stdlib/physics/boring.wgsl" as bit
// nose/back = centre y, vertical speed, residual indentation, support N/m
// bore = length cleared, total swept m³, m³ to the banks, work in MJ.
// geometry = head offset behind the exit, departure angle, arch height,
// and cumulative volume retained in the gullet and below ground.
struct Reaction { nose:vec4f, back:vec4f, bore:vec4f, geometry:vec4f }
@group(1) @binding(0) var<storage,read_write> BoreLog:array<Reaction>;
@group(1) @binding(1) var<storage,read> Rigging:array<vec4f>;
const half_chord=15.75;
const radius=7.5;
const mass=136000.;
fn arch_length(h:f32)->f32 {
    let angle=4.*atan(h/half_chord);
    return .5*angle*(h+half_chord*half_chord/h);
}
// Lower bound on the crest imposed by the length still above ground.
// Fixed portals, no stretch. A metre of bore can consume at most a metre
// of arch. The balance must come through the first portal from below.
fn supported_height(available:f32,top:f32)->f32 {
    var lo=.025;
    var hi=top;
    for(var j=0u;j<17u;j++){
        let h=.5*(lo+hi);
        if arch_length(h)<available {lo=h;}else{hi=h;}
    }
    return hi;
}
fn log_frame(nose:vec4f,back:vec4f,path:vec4f,reach:f32,tilt:f32)->Reaction {
    let h=back.x/cos(tilt);
    let theta=2.*atan(h/half_chord)-1.570796327;
    let setback=reach+nose.x-radius-path.x;
    return Reaction(nose,back,path,vec4f(setback,theta,h,path.y-path.z));
}
@compute @workgroup_size(1) fn solve(){
    let controls=Rigging[0];
    let jaw=Rigging[1];
    let route=Rigging[2];
    let packing=controls.y;
    let tilt=.051+jaw.w;
    let height=route.z*cos(tilt)/cos(.051);
    let reach=min(10.98,1.72+.47*jaw.y*(1.+jaw.z));
    let soil=mix(vec4f(1500,0,.35,0),vec4f(1950,1,.65,80000),packing);
    let response=mix(vec4f(1.5e6,.53,1.5,0),vec4f(2.5e7,.72,2,0),packing);
    let cutting=vec4f(soil.x,9.81,mix(48000.,240000.,packing),.81+1.75*packing);
    let expense=vec4f(.25,.12,1.13,.38);
    let driven=jaw.x>2.5 && jaw.x<4.5 && controls.w<.5;
    var nose=vec4f(radius+11.-reach,-12.,0,0);
    var back=vec4f(height,0,0,0);
    var path=vec4f(0);
    var contact=0.;
    var loose=0.;
    for(var i=0u;i<=312u;i++){
        let t=f32(i)/24.;
        if !driven || t<=6.56 {
            let incoming=vec4f(radius+11.-reach+12.*(6.56-t),-12.,0,0);
            BoreLog[i]=log_frame(incoming,back,path,reach,tilt);
            continue;
        }
        // Five mechanical substeps per recorded pose. The first interval
        // is clipped to the actual end of the guided swing, at 6.56 s.
        let dt=min(1./120.,(t-6.56)/5.);
        for(var j=0u;j<5u;j++){
            nose=bed::cylinder_support(nose,radius,mass,0.,soil,response,0.,9.81,dt);
            if nose.w>0. {contact+=dt;}
            let engage=smoothstep(.22,.86,contact);
            let bite=.87+.13*sin(12.4*contact);
            let tool=vec4f(radius,10.4*engage*bite,.94,.71);
            let cut=bit::bore_step(path.x,dt,controls.x*1.e6*engage*bite,0.,tool,cutting,expense);
            loose+=cut.z;
            // At depth the cork of sand can no longer reach the daylight.
            // The share still reaching the rim falls as the passage lengthens.
            let capacity=1.47*radius*radius*radius;
            let rim=capacity*loose/(capacity+loose);
            path=vec4f(path.xy+cut.xy,rim,path.w+cut.w*1.e-6);
            let free=bed::cylinder_support(back,radius,mass,0.,soil,response,0.,9.81,dt);
            let h=supported_height(route.y-controls.z*path.x,height/cos(tilt))*cos(tilt);
            if free.x<h {
                // Project the contact velocity too. Resetting it to zero
                // each step would make the falling arch creep at g*dt.
                back=vec4f(h,(h-back.x)/dt,back.z,0.);
            }else{ back=free; }
        }
        BoreLog[i]=log_frame(nose,back,path,reach,tilt);
    }
}
