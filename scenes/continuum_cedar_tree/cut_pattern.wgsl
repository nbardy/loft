// Wrap the tear identity with the cylindrical chart. Vertical keys keep
// their own history even where the two tear families meet.
fn cut_event(key: vec2i,count: i32,seed: u32) -> u32 {
    let lane = ((key.x%count)+count)%count;
    return hash_u(hash_u(bitcast<u32>(lane)^seed)^bitcast<u32>(key.y));
}

fn tear_lane(u: f32,v: f32,period: f32,seed: u32,splinter: bool) -> f32 {
    let count = i32(floor(period/select(.154,.132,splinter)));
    let pitch = period/f32(count);
    let lane = i32(floor(u/pitch+.5));
    let stagger = unpack4x8unorm(cut_event(vec2i(lane,0),count,seed)).x;
    let row = v/.62+stagger;
    let near = floor(row+.5);
    let second = near+select(-1.,1.,row>=near);
    var cut = 0.;
    for (var i=0u;i<2u;i++) {
        let key = select(near,second,i==1u);
        let r = unpack4x8unorm(cut_event(vec2i(lane,i32(key)),count,seed^0x9d087edeu));
        let y = .62*(row-key)-.17*(r.x-.5);
        let half_len = mix(.135,.46,r.y)*select(1.,.76,splinter);
        let tip = select(.28,.17,splinter)*(half_len-abs(y));
        if tip<=0. { continue; }
        let phase = TURN*r.z;
        // The centre leans independently on each plate. The small edge
        // nick runs along the blade and dies with the parent tear.
        let center = .032*(r.z-.5)+.032*(r.w-.5)*y
            +.008*sin(24.*y+phase)+.0025*sin(71.*y-phase);
        let x = u-f32(lane)*pitch-center;
        let left = select(.013+.011*r.x,.005+.009*r.x,splinter);
        let right = select(.021+.010*r.y,.009+.008*r.y,splinter);
        let lip = min(1.94*(x+left),1.52*(right-x));
        let peak = select(.012+.028*r.w,.005+.019*r.w,splinter);
        let flake = min(.010,.38*tip+.0015*sin(39.*y+phase))
            -1.2*abs(x+left+.006-.003*sin(31.*y+phase));
        cut = max(cut,max(min(tip,min(lip,peak)),flake));
    }
    // Supports stay within a transverse cell. An unvisited row has
    // |y| >= .535 m and cannot contribute at a row-selection boundary.
    return cut;
}

fn cedar_cut_pattern(uv: vec2f,period: f32,seed: u32) -> f32 {
    let v = uv.y;
    let phase = TURN*f32(seed&255u)/256.;
    // A slower contortion is shared by the growing rind. The oppositely
    // drifting families then meet, fork and peter out in that same rind.
    let bend = .063*sin(3.6*v+phase)+.024*sin(8.4*v-phase);
    let tear = .058*sin(5.8*v-.7*phase)+.011*sin(15.2*v+phase);
    let split = .083*sin(4.9*v+.46*phase)+.014*sin(12.1*v-phase);
    return max(tear_lane(uv.x+bend+tear,v,period,seed,false),
               tear_lane(uv.x+bend-split+.064,v,period,seed^0xb5297a4du,true));
}
