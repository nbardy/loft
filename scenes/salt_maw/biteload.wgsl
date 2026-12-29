//@import "../../stdlib/motion/parabolic_path.wgsl" as path
//@import "scarp.wgsl" as face
//@import "breach_sample.wgsl" as loose
//@import "round_info.wgsl" as cycle
struct LeapState { curve:vec4f,socket:vec4f,cut:vec4f,load:vec4f,beat:vec4f,bearing:vec4f,impact:vec4f,sleeve:vec4f }
@group(1) @binding(0) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(1) var<storage,read> Breach:array<vec4f>;
@group(1) @binding(2) var<storage,read_write> Crossing:array<LeapState>;
@group(1) @binding(3) var<storage,read_write> BiteLoad:array<vec4f>;
@group(1) @binding(4) var<storage,read_write> BiteStamp:array<vec4f>;
@group(1) @binding(5) var<storage,read> Roof:array<vec4f>;

// Integrate the *change* in normal stress through the same spreading
// cone as load_rim. Outside the patch the bed is undisturbed. A falling
// cap carries weight but transmits none to the floor until it lands.
fn load_change(site:vec2f,roof:f32,tick:u32)->f32 {
    let prior=max(tick,1u)-1u;
    if FlightStamp[45].w<=0. {return loose::cover_sample(site,f32(prior)/12.).x;}
    if roof<=0. || prior==0u {return 0.;}
    let h2=1.44+.691375*roof*roof;
    let scale=.72*.72*.4774648293*h2*sqrt(h2);
    let base=6144u*min(prior,72u);
    var sum=0.;
    for(var i=0u;i<3072u;i++){
        let change=Breach[base+i].x;
        let slab=Roof[base+i];
        if change==0. && slab.y<=0. {continue;}
        let carried=select(0.,max(0.,4.2+change-slab.x),slab.y>0.);
        let p=vec2f(-27.,0.)+.72*(vec2f(f32(i%64u),f32(i/64u))-vec2f(31.5,23.5));
        let d=site-p;
        let r2=h2+dot(d,d);
        let w=scale*inverseSqrt(r2)/(r2*r2);
        sum+=w*max(-roof,change-carried);
    }
    return max(-roof,sum);
}

// Keep the frame's cache key intact. Skip the second sand solve if
// either jaw relief or coupling is off, including all earlier actions.
@compute @workgroup_size(46) fn select_stroke(@builtin(local_invocation_index) i:u32){
    var mark=FlightStamp[i];
    if i==9u && cycle::step_u.iter>0u && any(FlightStamp[43].zw<=vec2f(0.)) {mark.x=0.;}
    BiteStamp[i]=mark;
}

// One 12 Hz row per pose. Static overburden and effective load change
// in metres, followed by the prescribed and corrected opening fractions.
@compute @workgroup_size(64) fn respond(@builtin(global_invocation_id) id:vec3u){
    let tick=id.x;
    if tick>=313u || cycle::step_u.iter!=0u || FlightStamp[9].x<.5 {return;}
    if FlightStamp[45].x<=0. {BiteLoad[tick]=vec4f(0.);return;}
    let state=Crossing[tick];
    let stroke=state.socket;
    let probe=stroke.x+.47*FlightStamp[4].y;
    if probe>=0. {BiteLoad[tick]=vec4f(0.,0.,stroke.z,stroke.z);return;}

    // Follow runout's folded tip, independent of how far the jaw opens.
    // The two cover steps ending at this pose interpolate toward it, so
    // only the preceding completed pose can supply the reaction.
    let tip=state.beat.zw+path::entry(probe,state.curve.x,.037,1.155).xy;
    let site=vec2f(tip.x,0.);
    let roof=face::slip_face(site,FlightStamp[39].x)-tip.y;
    let shift=load_change(site,roof,tick);
    let controls=FlightStamp[43];
    var opening=stroke.z;
    if controls.z>0. && controls.w>0. && shift!=0. {
        let release=controls.z*(1.-smoothstep(0.,controls.y,roof+controls.w*shift));
        opening=face::gape(stroke.x,state.curve.w,release);
        Crossing[tick].socket.z=opening;
    }
    BiteLoad[tick]=vec4f(roof,shift,stroke.z,opening);
}
