const TAU=6.28318530718;
{{BAND}}
{{SECTOR}}
{{ENTRY}}
struct Pose { arc:vec4f, jaw:vec4f, time:f32, index:u32 }
fn sqr(x:f32)->f32 {return x*x;}
// Change the length of the large muscle behind the head without
// stretching the plates over it. The integral of the cubic ramp has
// no jump in curvature at either end. Its far slope sets m(-L) = -29.
fn shoulder_station(s:f32)->f32 {
    let x=max(0.,-6.-s);
    let u=min(1.,x*.125);
    let integral=8.*u*u*u*(1.-.5*u)+max(0.,x-8.);
    return s+(1.-19./({{PROPORTIONS}}().x-10.))*integral;
}
fn lower_tip(q:f32)->f32 {return pow(saturate(.5+.5*cos(q+1.91)),13.);}
fn fold_load(pose:Pose)->f32 {
    if stage_settings().x>4.5 {return 0.;}
    let released=smoothstep(.17,.75,pose.jaw.x);
    return {{PROPORTIONS}}().z*(1.-released)*(1.-smoothstep(2.31,3.24,pose.time));
}
fn brace(t:f32)->f32 {
    if stage_settings().x>4.5 {return 0.;}
    return {{SPAN}}().w*{{BRACING}}().x*smoothstep(5.14,6.52,t);
}
// An axial shortening of more than two thirds of the free length
// would turn the middle of a cubic ramp inside out. Keep the chart
// itself in rest metres so scars and crowns stay on their sockets.
fn tip_displacement(a:f32,s:f32,edge:f32,pose:Pose)->f32 {
    // Close toward the same contact plane from three directions. Carry
    // the transverse slope of the rolled head into the target distance,
    // otherwise the downhill lip bears the entire load even at rest.
    let hold=brace(pose.time);
    if hold>0. && s> -5. {
        let reach=1.2+pose.jaw.y;
        let forward=approach_frame(pose.arc.x+reach,pose.index);
        let angle=a+.13*sin(.09*edge)+.093;
        let tilt=forward.across.y*cos(angle)+forward.front.y*sin(angle);
        let contact=reach+clamp(3.48*tilt/max(.68,-forward.axis.y),-1.6,1.6);
        let weight=smoothstep(.86,3.54,edge);
        let delta=clamp(contact-edge,-.48*(edge+5.),.68*(edge+5.));
        // The short valves reach forward by opening their own pleats.
        // Pulling from the last trunk ring left a stripe of stretched
        // plates 3–4 m behind the jaw even when the motor had stopped.
        let start=select(-5.,-2.33,delta>0.);
        return hold*weight*delta*smoothstep(start,edge,s);
    }
    let load=fold_load(pose);
    if load==0. || s<= -3. {return 0.;}
    let length_m=edge+3.;
    let reach=pose.jaw.y;
    let front=1.08+reach*(.794+.061*cos(3.*(a-pose.jaw.z)));
    let delta=front-edge;
    let bound=length_m*select(.43,.86,delta>0.);
    let ratio2=sqr(delta/bound);
    let restrained=delta*inverseSqrt(sqrt(sqrt(1.+sqr(sqr(ratio2)))));
    let free=smoothstep(.086,.443,(edge-.35)/reach);
    return load*free*restrained*smoothstep(-3.,edge,s);
}
fn cleft_track(a:f32,roll:f32,skew:f32)->f32 {
    let q=a-roll;
    return q+.084*sin(a+.61)+.042*sin(2.*a-.23)+skew*(.061*sin(2.*q)+.082*sin(q-.83));
}
fn cleft(angle:f32,pose:Pose)->f32 {
    let v=pose.jaw;
    let style=profiles();
    // Carry the nicks, short valve and bevel along with the peak.
    // Changing only the smooth arch lets the cuts grow a second tip.
    let a=angle-.21*{{PROPORTIONS}}().w*sin(3.*cleft_track(angle,v.z,style.x));
    let q=a-v.z;
    let shape=structure();
    let weights=tongues(q);
    let track=cleft_track(a,v.z,style.x);
    let phase=track-.116*shape.x*sin(3.*track);
    let arc=pow(saturate(.5+.5*cos(3.*phase)),v.w);
    // Widen the high tongue without raising the tip or moving the
    // junction. At full breadth the transfer is still monotonic.
    let width=hood_settings().x*smoothstep(.43,.84,cos(q))*smoothstep(0.,.5,arc);
    let arch=arc+width*arc*(1.-arc);
    let c=features();
    let time=pose.time;
    let carve=contour();
    // On a long bevel the two shortest wear marks could cut an extra
    // hook into the side of a cleft. Keep them on the free edge.
    let nick=1.-.6*saturate(carve.x)*(1.-smoothstep(.57,.9,arch));
    let ragged=.24*sin(13.*a+2.*sin(7.*a))+nick*(.15*cos(29.*a)+.12*sin(42.*a+1.7));
    let lift=smoothstep(1.46,3.82,time)-smoothstep(7.1,9.18,time);
    let follow=c.w*lift*(.53*cos(a-2.*time)+.3*cos(2.*a+.9*time));
    let asymmetry=style.x*arch*(-1.75*sin(q)-.56*(1.-cos(q))+.34*sin(4.*a-.92));
    let bite=style.w*(.78*scar(a,8.)+.24*sin(6.*a+.22))*smoothstep(.07,.65,arch);
    // The rollout from q=-6 to q=9 must retain a positive derivative.
    let cut=shape.x*dot(weights,vec3f(1.04,-1.57,-.37))*smoothstep(.08,.78,arch);
    let scallop=shape.y*(.25*sin(9.*a+.47)+.19*sin(6.*q+.41))*arch;
    let extension=carve.x*2.42*lower_tip(q)+carve.y*(.58*weights.x-.61*weights.y);
    let tip=extension*smoothstep(.09,.85,arch)*smoothstep(.18,.78,v.x);
    // Uncompressed nicks on a closing valve rose above the cut of the
    // neighbouring tissue. Shorten both worn edges with their support.
    let strain=.18+.82*smoothstep(.52,.94,v.y/rest_valves().y);
    return max(.35,1.2+v.y*arch*(1.+form_settings().z*cos(q))+strain*1.33*c.x*ragged+arch*follow+asymmetry-strain*bite+cut+scallop+tip);
}
// Arbitrary contact probes arrive in physical stations. The mesh already
// knows the chart position. Invert the same cubic only for these probes.
fn tissue(a:f32,s:f32,edge:f32,side:f32,cap:f32,pose:Pose)->Node {
    var q=s;
    if ({{SHELL_WEAR}}().y>0. || {{SCUTES}}()>0.) && s> -6. {
        let angle=acos(clamp(side,-1.,1.));
        if s>=edge {
            q=9.+.66*angle;
        }else{
            q=clamp(-6.+15.*(s+6.)/(edge+6.),-6.,9.);
            for(var k=0;k<6;k++){
                let u=saturate((q+6.)/15.);
                let residual=q+(edge-9.)*u*u*(3.-2.*u)-s;
                let derivative=1.+(edge-9.)*.4*u*(1.-u);
                q=clamp(q-residual/derivative,-6.,9.);
            }
            if side<0. {q=18.+.66*.5*TAU-q;}
        }
    }else if side<0. {q=18.+.66*.5*TAU-q;}
    return tissue_at(a,s,edge,side,cap,pose,q);
}
fn tissue_at(a:f32,s:f32,edge:f32,side:f32,cap:f32,pose:Pose,rest_m:f32)->Node {
    let settings=pose.arc;
    let form=form_settings();
    let v=pose.jaw;
    // Only the deployed station moves. The rest chart below is shared
    // with the tissue, particles and crown seats and must stay attached.
    let stroke=band_station(s,pose.time);
    let section_scale=inverseSqrt(stroke.y);
    let station=stroke.x+settings.x+tip_displacement(a,s,edge,pose);
    let b=approach_frame(station,pose.index);
    let c=features();
    let style=profiles();
    let shape=structure();
    let carve=contour();
    let depth=edge-s;
    let tongue=tongues(a-v.z);
    let open=smoothstep(.16,.81,v.x);
    let roll_in=shape.y*exp(-sqr(depth/2.14))*(.19+.81*open);
    let wattle=roll_in*(.21+.79*smoothstep(-1.,6.,s));
    let plates=shape.w*(1.-smoothstep(-3.,5.,s));
    let soft=saturate(-style.z);
    let armour=max(0.,style.z);
    let time=pose.time;
    let u=smoothstep(-3.,12.,s);
    // The raised area travels down the animal after the bite. At a fixed
    // material station the narrow contraction follows the wider bolus.
    let wave=s+10.4*(time-9.0);
    let swallow=c.w*(1.-smoothstep(0.,5.,s))*(1.35*exp(-sqr(wave/5.1))-.65*exp(-sqr((wave-6.)/3.1)));
    let lag=c.w*smoothstep(1.48,3.,time)*(.39*sin(2.91*time-1.5*cos(a-v.z))+.18*sin(5.1*time-a));
    let band=.145*cos(4.*a+.31*s)+.037*sin(9.*a-.43*s)+.019*cos(17.*a-.38*s);
    let seam=.057*sin(2.7*s+.82*sin(7.*a))+.085*cos(.77*s+4.*a)+.027*sin(13.*a-1.8*s);
    let abrasion=.018*sin(31.*a+.26*s+.8*sin(.62*s))+.008*cos(62.*a+.48*s);
    let m=shoulder_station(s);
    let shoulder=exp(-sqr((m+8.)/6.));
    let long_fold=cos(3.*a+.23*sin(.6*s)-3.*v.z);
    let stress=(.5+.5*long_fold);
    let pad=stress*stress*(.34+shoulder*.11)-.15;
    let drift=style.x*smoothstep(-3.,11.,s)*(.122*sin(2.*a+.38)+.052*cos(3.*a));
    let turn=wattle*(.092*tongue.x-.105*tongue.y-.031*tongue.z);
    let blade_tip=lower_tip(a-v.z);
    let bloom=open*smoothstep(-1.,6.3,s);
    let bevel=-.145*carve.x*blade_tip*sin(2.81*(a-v.z+1.91));
    let arc_turn=carve.y*tongue.y*(.064+.148*sin(3.*(a-v.z-1.88)));
    let angle=a+select(.13*sin(.09*s),0.,stage_settings().x>5.5)+.12*u+drift+turn+bloom*(bevel+arc_turn);
    var radial=b.across*cos(angle)+b.front*sin(angle);
    let flex=smoothstep(-3.,max(5.,edge),s);
    let shield=pow(.5+.5*cos(5.*a+.21*sin(s*.3)-.1),4.);
    let rings=growth_front(a,s,vec4f(c.x,form.y,carve.w,shape.w),style.z,ring_settings());
    let phase=rings.x;
    let w=rings.y;
    // A long sloping step with a short, worn undercut at its base.
    let crest=.5+.5*cos(w-.33*sin(w+.72));
    let overlap=.21*smoothstep(.13,.49,crest)-.177*pow(1.-crest,3.)-.054;
    let steps=c.y*(.143*crest-.13*pow(1.-crest,2.))*(1.+c.x*.41*sin(4.*a+.45*s));
    let base_steps=(steps*(1.-.88*soft)+armour*overlap*(.47+.53*shield))*(1.-smoothstep(-2.,7.,s));
    let density=mix(.71+.164*sin(2.7*phase+1.75*sin(3.*a))+.125*sin(.8*phase+5.*a),.888,carve.w);
    let ledge=.5+.5*cos(w+.54*sin(w+.51));
    let blade=.235*ledge-.107*pow(1.-ledge,6.)-.041;
    // Broken plates lose relief without increasing the joint's axial
    // slip. Using the same gain on the slip can turn a worn edge over.
    let annulus=mix(base_steps,plates*blade*density,saturate(plates))*rings.w;
    let land=screw_ridge(a,s);
    // Keep the short overlapping plates under the long load-bearing ridges.
    let plating_gain=select(.16,1.12,stage_settings().x>6.5);
    let corrugation=mix(annulus,land.x+plating_gain*annulus,land.w);
    let ribs=.16*cos(3.*(a-v.z)+.17*s)+.06*sin(7.*a+.09*s);
    let width=8.*mix(form.x,1.,smoothstep(-29.,-1.,m));
    let trunk=width+.52*cos(.19*m+.65);
    let tail=1.-smoothstep(-19.,-5.,m);
    let axial=mix(neck_wear(),1.,smoothstep(-1.,4.,s));
    let bones=c.x*(axial*(.83*band+pad+abrasion+seam*.24)*(1.-.61*carve.w)+.62*shoulder-.52*tail);
    let flare=c.z*(1.4*smoothstep(.64,1.,flex)-.7*smoothstep(.18,.72,flex))*smoothstep(0.,.75,v.x);
    let muscle=(.61*soft*cos(3.*a-.08*s)+armour*(.45*shield-.18))*(1.-smoothstep(-6.,3.,s));
    let pull=style.x*flex*flex*(.77*cos(a-.29)+.35*sin(4.*a+.28))*smoothstep(.1,.72,v.x);
    let swell=1.17*exp(-sqr((m+13.9)/7.63))-.63*exp(-sqr((m+2.)/5.7))-.67*tail;
    let haunch=carve.z*swell;
    let tips=bloom*(carve.x*blade_tip*(.26-1.36*exp(-sqr(depth/1.77)))
        +carve.y*(.49*tongue.x-1.32*tongue.y)*exp(-sqr(depth/2.64)));
    let paddle={{PROPORTIONS}}().w*bloom;
    let basin=cos(3.*(a-v.z)+.116);
    let cup=paddle*(1.26*basin-.984*exp(-sqr(depth/1.951))*(.76+.24*basin));
    let r=trunk+ribs+bones+swallow+flex*(mix(-6.55,2.7,v.x)+lag)+flare+.48*u*cos(3.*(a-v.z))+muscle+pull+haunch+tips+cup;
    let thick=mix(1.24,.39,smoothstep(-3.,edge,s))+c.x*axial*(.078*sin(a*14.+s)+.058*cos(28.*a)+.11*stress);
    // The recess just behind the rim terminates at a second gripping fold.
    let inset=edge-s-1.69-.23*sin(5.*a)-.06*cos(17.*a);
    let grip=c.x*(.32*exp(-sqr(inset/.43))-.14*exp(-sqr((inset-.54)/.25)));
    let folds=rugae(a,s,depth,v.z);
    let flap=crescent(a,s,depth,v.z);
    let hood=hood_settings();
    let brim=hood_at(a,s,depth,v.z,hood);
    let soft_edge=open*smoothstep(.0,.95,-side);
    let overlap_hood=saturate(hood.y)*brim.back;
    let inside=shape.z*smoothstep(.0,.95,-side)*open;
    let round=.135*cos(4.6*s+.9*sin(3.*a)+2.6*c.x*seam+.41*sin(12.*a+.34*s))+.056*cos(23.*a+s*.24)+c.x*.1*band-grip;
    let flesh=.07-.152*folds.ridge+.039*folds.sulcus-.39*folds.pad-.76*folds.hood-.09*grip;
    var lining=mix(round,flesh,saturate(style.y))-.27*clamp(style.y-1.,0.,.5)*folds.hood;
    if style.y>1.5 && side<0. {
        let fan=palatal_fan(a-v.z,s,depth);
        lining-=(style.y-1.5)*soft_edge*dot(fan,vec3f(.71,.47,-.12));
    }
    let seam_in=inside*(-1.1*flap.ridge+.22*flap.groove+.063*flap.cuts);
    let underside=.33*brim.back+.718*brim.shelf+.37*brim.edge-.12*brim.shade-.105*brim.seam;
    let ribs_in=hood.w*(.192*brim.cut-.319*brim.pad);
    let surface=mix(lining,corrugation,side*.5+.5)+seam_in;
    let dent=(surface*(1.-.78*overlap_hood*soft_edge)+soft_edge*(ribs_in-hood.y*underside))*smoothstep(.05,1.25,depth);
    let pinch=style.w*(.073*sin(9.*a+.6)-.132*scar(a,s));
    let lip=(.22+c.x*(.11*sin(7.*a)+.068*sin(18.*a))+pinch)*exp(-sqr(depth/.68))-.13*c.x*exp(-sqr((depth-1.05)/.33));
    let root=select(smoothstep(-18.,-8.,s),1.,side>0.);
    let keel=.26*exp(-sqr(sin(1.5*(a-v.z)+.13)*5.))*smoothstep(-2.,6.,s);
    let roll_flesh=wattle*(.38+.247*tongue.y-.081*tongue.x+.12*cos(5.*a+.6));
    // Thin both sides of the rolled edge together. A bevel applied to
    // the outer chart alone makes a slit where the return turns under.
    let taper=bloom*(.67*carve.x*blade_tip+.39*carve.y*tongue.y)*exp(-sqr(depth/2.38));
    let edge_thickness=max(.155,max(.21,thick+lip+roll_flesh)*(1.-taper)*(1.+.343*paddle*exp(-sqr(depth/1.27))));
    let tucked=wattle*open*dot(tongue,vec3f(-1.31,-1.44,.41));
    var radius=max(.01,(r+tucked+side*edge_thickness+dent+keel)*root);
    let hook={{HOOK}}();
    if (hook.x>0. || hook.y>0.) && depth<3.8 && bloom>0. {
        // A broader roll should not also make the tip longer. Grow the
        // two radii separately and keep the old axial semi-axis below.
        // Interpolating in cos(t) keeps a tangent at either join.
        let tip=smoothstep(cos(.692),cos(.12),cos(a-v.z+1.91));
        let growth=tip*bloom*(1.-smoothstep(0.,3.8,depth));
        radius+=growth*mix(-hook.y,hook.x,.5+.5*side);
    }
    let body=body_settings();
    if s<0. && any(body.xyw!=vec3f(0.)) {
        let inlet=approach_frame(station-2.5,pose.index).axis;
        let outlet=approach_frame(station+2.5,pose.index).axis;
        let bend=length(outlet-inlet)*.2;
        let flare_m=body.w*exp(-sqr((m+13.)/8.35));
        // Use one factor around the whole ring. Limiting each spoke
        // separately would change the enclosed area in a tight bend.
        let outer=width+3.24+max(0.,flare_m);
        let room=1.-smoothstep(.55,.858,bend*outer*section_scale);
        let blend=room*(1.-smoothstep(-8.4,0.,s));
        let wind=body.z*smoothstep(0.,32.,-s);
        let axes=vec2f(.12+wind,rest_valves().z+wind);
        let pair=ovalize(angle,body.xy*blend,axes);
        radial=b.across*cos(pair.x)+b.front*sin(pair.x);
        radius=max(.01,(radius+root*blend*flare_m)*pair.y);
    }
    radius+=brace(time)*{{BRACING}}().y*smoothstep(-3.6,2.6,s)*root;
    radius*=section_scale*(1.-.30*fold_load(pose)*smoothstep(.57,1.,flex));
    // An offset tube has only 1 - radius * curvature metres of axial
    // room per metre on the centreline. A fixed overhang reverses the
    // order of the rings on the inside of the strike. Measure the actual
    // turn on this side, including the bank and the travelling bend.
    var overlap_shift=0.;
    if plates>0. && side>.12 {
        let tangent_before=approach_frame(station-.69,pose.index).axis;
        let tangent_after=approach_frame(station+.69,pose.index).axis;
        let k=(tangent_after-tangent_before)/1.38;
        let curvature=dot(k,radial);
        let extent=select((r+edge_thickness)*section_scale,radius,any(body.xyw!=vec3f(0.)) && s<0.);
        let room=saturate(1.-max(7.,extent)*curvature)*min(1.,stroke.y);
        overlap_shift=.066*min(rings.z,1.78)*sin(w)*saturate(plates)*density*room;
        let rigidity={{SPAN}}().w*saturate(1.6*plates)*(1.-smoothstep(-3.5,.25,s));
        if rigidity>0. {
            // A single pair of reciprocal scales for the entire section
            // keeps the enclosed area. Fitting each crest independently
            // would also squeeze the relief into the neutral plane.
            let normal=k-b.axis*dot(k,b.axis);
            let k2=dot(normal,normal);
            let bend_axis=normal*inverseSqrt(max(1.e-10,k2));
            let eta2=k2*sqr((width+1.45)*section_scale);
            let sx=mix(1.,sqrt(sqrt(1.+.23*eta2+sqr(eta2/.68))),rigidity*{{BRACING}}().w);
            let dir=radial*sx+bend_axis*dot(radial,bend_axis)*(1./sx-sx);
            radius*=length(dir);
            radial=normalize(dir);
            // On the outer bend spend the extra length in the recess
            // between plates. On the inside leave enough room for that
            // joint to close. The seam slope is at most 1.5 times the
            // crest slope for this two-term profile.
            let jac=max(.12,1.-dot(k,radial)*radius)*stroke.y;
            let balance={{BRACING}}().z;
            let amp=clamp(.86*balance*(1.-jac),-.72*jac,max(0.,.525*(jac-.15)));
            let crest_wave=1.25*(sin(w+.16)-.10*sin(2.*w+.32));
            overlap_shift=mix(overlap_shift,amp*rings.z*crest_wave/TAU,rigidity*min(balance*4.,1.));
        }
    }
    // Circumferential sockets can slide against one another. A continuous
    // thread cannot, so taper out the annular joint displacement under it.
    let advance=.48*inside*flap.ridge*(1.-overlap_hood)+overlap_shift*(1.-land.w)*smoothstep(.12,1.,side);
    let softness={{ARCH_SUPPORT}}().z;
    if softness>0. && soft_edge>0. && brim.shelf>0. {
        // Apply the extra bend after scaling. A thin free edge never
        // inherits the motion of the heavier recessed fold below it.
        let shift=shelf_lag(a-v.z,radial,time);
        let weight=soft_edge*saturate(hood.y)*(.6*brim.shelf+.4*brim.edge);
        radius=max(.01,radius+softness*weight*shift);
    }
    // The taper meets the axis at a round pole. A smoothstep to a
    // point left a needle silhouetted against the sky for several seconds.
    let taper_back=saturate(1.-(s+settings.x)/27.);
    let tail_mask=select(1.,sqrt(max(0.,1.-taper_back*taper_back)),stage_settings().x>4.5);
    var p=b.p+radial*(radius*tail_mask)+b.axis*(cap*edge_thickness+advance*tail_mask)
        +follow_tip(a-v.z,s,edge,open,b.axis,time);
    let peak={{SHELL_WEAR}}().y;
    let scutes={{SCUTES}}();
    if (peak>0. || scutes>0.) && root>0. {
        // Displace through the turn of the lip. Moving the outside alone
        // would leave a step at the join. Keep room in a closing cleft
        // and taper the same field to zero at the two poles.
        let strata=mantle_layers(vec2f(49.152*(a/TAU),rest_m));
        let mouth=smoothstep(5.8,9.,rest_m);
        let squeeze=mix(1.,.41+.28*open,mouth);
        // The deployment cubic can compress a 50 cm cell to 7 cm
        // near a cleft. Scale height by the square of the local axial
        // stretch to preserve curvature. The semicircle keeps full
        // relief, and corresponding stations get equal attenuation.
        let label=min(rest_m,18.+.66*.5*TAU-rest_m);
        let u_axial=saturate((label+6.)/15.);
        let stretch=saturate(1.+(edge-9.)*.4*u_axial*(1.-u_axial));
        let z=peak*strata.x*squeeze*tail_mask*root*stretch*stretch;
        p+=z*(side*radial+cap*b.axis);
        if scutes>0. && rest_m<12.592201 {
            let plate=scute_profile(vec2f(49.152*(a/TAU),rest_m));
            let amount=scutes*tail_mask*root*stretch*stretch;
            if rest_m<5.2 {
                p+=radial*(amount*plate.x);
            }else{
                // Cut into the rounded return itself. Leave the socket
                // centres fixed and shorten both faces of a notch. The
                // surviving radius includes the older, finer displacement.
                let free=amount*smoothstep(1.7,5.5,edge)*(.37+.63*open);
                let r0=max(0.,edge_thickness+z);
                let width=clamp(plate.x,-.31*r0,.72*r0);
                let length_m=min(.61,.49*r0)*(.57*plate.w+.68*plate.y-plate.z);
                // Flatten both faces towards the free corner. For each
                // semiaxis t -> t*(1+k*(1-t²)) is monotone for k<.5.
                let corner=.31*plate.w*min(1.,r0);
                p+=free*(side*(width+corner*cap*cap)*radial
                         +cap*(length_m+corner*side*side)*b.axis);
            }
        }
    }
    let fan={{SPAN}}();
    if any(fan.xy!=vec2f(0.)) && open>0. && s> -9. {
        // A rolled edge doubles back through the same chart station.
        // Spread the finished tissue at its physical height. Using s
        // for this shift folded small faces at the return of the lip.
        let base=approach_frame(settings.x,pose.index);
        let rel=p-base.p;
        let h=dot(rel,base.axis);
        if h> -8. {
            // A triangle at a cleft can span a metre on one side and
            // only 12 cm on the other. Finish opening below the cleft
            // and let the tip return over twice the original distance.
            let share=open*smoothstep(-9.,-3.,s)*smoothstep(-8.,-1.,h)
                *(1.-fan.z*smoothstep(9.,21.,h));
            let axis=v.z+.096+.36*(.13*sin(.09*h)+.12*smoothstep(-3.,12.,h));
            let r=vec2f(dot(rel,base.across),dot(rel,base.front));
            let delta=spread_sector(r,axis,share*fan.x,share*fan.y)-r;
            p+=base.across*delta.x+base.front*delta.y;
        }
    }
    let crown=mix(mix(crest,ledge,saturate(plates)),land.y,land.w);
    return Node(vec4f(p,side),vec4f(a,s,depth,crown));
}
fn mantle(turn:f32,y:f32,pose:Pose)->Node {
    let a=TAU*turn;
    let edge=cleft(a,pose);
    // Keep the angular neighbours at the same station on the trunk.
    // Carrying the shear from the cut edge down the neck made the normal
    // stencil span half a fold, producing a checkerboard in raking light.
    if y<400. {
        // Keep a buried tail when the head passes the second opening.
        // Only redistribute samples on the uncut part of the chart.
        let original=mix(-55.,9.,y/400.);
        // Row 85 is the lower boundary of the wet grit chart. Moving
        // those samples would let a marked rivulet slide under its grit.
        let tunnel=({{PROPORTIONS}}().y-7.)*(1.-smoothstep(0.,85.,y));
        // Spend the existing buried approach before extending the chart.
        // Adding all travel after metre 48 stretched the visible rear rings.
        let spare=48.+({{PROPORTIONS}}().y-7.);
        let rear=original-max(0.,pose.arc.x-spare)*(1.-smoothstep(0.,85.,y))-tunnel;
        let q=select(rear,mix(-pose.arc.x,9.,y/400.),stage_settings().x>4.5);
        let s=q+(edge-9.)*smoothstep(-6.,9.,q);
        return tissue_at(a,s,edge,1.,0.,pose,q);
    }
    // A single sheet turns back through a semicircle into the gullet.
    if y<=416. {
        let t=(y-400.)*TAU/32.;
        return tissue_at(a,edge,edge,cos(t),sin(t),pose,9.+.66*t);
    }
    let q=mix(9.,-18.,(y-416.)/160.);
    return tissue_at(a,q+(edge-9.)*smoothstep(-6.,9.,q),edge,-1.,0.,pose,18.+.66*.5*TAU-q);
}
fn inner_station(y:u32,edge:vec2f)->vec2f {
    let q=9.-.16875*f32(y-416u);
    return vec2f(q)+(edge-9.)*smoothstep(-6.,9.,q);
}
fn seat_plate(turn:f32,slot:f32,pose:Pose)->Node {
    let column=240.*fract(turn);
    let x=min(239.,floor(column));
    let u=column-x;
    let a=vec2f(x,x+1.)/240.;
    let edge=vec2f(cleft(TAU*a.x,pose),cleft(TAU*a.y,pose));
    let lip=mix(edge.x,edge.y,u);
    let s=min(lip,slot);
    let w=vec2f(1.-u,u);
    var top=416u;
    var base=576u;
    for(var k=0;k<8;k++){
        let j=(top+base)/2u;
        if dot(w,inner_station(j,edge))>s {top=j;}else{base=j;}
    }
    let high=inner_station(top,edge);
    let low=inner_station(base,edge);
    // Invert the diagonal using its station, not its vertical fraction.
    // The cleft can make one side of a cell much longer than the other.
    let second=s<mix(low.x,high.y,u);
    let d=select((dot(w,high)-s)/(high.x-low.x),(s-dot(w,low))/(high.y-low.y),second);
    let t=saturate(d);
    let v=select(u,1.-u,second);
    let weights=vec3f(max(0.,1.-v-t),v,t);
    var point=vec3f(0.);
    for(var k=0u;k<3u;k++){
        let right=(k==1u)!=second;
        let down=(k==2u)!=second;
        let corner=mantle(a[u32(right)],f32(select(top,base,down)),pose);
        point+=weights[k]*corner.pos.xyz;
    }
    return Node(vec4f(point,-2.),vec4f(TAU*turn,s,lip-s,0.));
}
fn cut_plate(i:u32,x:f32,y:f32,pose:Pose,row:f32,number:f32,chip:f32,lean:f32)->Node {
    let form=generation();
    let profile=dentition();
    let centre=number+.5*row+.026*chip;
    let angle=TAU*centre/48.;
    let point=2.*x-1.;
    let corner=(sqrt(point*point+.046)-.21447611)/.80826532;
    let length_y=1.-mix(.1194*point*point,.59*corner,form.x);
    let v=y*length_y;
    let sweep=form.y*sin(3.*(angle-pose.jaw.z)+.49);
    let width=.965*mix(1.,profile.z,v);
    let u=(x-.5)*width+(lean+sweep)*v;
    // Keep the pitch, taper and the station affine in v. A quadratic
    // sweep can invert the end triangle on a sharply tapered plate.
    let half_pitch=TAU/96.;
    let edge=mix(cleft(angle-half_pitch,pose),cleft(angle+half_pitch,pose),u+.5);
    let drift=.069*sin(5.*angle+.173)+.034*chip;
    let socket=.61*edge-1.12-profile.x*(1.+.048*edge)+drift;
    let deep=select(0.,1.,stage_settings().x>5.5);
    let bite=.896+.045*cos(f32(i)*1.73)+.082*lean+deep*(.34+.16*chip);
    return seat_plate((centre+u)/48.,socket-(.655+.49*deep)*row-bite*v,pose);
}
fn bent_plate(i:u32,x:f32,y:f32,pose:Pose,row:f32,number:f32,chip:f32,lean:f32)->Node {
    let profile=dentition();
    let width=mix(.965,.965*profile.z,smoothstep(.18,1.,y));
    let turn=(number+.5*row+.026*chip+lean*y+(x-.5)*width)/48.;
    let a=TAU*turn;
    let edge=cleft(a,pose);
    let crown=1.-sqr(2.*x-1.);
    let drift=.069*sin(5.*a+.173)+.034*chip;
    let socket=.61*edge-1.12-profile.x*(1.+.048*edge)+drift;
    let bite=.789+.107*crown+.045*cos(f32(i)*1.73)+.082*lean;
    let s=socket-.655*row-bite*y;
    return seat_plate(turn,s,pose);
}
fn flat_plate(i:u32,x:f32,y:f32,pose:Pose)->Node {
    let profile=dentition();
    let form=generation();
    let row=f32(i/48u);
    let number=f32(i%48u);
    let chip=sin(7.23*f32(i)+.41);
    let lean=.042*sin(1.51*number+row)+.032*chip;
    var seat:Node;
    if form.x>=0. {
        seat=cut_plate(i,x,y,pose,row,number,chip,lean);
    }else{
        seat=bent_plate(i,x,y,pose,row,number,chip,lean);
    }
    let slide=tip_displacement(seat.uv.x,seat.uv.y,seat.uv.y+seat.uv.z,pose);
    let b=approach_frame(seat.uv.y+pose.arc.x+slide,pose.index);
    let radial=normalize(seat.pos.xyz-b.p);
    // Close every edge under the gum. At the last interval the swept
    // crown folds sharply back, leaving no upright, paper-thin free end.
    let rim=smoothstep(0.,.17,min(x,1.-x))*smoothstep(0.,.32,y)*(1.-smoothstep(.89,1.,y));
    let scale=(1.-.08*row)*(1.+.096*chip);
    let swept=select(0.,.45*y*y*(.85+.15*chip),stage_settings().x>5.5);
    let height=(.058+.111*y+swept)*scale*profile.y;
    let deployed=tooth_phase(row,number,form.w).y;
    let relief=mix(-.054,height,rim*mix(1.,deployed,form.z))-.17*(1.-smoothstep(0.,.22,profile.y));
    return Node(vec4f(seat.pos.xyz-radial*relief,-2.),vec4f(seat.uv.xyz,y));
}
fn comb(i:u32,x:f32,y:f32,pose:Pose)->Node {
    if dentition().x>=0. {return flat_plate(i,x,y,pose);}
    let row=f32(i/48u);
    let drift=sin(7.21*f32(i));
    let turn=(f32(i%48u)+.5*row+.062*drift+.109*drift*y)/48.;
    let fraction=mix(1.,dentition().z,smoothstep(.09,1.,y));
    let a=TAU*(turn+(x-.5)*.019*fraction);
    let edge=cleft(a,pose);
    let arc=.14*dentition().z*(1.-sqr(2.*x-1.));
    let s=edge*.61-1.12-row*.91-y*(.96+.091*cos(f32(i)*3.7)+arc);
    let panel=tissue(a,s,edge,-1.,0.,pose);
    let b=approach_frame(s+pose.arc.x+tip_displacement(a,s,edge,pose),pose.index);
    let n=normalize(panel.pos.xyz-b.p);
    let shoulder=smoothstep(.0,.20,x)*(1.-smoothstep(.80,1.,x));
    let h=form_settings().w*(.084+.182*y)*(.21+.79*shoulder)*smoothstep(0.,.36,y)*(1.+.14*drift);
    // At zero lift send the whole patch behind the lining. The chord of a
    // sampled tooth can otherwise peek through a high-curvature fold.
    return Node(vec4f(panel.pos.xyz-n*(h-mix(.35,.035,smoothstep(.0,.16,form_settings().w))),-2.),vec4f(a,s,edge-s,y));
}
fn animal_vertex(i:u32,pose:Pose)->Node {
    if i<139057u {return mantle(f32(i%241u)/240.,f32(i/241u),pose);}
    let j=i-139057u;
    return comb(j/81u,f32(j%9u)/8.,f32((j/9u)%9u)/8.,pose);
}
