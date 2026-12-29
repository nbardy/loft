{{RIM_SAMPLE}}
fn lip_visibility(p:vec3f,t:f32)->f32 {
    let gap=rim_distance(p,t);
    let outside=smoothstep(-.42,.34,gap.x)*(1.-smoothstep(-.46,.27,gap.y));
    let depth=-gap.y/max(.1,gap.w);
    let in_bore=smoothstep(.0,1.25,-gap.y);
    // The lips flare outwards. Once the stream has passed the rolled
    // edge the teeth and liner set visibility through the depth buffer.
    let classic=(1.-outside)*(1.-smoothstep(.38,1.48,depth));
    let feeding=(1.-outside*(1.-in_bore))*(1.-smoothstep(1.05,2.65,depth));
    return mix(classic,feeding,{{COUPLING}}());
}

// Adjacent intervals evaluate exactly the same endpoint. xyz is its
// current position. w is the share exposed on the inner face of the lip.
fn released_sand(site:vec2f,level:f32,seed:u32,birth:f32,t:f32,cut:vec2f)->vec4f {
    let layer=cover_sample(site,birth);
    let swept={{MOVING_CUT}}()>.5;
    let y=level+sand_patch_sample(site,.5*birth,{{DOMAIN}}()).x*{{MIXING}}()+select(layer.x,cut.x,swept);
    let origin=vec3f(site.x,y,site.y);
    let east=cover_sample(site-vec2f(.36,0.),birth).y;
    let south=cover_sample(site-vec2f(0.,.36),birth).z;
    let flow=24.*max(0.,layer.w-cover_sample(site,birth-1./24.).w);
    // Small relative velocities come from neighbouring grains in the
    // same shear band. Fixed strata alone make a set of parallel wires.
    let band=vec3f(site*.95,birth*1.9);
    let drift=vec2f(grain3(band),grain3(band+vec3f(9.6,5.3,12.1)))-.5;
    let slip=(.18+.14*flow)*(1.52*drift+.54*(vec2f(rnd(seed+5u),rnd(seed+6u))-.5));
    var v=vec3f(east+slip.x,-.27-.37*rnd(seed+2u)-.21*flow,south+slip.y);
    if swept {
        // The moving edge sets the volume rate. Giving the grains
        // that same speed again would double the relative approach.
        let stir=.22*min(1.6,length(vec3f(east,cut.y,south)))*drift;
        v=vec3f(east+stir.x,-cut.y,south+stir.y);
    }else if {{COUPLING}}()>0. {
        // Unsupported sand accelerates towards the low-pressure core.
        // Limit the acquired speed to free fall over the local head.
        let d=rim_distance(origin,birth);
        let at=rim_sector(d.z,birth);
        let drop=min(max(0.,d.y),min(2.35,flow*.23));
        let draw=at.tip-at.radius*at.ray-origin;
        let intake=draw/max(.8,length(draw));
        v+=intake*sqrt(19.62*drop)*(.29+.24*grain3(band))*{{COUPLING}}();
    }
    let age=max(0.,t-birth);
    let free=ballistic_grain(origin,v,age);
    let loose=vec4f(free,0.);
    let response={{COUPLING}}();
    if age<=0. || (response<=0. && rnd(seed+7u)>.53) {return loose;}
    let end=rim_distance(free,t);
    if end.y>0. {return loose;}

    // Bracket the moving intersection between emission and the current
    // exposure. The middle of the opening has no collision response.
    let start=rim_distance(origin,birth);
    if start.y<=-.8 {
        if response>0. {return mix(loose,across_teeth(origin,v,birth,t,0.),response);}
        return loose;
    }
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
    if touch<=0. {
        if response>0. {return mix(loose,across_teeth(origin,v,birth,t,0.),response);}
        return loose;
    }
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
    // Resolve compression normal to the moving roll. Sliding grains
    // clear it sooner than those whose tangential speed friction arrests.
    let step_s=.005;
    let rim_speed=(rim_sector(gap.z,stamp+step_s).tip-rim_sector(gap.z,max(0.,stamp-step_s)).tip)/(2.*step_s);
    let against=v-vec3f(0.,9.81*hit,0.)-rim_speed;
    let normal=normalize(at.axis-at.ray*clamp(.65-gap.x,-.6,1.4));
    let closing=max(0.,-dot(normal,against));
    let shear=against+closing*normal;
    let friction=min(1.,.56*closing/max(.01,length(shear)));
    let dragged=(1.-friction)*shear;
    let transit=sqrt(2.*(.1+.18*pocket)/9.81);
    let residence=transit/(1.+.077*length(dragged));
    let hold=mix(.043+.037*pocket+.063*rnd(seed+4u),residence*(.7+.48*rnd(seed+4u)),response);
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
    if response>0. {
        // A near miss keeps moving through the throat. Do not average
        // a colliding grain and a free grain through a solid blade.
        if touch<=rnd(seed+7u) || closing<=0. {
            return mix(loose,across_teeth(origin,v,birth,t,0.),response);
        }
        let to_centre=-ledge.ray;
        let sliding=dragged-dot(dragged,ledge.axis)*ledge.axis;
        let down=vec3f(0.,-9.81,0.);
        let peel=sliding+down*ride;
        let point=ledge.tip+(grain-at.tip)+ride*(sliding+.5*down*ride)
            +seat*(to_centre*(.18+.43*pocket)+ledge.axis*(.12+.45*size));
        let load=touch*seat*(.41+.59*pocket);
        if dt<=hold {return mix(loose,vec4f(point,load),response);}
        let edge_v=(rim_sector(gap.z,stamp+ride+step_s).tip-rim_sector(gap.z,stamp+ride-step_s).tip)/(2.*step_s);
        let speed=edge_v+peel+to_centre*sqrt(19.62*(.31+.56*pocket))
            -ledge.axis*(.31+.27*(1.-friction))*closing;
        return mix(loose,across_teeth(point,speed,stamp+hold,t,load),response);
    }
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
    let swept={{MOVING_CUT}}()>.5;
    let roof=Roof[j+3072u];
    // Reconstruct a short column about its measured first moment.
    // A release from beneath a shelf must begin below the surface.
    let bottom=roof.w-4.2-.5*loss;
    let start_support=Support[j];
    let end_support=Support[j+3072u];
    let a=vec2f(bottom+start_support.x,select(-start_support.y,Roof[j].z,Roof[j].y>0.));
    let c=vec2f(bottom+loss+end_support.x,select(-end_support.y,roof.z,roof.y>0.));
    let b=mix(a,c,fraction);
    var first=released_sand(site,level,seed,born/24.,t,a);
    var last=released_sand(site,level,seed,(born+fraction)/24.,t,b);
    if swept && distance(first.xyz,last.xyz)>.8 {
        // Split a discontinuity instead of erasing the donor. Alternate
        // the chosen half across neighbouring strata. A residual jump
        // represents two branches, never a wire spanning the throat.
        let middle=released_sand(site,level,seed,(born+.5*fraction)/24.,t,.5*(a+b));
        if rnd(seed+25u)<.5 {last=middle;}else{first=middle;}
        if distance(first.xyz,last.xyz)>1.5 {
            if rnd(seed+26u)<.5 {last=first;}else{first=last;}
        }
    }
    let held=.5*(first.w+last.w);
    let chord=last.xyz-first.xyz;
    let unbroken=select(1.-smoothstep(.8,1.5,length(chord)),1.,swept);
    let through=lip_visibility(.5*(first.xyz+last.xyz),t);
    let free_share=.021*(1.-smoothstep(5.,9.,age));
    let on_lip=.29*(1.-smoothstep(11.,15.,age));
    let coupled={{COUPLING}}();
    // During free fall the low layer is already represented by the
    // bed. Increase the resolved share once a strand enters free space,
    // especially where the rising lip has interrupted its descent.
    let lag=rim_distance(.5*(first.xyz+last.xyz),t);
    let crossing=smoothstep(-1.25,1.75,-lag.y);
    let ripple=grain3(vec3f(site*1.63,3.9*born/24.));
    let braid=.18+.82*smoothstep(.31,.69,ripple);
    let film=mix(.004+.022*crossing,.24,saturate(held))*braid*(1.-smoothstep(11.,15.,age));
    let share=mix(mix(free_share,on_lip,held),film,coupled)*{{CURRENT}}().w;
    let volume=(.72*.72/f32(area))*loss*fraction*unbroken*through*share;
    let pale=.73+.28*rnd(seed+3u)+.23*held;
    CrumbMotes[i]=Mote(vec4f(last.xyz,volume),vec4f(chord,pale));
}
