@group(1) @binding(0) var<storage,read_write> FlightStamp:array<vec4f>;
@group(1) @binding(1) var<storage,read> Rigging:array<vec4f>;
@compute @workgroup_size(1) fn mark(){
    // Take 5 supplies its own motion-driven opening and receiving bed.
    let playing=select(0.,1.,{{STAGE}}().x>.5 && {{STAGE}}().x<=4.5);
    let values=array({{DOMAIN}}(),{{WEATHER}}(),{{REST}}(),{{RIG}}(),
        {{VALVES}}(),{{FORM}}(),{{CHARACTER}}(),{{PROFILES}}(),{{FLIGHT}}());
    let inside=select(0.,1.,{{INTAKE}}().x>0.);
    let marks=vec2f({{DENTITION}}().z,{{MIXING}}());
    let powder=select(0.,1.,{{POWDER}}().x>0.);
    // Only the grains attached to the skin launch from planted positions.
    let stop=select(0.,{{SOFTNESS}}(),{{CAPTURE}}().y>0.);
    let cover={{DUST_CONTROLS}}().z;
    let litres={{PARCEL_SIZE}}();
    let quantum=select(0.,max(1.,round(litres*4.096)),litres>0.);
    let budget=vec4f(cover,quantum,{{MOVING_CUT}}(),{{LIFT_DEPTH}}());
    // A new crest changes sand capture even at a fixed spine and pose.
    // Keep optical edits out of this expensive dependency.
    let topography={{SHELL_WEAR}}().y;
    let armour={{SCUTES}}();
    var same=FlightStamp[46].y==armour && FlightStamp[46].x==topography && all(FlightStamp[45]==budget) && FlightStamp[9].y==playing && all(FlightStamp[9].zw==marks) && all(FlightStamp[10]=={{STRUCTURE}}())
        && all(FlightStamp[11]=={{DIVE}}()) && all(FlightStamp[12]==vec4f({{PUSH}}(),{{WEAR}}(),{{DENTITION}}().x,{{CONTACT}}()))
        && all(FlightStamp[13]=={{CONTOUR}}()) && all(FlightStamp[14]=={{FLEX}}())
        && all(FlightStamp[15]=={{HOOD}}()) && all(FlightStamp[16]=={{REPLACEMENT}}())
        && all(FlightStamp[17]=={{BODY}}()) && all(FlightStamp[18]==vec4f({{BANDS}}(),{{SEPARATION}}()))
        && all(FlightStamp[19]==vec4f({{SHEET}}().xyz,inside)) && all(FlightStamp[20]=={{COATING}}()) && all(FlightStamp[21]=={{STANCE}}())
        && all(FlightStamp[22]=={{CAPTURE}}()) && all(FlightStamp[23]=={{PUNCTURE}}())
        && all(FlightStamp[24]=={{ROLL}}()) && all(FlightStamp[25]=={{PUMP}}())
        && all(FlightStamp[26]=={{PROPORTIONS}}()) && all(FlightStamp[27]=={{SURGE}}())
        && all(FlightStamp[28]=={{REBOUND}}()) && all(FlightStamp[29]==vec4f(powder,stop,{{HOOK}}()))
        && all(FlightStamp[30]=={{STROKE}}()) && all(FlightStamp[31]=={{ARCH_SUPPORT}}())
        && all(FlightStamp[32]=={{SPAN}}()) && all(FlightStamp[33]==Rigging[0])
        && all(FlightStamp[34]==Rigging[3]) && all(FlightStamp[35]=={{BRACING}}())
        && all(FlightStamp[36]==Rigging[4]) && all(FlightStamp[37]==Rigging[5]) && all(FlightStamp[38]==Rigging[6])
        && all(FlightStamp[39]==Rigging[7]) && all(FlightStamp[40]==Rigging[8]) && all(FlightStamp[41]==Rigging[9])
        && all(FlightStamp[44]=={{LAUNCH_CONTROLS}}()) && all(FlightStamp[43]==Rigging[10]) && all(FlightStamp[42]=={{SPILL}}());
    for(var i=0u;i<9u;i++){
        same=same && all(FlightStamp[i]==values[i]);
        FlightStamp[i]=values[i];
    }
    // The receipt is camera independent. A stationary exposure has no
    // launch field and selects the paired analytical forecast instead.
    FlightStamp[9]=vec4f(select(1.,0.,same),playing,marks);
    FlightStamp[10]={{STRUCTURE}}();
    FlightStamp[11]={{DIVE}}();
    FlightStamp[12]=vec4f({{PUSH}}(),{{WEAR}}(),{{DENTITION}}().x,{{CONTACT}}());
    FlightStamp[13]={{CONTOUR}}();
    FlightStamp[14]={{FLEX}}();
    FlightStamp[15]={{HOOD}}();
    FlightStamp[16]={{REPLACEMENT}}();
    FlightStamp[17]={{BODY}}();
    FlightStamp[18]=vec4f({{BANDS}}(),{{SEPARATION}}());
    // Optical separation between powder and coarse grains has no
    // influence on speed or the receiving grid.
    FlightStamp[19]=vec4f({{SHEET}}().xyz,inside);
    FlightStamp[20]={{COATING}}();
    FlightStamp[21]={{STANCE}}();
    FlightStamp[22]={{CAPTURE}}();
    FlightStamp[23]={{PUNCTURE}}();
    FlightStamp[24]={{ROLL}}();
    FlightStamp[25]={{PUMP}}();
    FlightStamp[26]={{PROPORTIONS}}();
    FlightStamp[27]={{SURGE}}();
    FlightStamp[28]={{REBOUND}}();
    FlightStamp[29]=vec4f(powder,stop,{{HOOK}}());
    FlightStamp[30]={{STROKE}}();
    FlightStamp[31]={{ARCH_SUPPORT}}();
    FlightStamp[32]={{SPAN}}();
    FlightStamp[33]=Rigging[0];
    FlightStamp[34]=Rigging[3];
    FlightStamp[35]={{BRACING}}();
    FlightStamp[36]=Rigging[4];
    FlightStamp[37]=Rigging[5];
    FlightStamp[38]=Rigging[6];
    FlightStamp[39]=Rigging[7];
    FlightStamp[40]=Rigging[8];
    FlightStamp[41]=Rigging[9];
    FlightStamp[43]=Rigging[10];
    FlightStamp[42]={{SPILL}}();
    FlightStamp[44]={{LAUNCH_CONTROLS}}();
    FlightStamp[45]=budget;
    FlightStamp[46]=vec4f(topography,armour,0.,0.);
}
