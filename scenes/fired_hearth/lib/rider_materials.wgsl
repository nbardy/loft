{{CONTINUUM}}
{{LEATHER}}
{{FIBRE}}
@group(1) @binding({{LEATHER_SLOT}}) var<storage,read> ContinuumBank:array<ContinuumRow>;
@group(1) @binding({{FIBRE_SLOT}}) var<storage,read> FibreBank:array<ContinuumRow>;

// A pair occupies all levels up to the start of bank 2. Each producer
// keeps its own recipe, pitch, generation and independent dirty flag.
fn continuum_load(i:u32)->ContinuumRow {
    let start=continuum_level_offset(2u,0u);
    if i<start {return ContinuumBank[i];}
    return FibreBank[i-start];
}
fn fibreLight(s:FibreSurface,v:vec3f,l:vec3f,key:vec3f,fill:vec3f)->vec3f {
    return fill*s.albedo+3.14159265*key*continuum_fibre_bsdf(s,v,l);
}

fn finishGroom(coat:Pelt,fiber:vec3f,flow:vec3f,chart:vec3f,pitch:f32,n:vec3f,v:vec3f,l:vec3f,
               key:vec3f,fill:vec3f,back:vec3f)->vec3f {
    let fp=continuum_fp_from_cone(pitch,n,v);
    // Comb around the cheeks. The crown already bends into +Y in this
    // rest chart. Preserve the dark eye paint and the pale muzzle below.
    let comb=chart.x+.47*chart.z+.0017*fiber.y;
    let uv=vec2f(comb+.0022*sin(87.*chart.y+33.*comb),-chart.y);
    let root=grain3(chart*vec3f(194.,18.,182.))-.5;
    let tip=.511+.69*(fiber.x-.5)+.42*root;
    let s=continuum_fur_surface(uv,flow,n,fp,coat.root,coat.tip,tip,{{FIBRE_INFO}}(),2u);
    let fuzz=pow(1.-saturate(dot(s.normal,v)),2.);
    return fibreLight(s,v,l,key,fill)+back*(.112+.764*fuzz)*(.27+sqrt(s.albedo));
}

fn peltTrim(p:vec3f,n:vec3f,v:vec3f,l:vec3f,pitch:f32,id:f32,key:vec3f,fill:vec3f)->vec3f {
    let q=onDeck(p);
    let arc=2.2*atan2(abs(q.z),q.y+2.42);
    let x=q.x-.086*sin(arc*1.34)+.084;
    let side=smoothstep(.88,1.27,abs(x))*(1.-smoothstep(2.52,3.23,arc));
    let fall=mix(vec2f(x-.12*arc,arc),vec2f(arc-1.26*abs(x),abs(x)),side);
    // The large locks leave the lower edge vertically. On the flanks
    // they fan out from the upright ribs. Each fork has a shadowed root.
    let curl=.012*sin(18.*fall.y+4.*fall.x)+.003*sin(44.*fall.y+19.*fall.x);
    let uv=vec2f(fall.x+curl,fall.y);
    let lay=grain3(vec3f(uv*vec2f(56.,6.),11.*q.z));
    let comb=uv.x+.005*lay+.0013*sin(73.*uv.y+71.*uv.x);
    let wisps=fibre_guide(vec2f(197.*comb,23.*uv.y),77u);
    let contrast=continuum_band_gain(pitch,117.,281.);
    let lock=saturate(.04+.88*lay+.93*wisps.x*contrast);
    let c=select(select(vec3f(.263,.086,.025),vec3f(.737,.514,.231),id==10.),vec3f(.098,.031,.012),id==11.);
    let flow=vec3f(.11+.75*side*sign(x)+.15*sin(19.*fall.y),-.97,.146*sign(q.z));
    let ng=normalize(onDeck(p+n)-q);
    let view=normalize(onDeck(p+v)-q);
    let s=continuum_fur_surface(vec2f(comb,uv.y),flow,ng,continuum_fp_from_cone(pitch,ng,view),.22*c,1.55*c,
        lock,{{FIBRE_INFO}}(),2u);
    return fibreLight(s,view,normalize(onDeck(p+l)-q),key,fill);
}

fn drawPlume(p:vec3f,n:vec3f,v:vec3f,l:vec3f,pitch:f32,index:f32,key:vec3f,fill:vec3f)->vec3f {
    let q=onDeck(p);
    let halfDeck=vec3f(q.xy,abs(q.z));
    let c={{PLUME}}(halfDeck,animal(p).x,controls().x,rigShape().x,index);
    let fp=continuum_fp_from_cone(pitch,n,v);
    let t=saturate(c.y/c.w);
    let barb={{BARB}}(c.x,t,c.z);
    let uv=vec2f(.68*(c.y-barb.x),1.4*abs(c.x));
    let shaft=vec3f(.149,-1.,-.082*sign(q.z));
    let radial=vec3f(1.,0.,0.)+barb.y*shaft;
    let aa=.54*fp.width_m;
    let rachis=barb.z;
    let quill=(1.-smoothstep(rachis-aa,rachis+aa,abs(c.x)))*min(1.,rachis/max(.00001,aa));
    // Umber bars follow the growth line. The little pale margin at the
    // tip is a separate band, so its width survives a change of length.
    let salt=sin(13.83*index+1.);
    let copper=vec3f(.426,.102,.027);
    let creamFeather=vec3f(.786,.611,.384);
    let soot=vec3f(.053,.023,.017);
    let warm=select(select(copper,creamFeather,salt< -.19),vec3f(.126,.059,.035),salt>.68);
    let base=select(warm,vec3f(.031,.101,.103),index==8.);
    let fault=.009*sin(127.*uv.x+3.*index)+.006*sin(227.*uv.x+41.*uv.y);
    let station=(c.y-.68*barb.x)/c.w+.068*sin(index*16.3)+fault*(1.-smoothstep(.005,.018,pitch));
    let w=max(.009,aa/c.w);
    let mark=1.-smoothstep(.049-w,.049+w,abs(station-.625));
    let second=1.-smoothstep(.019-w,.019+w,abs(station-.494));
    let margin=smoothstep(.779-w,.779+w,station);
    let streak=grain3(vec3f(uv*vec2f(126.,17.),index))-.5;
    let ink=clamp(.78+.23*cos(index*4.),.48,.97);
    let colour=mix(mix(base,soot,ink*max(mark,.73*second)),creamFeather,(.71+.26*salt)*margin);
    let eyelid=smoothstep(.13,.27,t);
    let vane=colour*(.476+.314*eyelid+.234*t+.59*streak*(1.-smoothstep(.004,.016,pitch)));
    let ng=normalize(onDeck(p+n)-q);
    let view=normalize(onDeck(p+v)-q);
    let s=continuum_feather_surface(uv,radial,shaft,ng,continuum_fp_from_cone(pitch,ng,view),
        vane,vec3f(.714,.49,.24),quill,{{FIBRE_INFO}}(),2u);
    // The exposed ends see the sand under the belly. Only the thin
    // vane passes that light. The root and the quill stay opaque.
    let bounce=vec3f(.986,.501,.207)*s.transmission*smoothstep(.17,.8,t)*sandHaze();
    return fibreLight(s,view,normalize(onDeck(p+l)-q),key,fill+bounce);
}

// Local length and offset from the double seam. The thread and recessed
// channel are filtered independently. Sun and view must be in the same
// moving chart as the normal and the triplanar donor.
fn harnessFinish(q:vec3f,n:vec3f,v:vec3f,l:vec3f,pitch:f32,part:u32,
                 uv:vec2f,wear:vec3f,key:vec3f,fill:vec3f)->vec3f {
    let fp=continuum_fp_from_cone(pitch,n,v);
    let w=fp.width_m;
    let groove=1.-smoothstep(.002,.005+.45*w,abs(uv.y));
    let stitch={{SEAM}}(uv,select(.028125,.012,part==29u || part==37u),w);
    // A hand-width wash of sweat and grease goes dark between the
    // raised pull-up bends. Work the edge wax into that same stain.
    let state={{LEATHER_INFO}}();
    let ctl={{LEATHER_CONTROL}}();
    let age=smoothstep(.06,.96,ctl.z);
    let dye=grain3(q*vec3f(8.,4.9,8.))-.5;
    let nap=grain3(q*vec3f(43.,21.,51.))-.5;
    let wearLine=abs(uv.y+.0031*nap+.0024*dye);
    let burnish=saturate(wear.y+.29*wear.z*(.51+nap)+.19*(1.-age));
    let stress=saturate(wear.x*(.88+.5*dye+.37*nap));
    let surface=continuum_leather_surface(q,n,fp,ctl,part,
        vec4f(stress,burnish,groove*min(1.,.008/w),saturate(wear.z)),bitcast<f32>(state.gain_bits),bitcast<f32>(state.pitch0_bits));
    var finish=surface;
    let salt=1.-smoothstep(.005,.019,wearLine);
    let body=vec3f(.811,.637,.592)*(.906+.34*dye+.216*nap);
    let reveal=saturate(.67*wear.x+.32*salt+.37*wear.z*nap);
    // Build the wear map in metres. Edge wax survives in sheltered cuts.
    // On exposed folds the same lifted fibre both scatters and pales.
    let sweep=grain3(q*vec3f(13.,7.,11.)+3.4)-.5;
    let keep=1.-smoothstep(.002,.011,w);
    let grain=(grain3(q*vec3f(161.,79.,107.))-.5)*keep;
    let drag=grain3(vec3f(uv.x*15.+.51*nap,uv.y*115.+.77*dye,2.7))-.5;
    let bite=saturate(.21+.32*wear.z+.23*wear.x+.4*wear.y+.69*sweep+.43*nap+.47*grain+.57*drag*keep);
    let highSpot=saturate(.25+.71*wear.y+.65*wear.z+.14*wear.x);
    let raw=age*highSpot*smoothstep(.36,.95,bite)*(.72+.21*drag);
    let waxed=mix(vec3f(.78,.54,.48),vec3f(1.03,.82,.68),reveal)*(.96+.23*dye);
    let smoked=vec3f(.59,.52,.47)*body*(1.+.72*sweep+.6*grain+.34*drag*keep);
    finish.albedo*=mix(waxed,smoked,age);
    let fibre=vec3f(.256,.142,.07)*(.92+.47*grain+.19*nap+.39*drag*keep);
    finish.albedo=mix(finish.albedo,fibre,raw*.74);
    finish.roughness=clamp(mix(.63*surface.roughness+.045,surface.roughness+.115,age)
        +.054*sweep+.18*raw-.112*age*burnish,.21,.86);
    finish.sheen*=.45+1.14*raw;
    let cutEdge=1.-smoothstep(.001,.005+.37*w,abs(uv.y-.038-.002*nap));
    let edge=select(0.,cutEdge*min(1.,.008/w),part==34u);
    finish.albedo*=1.-.46*edge;
    let tooth=grain3(q*91.+vec3f(.3,.12,0.))-grain3(q*91.);
    let across=vec3f(1.,.115,0.);
    let crossSlope=across-n*dot(across,n);
    finish.normal=normalize(finish.normal+crossSlope*(tooth*.83+.127*grain)*age*keep);
    if part==34u {
        // Two short, branching fractures where the dry tongue bends
        // over the bar. The broken edge catches more light than the pit.
        let d=uv.x-.206-.32*uv.y+.011*nap+.003*grain;
        let branch=min(abs(d),abs(d-.024+.24*uv.y)+.0017);
        let broken=age*(1.-smoothstep(.001,.006+.38*w,branch))*min(1.,.008/w)
            *smoothstep(-.36,.14,nap+.36*grain);
        finish.albedo*=1.-.6*broken;
        finish.roughness=mix(finish.roughness,.74,broken);
    }
    let basis=transpose(continuum_surface_frame(finish.normal));
    let localL=basis*l;
    let direct=3.14159265*continuum_leather_brdf(finish,basis*v,localL)*saturate(localL.z);
    let hide=finish.albedo*fill+key*direct;
    let linen=vec3f(.607,.342,.136)*(fill+key*saturate(dot(l,n)));
    let dirt=age*saturate(.48+nap+.44*wear.z+.67*sweep);
    return mix(hide*(1.-.76*stitch.y),linen*stitch.z*(1.-.68*dirt),.95*stitch.x);
}

fn strapped(p:vec3f,n:vec3f,v:vec3f,l:vec3f,pitch:f32,id:f32,key:vec3f,fill:vec3f)->vec3f {
    if id==39. {
        // The shoulder frame is fixed to the torso, independently of
        // deck roll. Project its hide in that chart on both sides.
        let rub=smoothstep(.1,.78,abs(n.x));
        let crease=grain3(p*vec3f(18.,5.,13.))-.5;
        return .69*harnessFinish(p,n,v,l,pitch,39u,vec2f(p.y,.18),
            vec3f(.141+crease*.13,.24+.49*rub,.19+.27*rub),key,fill);
    }
    if id==35. {
        let angle=headPitch();
        let q=headFrame(p,angle);
        let c={{BRIDLE_CHART}}(q);
        let edge=abs(c.x)-c.z;
        let seat=length(q.xy-vec2f(-4.76,3.04));
        let bend=1.-smoothstep(.141,.32,seat);
        let wax=smoothstep(-.037,-.009,edge);
        let lining=vec2f(c.y,edge+.026);
        let wear=vec3f(.16+.39*bend,.22+.49*wax,.18+.65*bend);
        let leather=harnessFinish(q,headFrame(p+n,angle)-q,headFrame(p+v,angle)-q,headFrame(p+l,angle)-q,
            pitch,35u,lining,wear,key,fill);
        // Dark saddle oil gathers under the keeper and along the cut.
        let oil=grain3(q*vec3f(23.,14.,19.))-.5;
        return leather*(.76+.19*oil-.17*bend-.14*wax);
    }
    let q=onDeck(p);
    if id==7. {
        let drum=turn(tilt(q-vec3f(1.09,-.26,1.32),-.32),1.376);
        let rim=abs(drum.z)-.389;
        let ink=1.-smoothstep(.015,.086,abs(rim));
        let barrel=abs(length(drum.xy)-.488+.33*drum.z*drum.z)<.054;
        let uv=vec2f(.448*atan2(drum.y,drum.x+.000001),select(.18,rim,barrel));
        return .81*harnessFinish(q,onDeck(p+n)-q,onDeck(p+v)-q,onDeck(p+l)-q,pitch,7u,uv,
            vec3f(.13+.31*ink,.35,.19+.32*ink),key,fill);
    }
    if id==36. {
        let c={{PLUME}}(vec3f(q.xy,abs(q.z)),animal(p).x,controls().x,rigShape().x,0.);
        let curve=abs(c.y);
        return harnessFinish(q,onDeck(p+n)-q,onDeck(p+v)-q,onDeck(p+l)-q,pitch,36u,
            vec2f(q.x,curve-.044),vec3f(.194,.61*smoothstep(.032,.063,curve),.22),key,fill);
    }
    let band={{GIRTH}}(q);
    if id==38. {
        let loopUV={{KEEPER}}(band);
        return harnessFinish(q,onDeck(p+n)-q,onDeck(p+v)-q,onDeck(p+l)-q,pitch,38u,
          vec2f(loopUV.x,abs(loopUV.y)-.037),vec3f(.28,.29,.45),key,fill);
    }
    let edge=abs(band.x);
    let contact=1.-smoothstep(.102,.255,abs(band.y));
    let tongue=1.-smoothstep(.012,.038,abs(band.x+.13*band.y));
    let wax=smoothstep(.058,.093,edge);
    let worn=vec3f(.16+.39*contact,.62*wax+.16*contact,contact+.18*tongue);
    let chart=vec2f(band.y,edge-.078);
    let col=harnessFinish(q,onDeck(p+n)-q,onDeck(p+v)-q,onDeck(p+l)-q,pitch,34u,chart,worn,key,fill);
    // The compressed lip catches light just outside each actual cut.
    let d={{PUNCH}}(band);
    let lip=1.-smoothstep(.001,.004+.47*pitch,abs(d-.001));
    let age={{LEATHER_CONTROL}}().z;
    let rubbing=1.-smoothstep(.001,.012,abs(d-.004));
    let shadow=1.-smoothstep(.045,.109,abs({{KEEPER}}(band).y));
    return col*(1.+.42*lip*min(1.,.006/pitch)+.52*rubbing*age)*(1.-.57*shadow);
}

// A glove moves on its own frame, not with the breastplate. Pick the
// nearer wrist after intersection. This also keeps the grip wrap planted.
fn closestGrip(q:vec3f,k:Ride)->Grip {
    let a=gripPose(k,1.);
    let b=gripPose(k,-1.);
    if length(q-b.wrist)<length(q-a.wrist) {return b;}
    return a;
}
// The join between the two angle charts lies on the palm. Sample
// both sides of it in a short overlap, including across +/- pi.
fn pawCoat(q:vec3f,k:Ride,n:vec3f,v:vec3f,l:vec3f,pitch:f32,tag:f32,key:vec3f,fill:vec3f)->vec3f {
    let fp=continuum_fp_from_cone(pitch,n,v);
    if tag==13. {
        let grip=closestGrip(q,k);
        let p=transpose(grip.hand)*(q-grip.wrist);
        let height=-p.y;
        let angle=atan2(.72*(p.z-.005),p.x-.002+.000001);
        let pad=smoothstep(.064,.121,height);
        let groove=fibre_guide(vec2f(87.*p.z,24.*height),461u);
        let arc=.054*angle+.00135*groove.x+.0021*sin(68.*height+5.*angle);
        let fan=.13*sin(3.*angle)+.12*cos(68.*height+5.*angle);
        let axis=grip.hand*vec3f(-sin(angle)*fan-.47*pad,-1.,cos(angle)*fan);
        let grain=grain3(p*vec3f(176.,31.,164.));
        let tips=.15+.56*grain+.38*groove.x+.24*pad;
        let root=tawny.root*.77;
        let tip=mix(tawny.tip,cream.tip,.41*pad);
        let a=continuum_fur_surface(vec2f(arc,height),axis,n,fp,root,tip,tips,{{FIBRE_INFO}}(),2u);
        let col=fibreLight(a,v,l,key,fill);
        if abs(angle)<2.68 {return col;}
        let u=arc-sign(angle)*.054*6.2831853;
        let b=continuum_fur_surface(vec2f(u,height),axis,n,fp,root,tip,tips,{{FIBRE_INFO}}(),2u);
        return mix(col,fibreLight(b,v,l,key,fill),.5*smoothstep(2.68,3.14159265,abs(angle)));
    }
    var fibre=tawny;
    var point=q;
    if tag==2. {
        fibre=yak_pelt;
        point=transpose(k.spine)*(q-k.pelvis);
    } else if tag==3. {fibre=cream;}
    let uv=vec2f(point.z+.48*point.x+.002*sin(94.*point.y),-point.y);
    let grain=grain3(point*vec3f(183.,48.,208.));
    let s=continuum_fur_surface(uv,k.spine*vec3f(0,-1,.24),n,fp,
        fibre.root,fibre.tip,.398+.34*grain,{{FIBRE_INFO}}(),2u);
    return fibreLight(s,v,l,key,fill);
}
