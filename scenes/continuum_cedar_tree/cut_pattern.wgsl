// Store the expensive finite supports once in the same metric coordinates
// consumed by the ray marcher. The hash is the wrapped bark-event identity.
fn cut_event(key: vec2i,count: i32,seed: u32) -> u32 {
    let lane = ((key.x%count)+count)%count;
    return hash_u(hash_u(bitcast<u32>(lane)^seed)^bitcast<u32>(key.y));
}

fn cut_lane(u: f32,v: f32,pitch: f32,count: i32,seed: u32,thin: bool) -> f32 {
    let lane = i32(floor(u/pitch+.5));
    let local = (u-f32(lane)*pitch)*(.128/pitch);
    let stagger = unpack4x8unorm(cut_event(vec2i(lane,0),count,seed)).x;
    let row = v/.67+stagger;
    let near = floor(row+.5);
    let second = near+select(-1.,1.,row>=near);
    var cut = 0.;
    for (var i=0u;i<2u;i++) {
        let key = select(near,second,i==1u);
        let r = unpack4x8unorm(cut_event(vec2i(lane,i32(key)),count,seed^0x9d087edeu));
        let y = .67*(row-key)-.061*(r.x-.5);
        let half_len = mix(.21,.55,r.y)*select(1.,.83,thin);
        let tip = .22*(half_len-abs(y));
        if tip<=0. { continue; }
        let t = y/half_len;
        // The curl ends inside its timber run. Finer chips roughen the long
        // cut wall without stamping a transverse pattern over every plate.
        let phi = TURN*r.z;
        let c = .021*(r.z-.5)+.015*(r.x-.5)*t+.006*sin(3.5*t+phi)
             +.0023*sin(61.*y+phi)+.0011*sin(173.*y-phi);
        let x = local-c;
        let lip = select(min(2.60*(x+.016+.006*r.y),1.90*(.024+.011*r.x-x)),
                         min(2.30*(x+.007+.004*r.y),1.65*(.009+.006*r.x-x)),thin);
        let peak = select(.012+.026*r.w,.007+.013*r.w,thin);
        cut = max(cut,min(tip,min(lip,peak)));
    }
    // Each event has zero support before its column edge. At a row change
    // a dropped run is at least .639 m away, outside its .55 m support.
    return cut;
}

fn cedar_cut_pattern(uv: vec2f,period: f32,seed: u32) -> f32 {
    let v = uv.y;
    let phase = TURN*f32(seed&255u)/256.;
    let shear = .017*sin(4.3*v+phase)+.009*sin(10.7*v-phase)+.004*sin(24.*v+.4*phase);
    let u = uv.x+shear;
    let count = i32(round(period/.146));
    let pitch = period/f32(count);
    let tall = cut_lane(u,v,pitch,count,seed,false);
    let fine = cut_lane(u+.46*pitch,v,pitch,count,seed^0xb5297a4du,true);
    return max(tall,fine);
}

