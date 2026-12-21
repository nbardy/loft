{{ROUND_INFO}}
// Each pass begins with the *same* first shower. Only the last
// predicted surface crosses over to the next contact computation.
@group(1) @binding(0) var<storage,read_write> Scour:array<vec2u>;
@group(1) @binding(1) var<storage,read_write> FirstFall:array<u32>;
@group(1) @binding(2) var<storage,read_write> LandingGrid:array<u32>;
@group(1) @binding(4) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(3) var<storage,read_write> SandPatch:array<vec2f>;
@compute @workgroup_size(128) fn survey(@builtin(global_invocation_id) id:vec3u) {
    if !update_bank() {return;}
    let i=id.x;
    if i>=961849u {return;}
    if step_u.iter==0u {FirstFall[i]=LandingGrid[i];}
    else {LandingGrid[i]=FirstFall[i];}
    if i>=961536u {return;}
    // Near the rolled lip, withdrawing the full next estimate makes
    // contact alternate by a quarter second. Dampen only the predictor.
    // The next repose solve reconstructs the visible height from zero.
    if step_u.iter>=2u {
        SandPatch[i].x=.5*(bitcast<f32>(Scour[i].x)+SandPatch[i].x);
    }
    let h=select(0.,SandPatch[i].x,FlightStamp[23].x>0.);
    Scour[i]=vec2u(bitcast<u32>(h),0u);
}
