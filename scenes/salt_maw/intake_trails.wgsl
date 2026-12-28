// Positions on the inner roll, measured by mouth_section.wgsl. A strand
// passes freely down the middle or rides the sector which intercepted it.
struct Rim {
    tip:vec3f,
    ray:vec3f,
    axis:vec3f,
    radius:f32,
    offset:f32,
    mean_radius:f32,
}

fn rim_sector(angle:f32,t:f32)->Rim {
    let tick=u32(12.*t);
    let f=fract(12.*t);
    let k=2u*tick;
    let lip=mix(Aperture[k],Aperture[k+2u],f);
    let axis=normalize(mix(Aperture[k+1u].xyz,Aperture[k+3u].xyz,f));
    let base=626u+80u*tick;
    let a=base+u32(angle)%80u;
    let b=base+(u32(angle)+1u)%80u;
    let edge=mix(mix(Aperture[a].xy,Aperture[a+80u].xy,f),
                 mix(Aperture[b].xy,Aperture[b+80u].xy,f),fract(angle));
    // The measured section uses world Z and an XY perpendicular. Invert
    // that projection, including a lateral component of the spine axis.
    let theta=(angle-80.)*(6.28318530718/80.);
    let x=cos(theta);
    let z=sin(theta);
    let along=axis.xy/max(.00001,dot(axis.xy,axis.xy));
    let ray=vec3f(vec2f(-along.y,along.x)*x-along*(axis.z*z),z);
    let tip=lip.xyz+ray*edge.x+vec3f(along,0.)*edge.y;
    return Rim(tip,normalize(ray),axis,edge.x,edge.y,lip.w);
}

// x is signed radial miss, y is lead, z is the angular address and
// w is equivalent aperture radius. A positive lead is still in front.
fn rim_distance(p:vec3f,t:f32)->vec4f {
    let k=2u*u32(12.*t);
    let f=fract(12.*t);
    let q=p-mix(Aperture[k].xyz,Aperture[k+2u].xyz,f);
    let axis=normalize(mix(Aperture[k+1u].xyz,Aperture[k+3u].xyz,f));
    let section=vec2f(dot(q.xy,vec2f(-axis.y,axis.x)),q.z);
    let r=length(section);
    var angle=80.;
    if r>0. {angle+=atan2(section.y,section.x)*(80./6.28318530718);}
    let edge=rim_sector(angle,t);
    let lead=dot(q,axis)-edge.offset*smoothstep(0.,max(.1,edge.radius),r);
    return vec4f(r-edge.radius,lead,angle,edge.mean_radius);
}

fn lip_visibility(p:vec3f,t:f32)->f32 {
    let gap=rim_distance(p,t);
    let outside=smoothstep(-.42,.34,gap.x)*(1.-smoothstep(-.46,.27,gap.y));
    return (1.-outside)*(1.-smoothstep(.38,1.48,-gap.y/max(.1,gap.w)));
}

// Adjacent intervals evaluate exactly the same endpoint. xyz is its
// current position. w is the share exposed on the inner face of the lip.
fn released_sand(site:vec2f,level:f32,seed:u32,birth:f32,t:f32)->vec4f {
    let layer=cover_sample(site,birth);
    let y=level+sand_patch_sample(site,.5*birth,{{DOMAIN}}()).x*{{MIXING}}()+layer.x;
    let origin=vec3f(site.x,y,site.y);
    let east=cover_sample(site-vec2f(.36,0.),birth).y;
    let south=cover_sample(site-vec2f(0.,.36),birth).z;
    let flow=24.*max(0.,layer.w-cover_sample(site,birth-1./24.).w);
    // Small relative velocities come from neighbouring grains in the
    // same shear band. Fixed strata alone make a set of parallel wires.
    let band=vec3f(site*.95,birth*1.9);
    let drift=vec2f(grain3(band),grain3(band+vec3f(9.6,5.3,12.1)))-.5;
    let slip=(.18+.14*flow)*(1.52*drift+.54*(vec2f(rnd(seed+5u),rnd(seed+6u))-.5));
    let v=vec3f(east+slip.x,-.27-.37*rnd(seed+2u)-.21*flow,south+slip.y);
    let age=max(0.,t-birth);
    let free=ballistic_grain(origin,v,age);
    let loose=vec4f(free,0.);
    if age<=0. || rnd(seed+7u)>.53 {return loose;}
    let end=rim_distance(free,t);
    if end.y>0. {return loose;}

    // Bracket the moving intersection between emission and the current
    // exposure. The middle of the opening has no collision response.
    let start=rim_distance(origin,birth);
    if start.y<=-.8 {return loose;}
    var lo=0.;
    var hi=age;
    var before=start.y;
    var after=end.y;
    var hit=0.;
    var gap=start;
    if before>0. {
        for(var j=0u;j<5u;j++){
            hit=mix(lo,hi,clamp(before/max(1.e-6,before-after),.015,.985));
            gap=rim_distance(ballistic_grain(origin,v,hit),birth+hit);
            if abs(gap.y)<.002 {break;}
            if gap.y>0. {lo=hit;before=gap.y;}
            else {hi=hit;after=gap.y;}
        }
    }
    let touch=smoothstep(-.8,.02,start.y)*(1.-smoothstep(.22,.86,abs(gap.x)))
        *(1.-smoothstep(.04,.32,abs(gap.y)));
    if touch<=0. {return loose;}
    let stamp=birth+hit;
    let at=rim_sector(gap.z,stamp);
    let grain=ballistic_grain(origin,v,hit);
    let dt=max(0.,t-stamp);
    // Intercept across the width of the turned edge. Collapsing every
    // packet onto the same line would form a suspended second lip.
    let coarse=grain3(4.8*at.ray+vec3f(15.3,7.1,4.9));
    let grooves=grain3(9.2*at.ray+vec3f(3.4,5.3,1.8)+1.87*coarse);
    let pocket=smoothstep(.39,.68,.48*coarse+.52*grooves);
    let upper=smoothstep(-.52,.77,at.ray.y);
    let hold=.043+.037*pocket+.063*rnd(seed+4u);
    let ride=min(hold,dt);
    let ledge=rim_sector(gap.z,stamp+ride);
    // A particle retains its own normal distance to the return. Smaller
    // grains run into the throat earlier. A slower load drapes over the
    // highest cleft, then falls further across the unlit teeth.
    let seat=smoothstep(0.,.052,ride);
    let size=rnd(seed+8u);
    let cushion=.1+.72*size+.68*gap.x;
    let spill=.12+.39*(1.-size)+.26*grooves;
    let tangent=normalize(cross(ledge.axis,ledge.ray));
    let lateral=rnd(seed+9u)-.5;
    let shift=cushion*ledge.axis-spill*ledge.ray+.22*lateral*tangent;
    let carry=ledge.tip+mix(grain-at.tip,shift,seat);
    let momentum=(ledge.tip-at.tip)/max(.001,ride);
    let drive=.36+.24*size+.13*grooves;
    let slip_speed=2.6+3.3*(1.-size)+1.5*pocket;
    let exit_velocity=drive*momentum-slip_speed*ledge.ray+2.2*lateral*tangent+vec3f(0.,-2.2*upper,0.);
    let fall=ballistic_grain(carry,exit_velocity,max(0.,dt-hold));
    let caught=touch*seat*(.17+.83*pocket)*(.25+.75*upper);
    return vec4f(mix(free,fall,touch),caught);
}

fn intake_trail(i:u32,t:f32){
    // Sixteen intervals of 7680 slots. Use 8 x 8 strata where possible.
    // Even a cut spanning all 3072 cells gets one strand per donor.
    let delay=i/7680u;
    let now=24.*t;
    if u32(now)<delay {return;}
    let row=u32(now)-delay;
    if row>=144u {return;}
    let first_index=3073u*row;
    let count=IntakeIndex[first_index];
    let side=select(8u,select(4u,select(2u,1u,count>1920u),count>480u),count>120u);
    let area=side*side;
    let donor=(i%7680u)/area;
    if donor>=count {return;}
    let cell=IntakeIndex[first_index+1u+donor];
    let j=3072u*row+cell;
    let loss=Breach[j+3072u].w-Breach[j].w;
    if loss<=0. {return;}
    let born=f32(row);
    let fraction=saturate(now-born);
    let age=now-born-.5*fraction;
    if age>=15. {return;}
    let lane=i%area;
    let seed=hash_u(64u*cell+lane);
    let quadrant=vec2f(f32(lane%side),f32(lane/side));
    // Integrate the whole donor patch over the shutter. A fixed R2
    // rotation within each stratum is shared by successive releases.
    // Keying this rotation by tick would cut every strand into dots.
    let tap={{INTEGRATION}}().x-1.;
    let address=fract(vec2f(rnd(seed),rnd(seed+1u))+tap*vec2f(.754877666,.569840296));
    let offset=(quadrant+address)/f32(side)-.5;
    let site=vec2f(-27.,0.)+.72*(vec2f(f32(cell%64u),f32(cell/64u))-vec2f(31.5,23.5)+offset);
    let level=face_level(site,{{CLIFF}}().x,sand_base(site))+.04;
    let first=released_sand(site,level,seed,born/24.,t);
    let last=released_sand(site,level,seed,(born+fraction)/24.,t);
    let held=.5*(first.w+last.w);
    let chord=last.xyz-first.xyz;
    // Never draw a chord across the opening between a free endpoint
    // and an intercepted one. Unresolved material stays in the sink.
    let unbroken=1.-smoothstep(.8,1.5,length(chord));
    let through=lip_visibility(.5*(first.xyz+last.xyz),t);
    let free_share=.021*(1.-smoothstep(5.,9.,age));
    let on_lip=.29*(1.-smoothstep(11.,15.,age));
    let share=mix(free_share,on_lip,held)*{{CURRENT}}().w;
    let volume=(.72*.72/f32(area))*loss*fraction*unbroken*through*share;
    let pale=.73+.28*rnd(seed+3u)+.23*held;
    CrumbMotes[i]=Mote(vec4f(last.xyz,volume),vec4f(chord,pale));
}
