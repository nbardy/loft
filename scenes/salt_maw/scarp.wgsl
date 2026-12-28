// Metres. Smooth minimum of windward and lee ramps, with a rounded toe.
// The planform curves away on both sides so the break is a real ridge
// in oblique, shadow and overhead views. The tunnel centre is z = 0.
fn slip_face(p:vec2f,height:f32)->f32 {
    let flank=sqrt(100.+p.y*p.y)-10.;
    // Keep the datum and the full width of the bore untouched. The two
    // arms pull ahead of the saddle, then run out into shallow skirts.
    // This function also sets the ballistic landing and repose surfaces.
    let z=p.y;
    let wing=smoothstep(11.,49.,abs(z));
    let horn=wing*(5.6+2.4*sin(.083*z-.7)+.79*cos(.241*z));
    let ridge=p.x+32.+.184*flank-horn;
    let h=height-.184*flank-.31*horn;
    let back=h+.27*ridge;
    let scour=wing*(.73*sin(.196*z-.049*p.x)+.26*sin(.396*z+.064*p.x));
    let apron=wing*smoothstep(-28.,22.,p.x)*(3.48+1.3*sin(.108*z));
    let front=h-.615*ridge+scour+apron;
    let y=.5*(back+front-length(vec2f(front-back,2.)));
    return .35+.5*(y+length(vec2f(y,1.)));
}
fn face_level(p:vec2f,height:f32,base:f32)->f32 {
    let margin=smoothstep(31.,89.,abs(p.y));
    return slip_face(p,height)+mix(.16,1.,margin)*base;
}

// The receiver is the lee face. Its first downward intersection gives
// the axis datum. Actual skin contact is measured before this point.
fn receiver(x0:f32,y0:f32,h:f32,b:f32,k:f32)->f32 {
    var lo=1.;
    var hi=112.;
    for(var j=0u;j<21u;j++){
        let x=.5*(lo+hi);
        if y0+x*(b-.5*k*x)>slip_face(vec2f(x0+x,0.),h) {lo=x;}else{hi=x;}
    }
    return .5*(lo+hi);
}
fn coast(starts:f32,clutch:vec4f,rpm:f32)->f32 {
    // A brake or reverse at contact cannot change the previous shot.
    return select(1.,-1.,starts<0.)*.104719755*min(rpm,clutch.y);
}
fn gape(s:f32,extent:f32,release:f32)->f32 {
    let free=smoothstep(-8.,13.,s);
    return (free+release*(1.-free))*(1.-smoothstep(17.,max(19.,extent-14.5),s));
}
fn feel_time(tick:u32)->f32{return 3.25+f32(tick)/24.;}

// For a multi-start screw the signed advance per turn is starts*pitch.
// Evaluate from unwrapped distance so an arbitrary seek has the same phase.
fn thread_roll(shell:vec4f,delta_m:f32)->f32 {
    let lead=round(shell.z)*shell.y;
    if abs(lead)<.0001 || shell.x<=0. {return 0.;}
    return 6.28318530718*delta_m/lead;
}
