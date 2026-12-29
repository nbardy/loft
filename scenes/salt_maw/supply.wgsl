// One metre in the coarse cloud need not be one metre in the fine grid.
// Keep the metric transform with the optical field for the camera pass.
@group(1) @binding(0) var<storage,read_write> AirFrame:array<vec4f>;
@group(1) @binding(1) var<storage,read_write> HazeField:array<vec2u>;
@group(1) @binding(2) var<storage,read> DustDensity:array<u32>;
struct CloudStation { origin:vec4f,axis:vec4f,across:vec4f }
@group(1) @binding(3) var<storage,read> BurrowSpine:array<CloudStation>;
struct LeapState { curve:vec4f,socket:vec4f,cut:vec4f,load:vec4f,beat:vec4f,bearing:vec4f,impact:vec4f,sleeve:vec4f }
@group(1) @binding(4) var<storage,read> Crossing:array<LeapState>;
{{NOISE}}
{{DEPOSIT}}
{{SCARP}}
@group(1) @binding(5) var<storage,read> Aperture:array<vec4f>;
fn plume()->vec4f {return {{PLUME}}();}
fn outer_cloud()->vec4f {return {{OUTER}}(frame.eye.w);}
{{GRID}}
@compute @workgroup_size(1) fn supply(){
    let stage={{STAGE}}();
    let breach=stage.x>4.5;
    let t=clamp(frame.eye.w,0.,select(13.,26.,breach));
    let second=!breach && stage.x>2.5 && t>6.60;
    let layer=select(0u,1u,second);
    let moving=stage.x>.5 && stage.y>0. && stage.z>0. && t>=1. && (t<6.68 || second || breach);
    let source=DustDensity[2u*CLOUD_CELLS+layer];
    let flow={{FLOW}}();
    let layers={{SHEETS}}();
    let gains=select(vec2f(0.),layers.xy,stage.x>5.5);
    let enabled=moving && (source>0u || max(gains.x,gains.y)>0.) && flow.x>=.5 && flow.y>0.;
    let weather={{WEATHER}}();
    let age=max(0.,t-select(1.26,7.05,second));
    let time=max(0.,t-select(1.52,7.21,second));
    let drift=weather.xy*wind_time(time);
    let vent=select(vec2f(0),BITE,second);
    let centre=vent+drift;
    let dx=.3275+.299*smoothstep(.68,3.89,age);
    var box=vec4f(centre.x,-3.5,centre.y,select(0.,dx,enabled));
    if breach {
        // Follow both openings through the crossover. Keep particles
        // in the same coarse voxel field throughout the exposure.
        let leave=smoothstep(5.4,8.3,t);
        box=vec4f(mix(-14.,17.,leave),-3.5,0.,select(0.,.746,enabled));
        if stage.x>5.5 {box=vec4f(17.,-3.5,0.,select(0.,1.11,enabled));}
    }
    let lighting={{DUST_KEY}}();
    let detail=select(vec2f(0.),layers.zw,stage.x>6.5 && lighting>0.);
    AirFrame[10]=vec4f(lighting,{{ROOF}}(),detail);
    // Match the projected integral of shutter_weight in grains.wgsl.
    // The camera applies stage.z once after summing extinction.
    let area={{CLOUDS}}().y*stage.w*plume().y/1.34;
    AirFrame[11]=vec4f(stage.z,{{VEIL}}(),area,{{DRIFT_AMOUNT}}());
    AirFrame[13]={{DUST_CONTROLS}}();
    AirFrame[17]={{CONTACT_SILT}}();
    AirFrame[14]=vec4f(0.);
    AirFrame[15]=vec4f(0.);
    AirFrame[16]=vec4f(0.);
    if AirFrame[13].z>0. {
        let at=min(311u,u32(t*12.));
        let lip=mix(Aperture[2u*at],Aperture[2u*at+2u],t*12.-f32(at));
        let ground=face_level(lip.xz,{{CLIFF}}().x,sand_base(lip.xz));
        // The launch crest should not fire merely because a timer crossed
        // zero. Early pressure can lift grit while the rim is still buried.
        let height=lip.y-ground;
        // The descending head at the receiving bank cannot extinguish
        // the original vent, once the head has fully passed its centre.
        let open=max(smoothstep(-.35,9.15,height),smoothstep(6.,16.,lip.x-Crossing[0].beat.z));
        AirFrame[14]=vec4f(lip.xy,open,height);
        let motion=mix(Aperture[2u*at+1u],Aperture[2u*at+3u],t*12.-f32(at));
        AirFrame[15]=lip;
        AirFrame[16]=vec4f(normalize(motion.xyz),motion.w);
    }
    AirFrame[12]=vec4f(t*vec3f(weather.x+1.65,5.7,weather.y),{{FOLD_WIND}}().x);
    if lighting>0. && stage.x>6.5 && box.w>0. {
        // Focus the same voxel budget on the opening, then expand to
        // contain both banks. Contract again after the tail clears.
        let open=smoothstep(3.3,6.15,t);
        let close=smoothstep(10.3,13.6,t);
        box=vec4f(mix(-20.,17.,open)+37.*close, -3.5,0.,
            .53+.55*open-.49*close);
    }
    AirFrame[0]=flow*vec4f(1.,{{CLOUDS}}().x,1.,1.);
    AirFrame[1]=cloud_box(layer);
    AirFrame[2]=box;
    AirFrame[3]=vec4f(age,weather.z,f32(layer),{{FRAY}}());
    AirFrame[4]={{CURRENT}}();
    let helix={{HELIX}}();
    let blend=select(0.,{{SWIRL}}(),breach);
    AirFrame[5]=vec4f(blend,helix.y,round(helix.z),{{THREAD_SHAPE}}().w);
    if breach {
        let k=min(311u,u32(t*12.));
        let before=100795u+k;
        let after=before+1u;
        let velocity=12.*vec2f(BurrowSpine[after].origin.w-BurrowSpine[before].origin.w,
            BurrowSpine[321u*(k+2u)+256u].across.w-BurrowSpine[321u*(k+1u)+256u].across.w);
        AirFrame[6]=vec4f(velocity,0.,0.);
    }else{
        AirFrame[6]=vec4f(0.);
    }
    AirFrame[7]=vec4f(gains,weather.xy);
    // Suspended sand uses the vent clocks even with both art-directed
    // cloud gains at zero. A seek must not inherit the last shot's age.
    if max(gains.x,gains.y)>0. || detail.x>.5 || AirFrame[13].z>0. {
        let flight=Crossing[0];
        let pose=BurrowSpine[100794];
        let speed=max(.01,AirFrame[6].x);
        let tail=pose.origin.w-pose.origin.x;
        // Retain each portal for the passage of the entire trunk. Start
        // at the leading lip and shut off only after the trailing plates.
        AirFrame[8]=vec4f(flight.beat.zw,(pose.origin.w+12.+.48*{{ROOF}}())/speed,tail/speed);
        AirFrame[9]=vec4f(flight.impact.x,.35,t-flight.beat.x,(tail-flight.curve.w)/speed);
    }
    // Zero pitch is explicit. The volume may still hold last frame's
    // samples after a seek to an empty instant or a stopped impact.
    HazeField[4259841]=bitcast<vec2u>(box.xy);
    HazeField[4259842]=bitcast<vec2u>(box.zw);
}
