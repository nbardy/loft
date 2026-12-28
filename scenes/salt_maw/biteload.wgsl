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

// Keep the frame's cache key intact. Skip the second sand solve if
// either jaw relief or coupling is off, including all earlier actions.
@compute @workgroup_size(46) fn select_stroke(@builtin(local_invocation_index) i:u32){
    var mark=FlightStamp[i];
    if i==9u && cycle::step_u.iter>0u && any(FlightStamp[43].zw<=vec2f(0.)) {mark.x=0.;}
    BiteStamp[i]=mark;
}

// One 12 Hz row per pose. Static overburden and signed loose displacement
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
    let prior=f32(max(tick,1u)-1u)/12.;
    let shift=loose::cover_sample(site,prior).x;
    let controls=FlightStamp[43];
    var opening=stroke.z;
    if controls.z>0. && controls.w>0. && shift!=0. {
        let release=controls.z*(1.-smoothstep(0.,controls.y,roof+controls.w*shift));
        opening=face::gape(stroke.x,state.curve.w,release);
        Crossing[tick].socket.z=opening;
    }
    BiteLoad[tick]=vec4f(roof,shift,stroke.z,opening);
}
