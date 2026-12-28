// Adjacent release intervals share the same endpoint. Follow the receding
// surface at birth, then let the moving lip overtake each free strand.
fn released_sand(site:vec2f,level:f32,drop:f32,birth:f32,t:f32)->vec3f {
    let y=level+sand_patch_sample(site,.5*birth,{{DOMAIN}}()).x*{{MIXING}}()+cover_sample(site,birth).x;
    // Flux velocities live on the east and south faces of the donors.
    let east=cover_sample(site-vec2f(.36,0.),birth).y;
    let south=cover_sample(site-vec2f(0.,.36),birth).z;
    return ballistic_grain(vec3f(site.x,y,site.y),vec3f(east,-drop,south),max(0.,t-birth));
}

fn lip_visibility(p:vec3f,t:f32)->f32 {
    let tick=u32(12.*t);
    let f=fract(12.*t);
    let k=2u*tick;
    let lip=mix(Aperture[k],Aperture[k+2u],f);
    let axis=normalize(mix(Aperture[k+1u].xyz,Aperture[k+3u].xyz,f));
    let q=p-lip.xyz;
    let section=vec2f(dot(q.xy,vec2f(-axis.y,axis.x)),q.z);
    let r=length(section);
    var angle=0.;
    if r>0. {angle=80.+atan2(section.y,section.x)*(80./6.28318530718);}
    let base=626u+80u*tick;
    let a=base+u32(angle)%80u;
    let b=base+(u32(angle)+1u)%80u;
    let edge=mix(mix(Aperture[a].xy,Aperture[a+80u].xy,f),
                 mix(Aperture[b].xy,Aperture[b+80u].xy,f),fract(angle));
    let lead=dot(q,axis)-edge.y*smoothstep(0.,max(.1,edge.x),r);
    // Retain grains crossing the scalloped edge. Once behind it, only
    // material inside the measured return can continue down the throat.
    let outside=smoothstep(-.42,.34,r-edge.x)*(1.-smoothstep(-.46,.27,lead));
    return (1.-outside)*(1.-smoothstep(.38,1.48,-lead/max(.1,lip.w)));
}

fn intake_trail(i:u32,t:f32){
    // One tenth of the 122880 existing slots for each live 24 Hz
    // interval. Every source gets 8 x 8 strata in the close view.
    // Even a cut spanning all 3072 cells still gets 2 x 2 per donor.
    let delay=i/12288u;
    let now=24.*t;
    if u32(now)<delay {return;}
    let row=u32(now)-delay;
    if row>=144u {return;}
    let first_index=3073u*row;
    let count=IntakeIndex[first_index];
    let side=select(8u,select(4u,2u,count>768u),count>192u);
    let area=side*side;
    let donor=(i%12288u)/area;
    if donor>=count {return;}
    let cell=IntakeIndex[first_index+1u+donor];
    let j=3072u*row+cell;
    let loss=Breach[j+3072u].w-Breach[j].w;
    if loss<=0. {return;}
    let born=f32(row);
    let fraction=saturate(now-born);
    let age=now-born-.5*fraction;
    let visible=fraction*(1.-smoothstep(6.,9.,age));
    if visible<=0. {return;}

    // The random address belongs to a patch of sand for the whole shot.
    // Including the tick here would break a falling stream into dots.
    let lane=i%area;
    let seed=hash_u(64u*cell+lane);
    let quadrant=vec2f(f32(lane%side),f32(lane/side));
    let offset=(quadrant+vec2f(rnd(seed),rnd(seed+1u)))/f32(side)-.5;
    let site=vec2f(-27.,0.)+.72*(vec2f(f32(cell%64u),f32(cell/64u))-vec2f(31.5,23.5)+offset);
    let level=face_level(site,{{CLIFF}}().x,sand_base(site))+.04;
    let drop=.33+.52*rnd(seed+2u);
    let first=released_sand(site,level,drop,born/24.,t);
    let last=released_sand(site,level,drop,(born+fraction)/24.,t);
    let through=lip_visibility(.5*(first+last),t);
    // Breach.w already debited the bed. Resolve 1.5% at the default
    // intake_dust gain and never issue this material to the air ledger.
    let volume=(.72*.72/f32(area))*loss*visible*through*(.034*{{CURRENT}}().w);
    let pale=.73+.28*rnd(seed+3u);
    CrumbMotes[i]=Mote(vec4f(last,volume),vec4f(last-first,pale));
}
