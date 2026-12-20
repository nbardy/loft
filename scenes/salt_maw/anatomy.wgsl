const TAU=6.28318530718;
fn sqr(x:f32)->f32 {return x*x;}
fn cleft(a:f32)->f32 {
    let v=valve_settings();
    let phase=a-v.z+.084*sin(a+.61)+.042*sin(2.*a-.23);
    let arch=pow(saturate(.5+.5*cos(3.*phase)),v.w);
    let c=features();
    let time=muscle_time();
    let ragged=.24*sin(13.*a+2.*sin(7.*a))+.15*cos(29.*a)+.12*sin(42.*a+1.7);
    let lift=smoothstep(1.46,3.82,time)-smoothstep(7.1,9.18,time);
    let follow=c.w*lift*(.53*cos(a-2.*time)+.3*cos(2.*a+.9*time));
    return 1.2+v.y*arch*(1.+form_settings().z*cos(a-v.z))+1.33*c.x*ragged+arch*follow;
}
fn tissue(a:f32,s:f32,edge:f32,side:f32,cap:f32)->Node {
    let settings=arc_settings();
    let form=form_settings();
    let v=valve_settings();
    let b=burrow_frame(s+settings.x);
    let c=features();
    let time=muscle_time();
    let u=smoothstep(-3.,12.,s);
    // The raised area travels down the animal after the bite. At a fixed
    // material station the narrow contraction follows the wider bolus.
    let wave=s+10.4*(time-9.0);
    let swallow=c.w*(1.-smoothstep(0.,5.,s))*(1.35*exp(-sqr(wave/5.1))-.65*exp(-sqr((wave-6.)/3.1)));
    let lag=c.w*smoothstep(1.48,3.,time)*(.39*sin(2.91*time-1.5*cos(a-v.z))+.18*sin(5.1*time-a));
    let band=.145*cos(4.*a+.31*s)+.037*sin(9.*a-.43*s)+.019*cos(17.*a-.38*s);
    let seam=.057*sin(2.7*s+.82*sin(7.*a))+.085*cos(.77*s+4.*a)+.027*sin(13.*a-1.8*s);
    let abrasion=.018*sin(31.*a+.26*s+.8*sin(.62*s))+.008*cos(62.*a+.48*s);
    let shoulder=exp(-sqr((s+8.)/6.));
    let long_fold=cos(3.*a+.23*sin(.6*s)-3.*v.z);
    let stress=(.5+.5*long_fold);
    let pad=stress*stress*(.34+shoulder*.11)-.15;
    let angle=a+.13*sin(.09*s)+.12*u;
    let radial=b.across*cos(angle)+b.front*sin(angle);
    let flex=smoothstep(-3.,max(5.,edge),s);
    let phase=(s+c.x*seam+.37*sin(2.*a+.19*s)+.22*sin(a-.11*s)+.07*sin(5.*a+.45*s)+.29*sin(.34*s))/form.y;
    let w=TAU*phase+c.x*.52;
    // A long sloping step with a short, worn undercut at its base.
    let crest=.5+.5*cos(w-.33*sin(w+.72));
    let corrugation=c.y*(.143*crest-.13*pow(1.-crest,2.))*(1.+c.x*.41*sin(4.*a+.45*s))*(1.-smoothstep(-2.,7.,s));
    let ribs=.16*cos(3.*(a-v.z)+.17*s)+.06*sin(7.*a+.09*s);
    let trunk=8.*mix(form.x,1.,smoothstep(-29.,-1.,s))+.52*cos(.19*s+.65);
    let tail=1.-smoothstep(-19.,-5.,s);
    let bones=c.x*(.83*band+pad+abrasion+seam*.24+.62*shoulder-.52*tail);
    let flare=c.z*(1.4*smoothstep(.64,1.,flex)-.7*smoothstep(.18,.72,flex))*smoothstep(0.,.75,v.x);
    let r=trunk+ribs+bones+swallow+flex*(mix(-6.55,2.7,v.x)+lag)+flare+.48*u*cos(3.*(a-v.z));
    let thick=mix(1.24,.39,smoothstep(-3.,edge,s))+c.x*(.078*sin(a*14.+s)+.058*cos(28.*a)+.11*stress);
    // The recess just behind the rim terminates at a second gripping fold.
    let inset=edge-s-1.69-.23*sin(5.*a)-.06*cos(17.*a);
    let grip=c.x*(.32*exp(-sqr(inset/.43))-.14*exp(-sqr((inset-.54)/.25)));
    let lining=.135*cos(4.6*s+.9*sin(3.*a)+2.6*c.x*seam+.41*sin(12.*a+.34*s))+.056*cos(23.*a+s*.24)+c.x*.1*band-grip;
    let depth=edge-s;
    let dent=mix(lining,corrugation,side*.5+.5)*smoothstep(.05,1.25,depth);
    let lip=(.22+c.x*(.11*sin(7.*a)+.068*sin(18.*a)))*exp(-sqr(depth/.68))-.13*c.x*exp(-sqr((depth-1.05)/.33));
    let root=select(smoothstep(-18.,-8.,s),1.,side>0.);
    let keel=.26*exp(-sqr(sin(1.5*(a-v.z)+.13)*5.))*smoothstep(-2.,6.,s);
    let radius=max(.01,(r+side*(thick+lip)+dent+keel)*root);
    let p=b.p+radial*radius+b.axis*cap*(thick+lip);
    return Node(vec4f(p,side),vec4f(a,s,depth,crest));
}
fn mantle(turn:f32,y:f32)->Node {
    let a=TAU*turn;
    let edge=cleft(a);
    // Keep the angular neighbours at the same station on the trunk.
    // Carrying the shear from the cut edge down the neck made the normal
    // stencil span half a fold, producing a checkerboard in raking light.
    if y<400. {
        let q=mix(-55.,9.,y/400.);
        let s=q+(edge-9.)*smoothstep(-6.,9.,q);
        return tissue(a,s,edge,1.,0.);
    }
    // A single sheet turns back through a semicircle into the gullet.
    if y<=416. {
        let t=(y-400.)*TAU/32.;
        return tissue(a,edge,edge,cos(t),sin(t));
    }
    let q=mix(9.,-18.,(y-416.)/160.);
    return tissue(a,q+(edge-9.)*smoothstep(-6.,9.,q),edge,-1.,0.);
}
fn comb(i:u32,x:f32,y:f32)->Node {
    let row=f32(i/48u);
    let drift=sin(7.21*f32(i));
    let turn=(f32(i%48u)+.5*row+.062*drift+.109*drift*y)/48.;
    let a=TAU*(turn+(x-.5)*.019*(1.-.86*smoothstep(.09,1.16,y)));
    let edge=cleft(a);
    let s=edge*.61-1.12-row*.91-y*(1.02+.091*cos(f32(i)*3.7));
    let panel=tissue(a,s,edge,-1.,0.);
    let ar=arc_settings();
    let b=burrow_frame(s+ar.x);
    let n=normalize(panel.pos.xyz-b.p);
    let shoulder=smoothstep(.0,.20,x)*(1.-smoothstep(.80,1.,x));
    let h=form_settings().w*(.094+.202*y)*(.21+.79*shoulder)*smoothstep(0.,.36,y)*(1.+.14*drift);
    // At zero lift send the whole patch behind the lining. The chord of a
    // sampled tooth can otherwise peek through a high-curvature fold.
    return Node(vec4f(panel.pos.xyz-n*(h-mix(.35,.035,smoothstep(.0,.16,form_settings().w))),-2.),vec4f(a,s,edge-s,y));
}
