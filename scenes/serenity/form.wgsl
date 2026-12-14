// The still study leaves the flight controls at WGSL's zero initialization.
var<private> burn:vec4f; // seconds, opening, chamber heat, thrust
var<private> chromeAmount:f32;
var<private> flyPressure:f32;
var<private> emberLight:vec4f; // escaped light centroid and radiant weight
var<private> flyLight:array<f32,8>; // one response per vent, starting at +X

// Plan origin at mid-length, turbines parallel to Z. One unit is 100 px on study 072.
fn ring(p:vec3f,r:f32,a:f32,b:f32)->f32 {
    let d=abs(vec2f(length(p.xy)-r,p.z))-vec2f(a,b);
    return min(max(d.x,d.y),0.)+length(max(d,vec2f(0)));
}
fn lathe(p:vec3f,r:f32,h:f32,c:f32)->f32 {
    let d=vec2f(length(p.xy)-r,abs(p.z)-h)+c;
    return min(max(d.x,d.y),0.)+length(max(d,vec2f(0)))-c;
}
fn octagon(v:vec2f,r:vec2f,k:f32)->f32 {
    let a=abs(v)-r;
    return max(max(a.x,a.y),.707107*(a.x+a.y+k));
}
fn podLocal(s:vec3f)->vec3f {return s-vec3f(1.214+sculpt().y*.11,-.033,.039);}
// The front of a pod is an annular intake. The stator and its hub sit well
// behind the mouth. Keep the skin on two darker, slightly offset sleeves.
fn pod(q:vec3f)->vec2f {
    let z=q.z;
    let r=length(q.xy);
    let a=atan2(q.y,q.x);
    let uv=rot(q.xy,-round(a*2.546479)*.3926991);
    let cap=vec3f(r-.086,z-.274,0.);
    var h=vec2f(max(max(length(cap.xy*vec2f(1.,.587))-.138,.107-r),max(.251-z,z-.514)),1.);
    let rr=.224+.013*(.25-z);
    h=nearPart(h,lathe(q-vec3f(0,0,.099),rr,.175,.008),2.);
    h=nearPart(h,lathe(q+vec3f(0,0,.193),.224,.129,.012),2.);
    h=nearPart(h,ring(q-vec3f(0,0,.078),rr+.005,.012,.164),1.);
    h=nearPart(h,ring(q+vec3f(0,0,.203),.231,.008,.105),2.);
    h=nearPart(h,ring(q-vec3f(0,0,.246),.23,.008,.006),4.);
    h=nearPart(h,ring(q+vec3f(0,0,.099),.232,.01,.004),3.);
    h=nearPart(h,ring(q-vec3f(0,0,.502),.111,.008,.012),3.);
    h=nearPart(h,ring(q-vec3f(0,0,.514),.111,.005,.004),4.);
    let vanes=rot(q.xy,-round(a*4.456338)*.2243995);
    h=nearPart(h,lathe(q-vec3f(0,0,.359),.115,.008,.003),3.);
    h=nearPart(h,rect3(vec3f(vanes.x-.068,vanes.y-.54*(z-.39),z-.39),vec3f(.042,.004,.016),.002),2.);
    h=nearPart(h,oval(q-vec3f(0,0,.375),vec3f(.034,.034,.043)),3.);
    h=nearPart(h,ring(q-vec3f(0,0,.42),.106,.004,.007),3.);
    // The outer cuff stops short of the exhaust petals.
    h=nearPart(h,lathe(q+vec3f(0,0,.382),.17,.089,.012),3.);
    h=nearPart(h,ring(q+vec3f(0,0,.43),.177,.016,.072),4.);
    h=nearPart(h,ring(q+vec3f(0,0,.467),.154,.008,.061),3.);
    h=nearPart(h,lathe(q+vec3f(0,0,.482),.144,.008,.005),8.);
    let petal=vec3f(vanes.x-.198-.086*(z+.45),vanes.y,z+.446);
    h=nearPart(h,rect3(petal,vec3f(.014,.02,.104-.66*abs(vanes.y)),.004),2.);
    h=nearPart(h,rect3(vec3f(uv.x-.196,uv.y,z+.329),vec3f(.017,.008,.028),.003),4.);
    let manifold=vec3f(uv.x-.238,uv.y,z+.278);
    h=nearPart(h,rect3(manifold,vec3f(.012,.028,.045),.006),2.);
    h=nearPart(h,rect3(manifold-vec3f(.009,0,0),vec3f(.008,.01,.035),.005),3.);
    h=nearPart(h,rect3(vec3f(uv.x-.246,uv.y,z+.076),vec3f(.006,.02,.009),.003),4.);
    h=nearPart(h,ring(q+vec3f(0,0,.164),.24,.004,.006),3.);
    h=nearPart(h,ring(q-vec3f(0,0,.236),.237,.004,.005),2.);
    // Twin raised ferrules capture the painted sleeve. The folded
    // coordinate produces two beads with one distance evaluation.
    h=nearPart(h,ring(vec3f(q.xy,abs(z-.017)-.029),rr+.017,.005,.003),2.);
    let seam=vec3f(uv.x-rr-.009,uv.y,z-.078);
    h=nearPart(h,rect3(seam,vec3f(.005,.003,.163),.002),2.);
    h=nearPart(h,rect3(q-vec3f(0,.242,.229),vec3f(.025,.008,.025),.005),3.);
    h=nearPart(h,oval(q-vec3f(0,.25,.226),vec3f(.012,.009,.014)),12.);
    return h;
}
// Roof in forward section. The glass, rails, sun visor and chin share a
// moving datum, so the cockpit stays intact as the neck height changes.
fn canopy(z:f32)->f32 {return .682-.729*max(z-1.692,0.)-.172*max(z-2.143,0.)-.93*max(1.694-z,0.);}
fn aperture(z:f32)->f32 {return .157-.203*(z-1.81);}
// Normal thickness in object space. The cuts below are measured on
// vertical and transverse axes, so project them before taking the slab.
const bridgeGlass=.008;
fn bridge(p:vec3f)->vec2f {
    let z=p.z;
    let cap=canopy(z);
    let lo=.122+.21*max(z-2.081,0.)+.079*max(1.946-z,0.);
    let girth=.307-.132*max(1.704-z,0.)-.414*max(z-1.802,0.);
    let width=girth-.416*max(p.y-.387+.20*max(z-1.794,0.),0.)-.47*max(.254-p.y,0.);
    let hull=max(-soft(width-p.x,min((cap-p.y)*.731,p.y-lo),.026),abs(z-1.918)-.39);
    let panel=p.y-cap;
    let window=max(p.x-aperture(z),abs(z-1.993)-.159);
    var h=vec2f(max(hull,-max(window,-panel-.041)),1.);
    let pane=abs(panel+.021)*inverseSqrt(1.+.729*.729)-.5*bridgeGlass;
    h=nearPart(h,max(window+.004,pane),6.);
    let jamb=vec3f(p.x-aperture(z)-.006,panel+.009,z-1.993);
    h=nearPart(h,rect3(jamb,vec3f(.014,.016,.163),.004),2.);
    let bar=vec3f(p.x,panel+.004,z-1.993);
    h=nearPart(h,rect3(bar,vec3f(.005,.015,.163),.002),2.);
    h=nearPart(h,rect3(vec3f(p.x,panel,abs(z-1.993)-.156),vec3f(aperture(z),.016,.009),.002),2.);
    h=nearPart(h,rect3(vec3f(p.x,panel,abs(z-1.993)-.094),vec3f(aperture(z),.012,.005),.002),4.);
    let bead=vec3f(p.x-aperture(z)-.017,panel-.011,z-1.991);
    h=nearPart(h,rect3(bead,vec3f(.005,.007,.169),.003),4.);
    // The seal lies outside the rebate. Project the sloping roof height
    // to normal distance before measuring the compression flange.
    let sill=vec3f(bead.x-.012,.735*(panel-.004),bead.z);
    h=nearPart(h,.78*rect3(sill,vec3f(.012,.004,.169),.002),2.);
    let service=vec3f(p.x,.735*(panel-.005),z-2.211);
    h=nearPart(h,.78*rect3(service,vec3f(.076,.004,.045),.003),1.);
    h=nearPart(h,.78*rect3(service-vec3f(0,.005,.016),vec3f(.024,.003,.01),.002),3.);
    let railZ=clamp(round((z-1.783)/.033),0.,4.);
    // The raked side lights follow the cheek facet, under the louvers.
    let side=vec3f((p.x-width)*inverseSqrt(1.+.416*.416+.4972*.4972),p.y-.492+.65*(z-1.8),z-1.866);
    let frameEdge=octagon(side.yz,vec2f(.05,.062),.016);
    h=nearPart(h,max(frameEdge,abs(side.x-.005)-.5*bridgeGlass),16.);
    h=nearPart(h,max(abs(frameEdge)-.005,abs(side.x-.007)-.006),3.);
    let louver=vec3f(side.x-.011,p.y-.499+.65*(z-1.8),z-1.783-.033*railZ);
    h=nearPart(h,rect3(louver,vec3f(.013,.069,.011),.005),2.);
    let crown=vec3f(p.x,p.y-.37,z-1.696);
    let a=atan2(crown.y,crown.x);
    let rib=rot(crown.xy,-round(a*7.639437)*.13089969);
    let rim=length(crown.xy)-.317+.55*abs(crown.z);
    h=nearPart(h,max(max(rim,abs(crown.z)-.061),.26-p.y),2.);
    let vane=rect3(vec3f(rib.x-.315+.443*abs(crown.z),rib.y,crown.z),vec3f(.016,.005,.066),.003);
    h=nearPart(h,max(max(.282-p.y,.156-p.x),vane),4.);
    // The raised visor clears the crown. A recessed plenum is visible
    // through the gap under its turned lip in a low approach.
    let visor=vec3f(p.x,.72*(panel-.023+.48*sq(p.x)),z-1.735);
    h=nearPart(h,.76*rect3(visor-vec3f(0,-.009,.016),vec3f(.177,.01,.06),.004),3.);
    h=nearPart(h,.76*rect3(visor,vec3f(.177,.006,.043),.004),2.);
    h=nearPart(h,.76*rect3(visor-vec3f(0,-.001,.071),vec3f(.176,.003,.006),.002),4.);
    // Separate short plates, running lights and the exposed cheek support.
    let chin=vec3f(p.x-.102+.379*(z-2.128),p.y-.238+.24*(z-2.139),z-2.141);
    h=nearPart(h,rail(p,vec3f(.192,.354,2.082),vec3f(.079,.211,2.281),.009,.004),2.);
    h=nearPart(h,rect3(vec3f(chin.x-.052,chin.y-.025,chin.z),vec3f(.009,.006,.099),.003),3.);
    let ch=vec3f(p.x-.25+.48*(z-1.93),p.y-.34+.34*(z-1.93),z-1.926);
    h=nearPart(h,rect3(ch,vec3f(.025,.008,.195),.004),2.);
    h=nearPart(h,rect3(ch-vec3f(.016,-.014,-.012),vec3f(.01,.007,.054),.003),13.);
    let runner=vec3f(p.x-.231+.456*(z-1.93),p.y-.235+.168*(z-1.93),z-1.967);
    h=nearPart(h,rect3(runner,vec3f(.043,.039,.139),.013),3.);
    h=nearPart(h,rect3(vec3f(runner.x-.034,abs(runner.y)-.043,runner.z),vec3f(.05,.006,.139-.31*runner.x),.003),2.);
    h=nearPart(h,rail(p,vec3f(.321,.205,1.854),vec3f(.14,.182,2.145),.009,.004),4.);
    h=nearPart(h,rail(p,vec3f(.307,.268,1.862),vec3f(.171,.197,2.085),.006,.005),2.);
    h=nearPart(h,rect3(vec3f(p.x,p.y-.201,z-2.295),vec3f(.074,.028,.006),.005),3.);
    return h;
}
// The registration plate and the taper must follow the same neck rise.
fn neckSection(z:f32)->vec2f {
    let t=clamp((z-.19)/1.46,0.,1.);
    return vec2f(t,.008+(.351+sculpt().x*.088)*t);
}
fn prow(p:vec3f)->vec2f {
    let z=p.z;
    let section=neckSection(z);
    let t=section.x;
    let lift=sculpt().x*.088;
    let y=section.y;
    let neck=vec3f(p.x,p.y-y,z);
    let w=.171+.209*sq(1.-t)+.111*sq(t);
    let hgt=.301-.103*t;
    var h=vec2f(max(octagon(neck.xy,vec2f(w,hgt),.144),abs(z-.92)-.747),1.);
    let dorsal=vec3f(p.x,neck.y-hgt,z-1.059);
    h=nearPart(h,rect3(dorsal,vec3f(.08,.018,.541),.015),2.);
    h=nearPart(h,rect3(vec3f(p.x,neck.y+.225,z-1.1),vec3f(.123,.122,.428),.043),2.);
    let bridgeP=p-vec3f(0,lift,0);
    let line=vec3f(p.x-.312+.097*(z-.8),neck.y+.078,z-.927);
    h=nearPart(h,rect3(line,vec3f(.028,.107-.079*abs(line.z),.308),.026),1.);
    h=nearPart(h,rect3(vec3f(line.x-.032,line.y,line.z-.122),vec3f(.007,.081,.121),.006),14.);
    // Flat outriggers under the windows end in a thin blue thermal panel.
    let panel=vec3f(p.x-.391+.044*line.z-.21*line.y,line.y+.011,line.z+.169);
    let fin=max(max(abs(panel.y)-.113,abs(panel.z)-.176),.6*abs(panel.y)-.137-panel.z*.523);
    h=nearPart(h,max(abs(panel.x)-.011,fin),3.);
    h=nearPart(h,max(abs(panel.x-.012)-.003,fin+.009),5.);
    h=nearPart(h,rail(bridgeP,vec3f(.341,.185,.678),vec3f(.302,.315,1.146),.012,.005),3.);
    h=nearPart(h,rect3(vec3f(p.x-.368,neck.y+.102,z-.74),vec3f(.032,.016,.102),.009),3.);
    let notch=max(abs(neck.y-.043)-.051,abs(z-.835)-.105);
    h=nearPart(h,max(abs(p.x-w-.008)-.011,notch),3.);
    h=nearPart(h,rail(p,vec3f(.122,.308,.487),vec3f(.104,.594+lift,1.595),.009,.007),2.);
    h=nearPart(h,rail(p,vec3f(.244,.219,.511),vec3f(.274,.411+lift,1.53),.011,.007),2.);
    let grating=vec3f(p.x-.149,neck.y-hgt+.079,z-.842);
    let slats=.034*clamp(round(grating.z/.034),-3.,3.);
    let slant=vec3f(grating.x,.71*(neck.y-hgt+p.x-w+.144),grating.z);
    h=nearPart(h,rect3(slant,vec3f(.031,.009,.118),.004),3.);
    h=nearPart(h,rect3(slant-vec3f(0,.011,slats),vec3f(.034,.008,.007),.004),2.);
    let collar=octagon(neck.xy,vec2f(w+.013,hgt+.013),.143);
    h=nearPart(h,max(collar,abs(z-.986)-.013),2.);
    h=nearPart(h,max(collar,abs(z-1.434)-.014),2.);
    let clampEdge=abs(abs(z-.925)-.305);
    h=nearPart(h,max(collar+.006,clampEdge-.006),2.);
    if z>1.34 {
        let m=bridge(bridgeP);
        h=nearPart(h,m.x,m.y);
    } else {
        let bounds=rect3(bridgeP-vec3f(0,.407,1.918),vec3f(.407,.31,.414),.0);
        h=nearPart(h,bounds,0.);
    }
    return h;
}
// The original bright slots lie on multiples of 45 degrees. The hinges
// are halfway BETWEEN them. Positive local z measures distance aft.
const journal=vec2f(.472,1.354);
const sectorPitch=.7853981634;
fn staveAxis(xy:vec2f)->f32 {
    return (floor(atan2(xy.y,xy.x)/sectorPitch)+.5)*sectorPitch;
}
// The spring bows in the radial direction before the journal turns.
// Undo the rotation first so the aft station is invariant under the shear.
const bowRate=3.14159265359/.84;
fn staveBow(t:f32)->f32 {
    return .1*flyPressure*sin(bowRate*clamp(t-journal.y,0.,.84));
}
fn closedStave(p:vec3f,axis:f32)->vec3f {
    let a=rot(p.xy,-axis);
    let rt=journal+rot(vec2f(a.x,-p.z)-journal,.79*burn.y);
    return vec3f(rt.x-staveBow(rt.y),a.y,rt.y);
}
fn lanternWidth(t:f32)->f32 {
    let u=clamp((t-1.354)/.845,0.,1.);
    return .472-.075*u-.264*u*u;
}
fn skidPlate(p:vec3f)->f32 {
    let t=-p.z;
    // Curl the tips toward the hinge centerline. Otherwise
    // a corner enters the next octant and follows a different rotation.
    let curl=smoothstep(1.9,2.33,t);
    let skid=vec3f(p.x-.218+.056*curl,p.y+.513-.235*sq(t-1.28),t-1.565);
    return rect3(skid,vec3f(.046-.017*curl,.034,.765),.019);
}
fn flyingCage(p:vec3f,folded:vec2f,width:f32)->vec2f {
    let t=-p.z;
    let r=length(p.xy);
    let axis=staveAxis(p.xy);
    let rest=closedStave(p,axis);
    let radius=length(rest.xy);
    let w=lanternWidth(rest.z);
    // Signed distance to the nearest vent center plane in the closed pose.
    // abs(folded.y) here would repeat the opposite stave inside the chamber.
    let side=.38268343*rest.x-.92387953*abs(rest.y);
    let shell=max(abs(radius-w+.014)-.014,abs(rest.z-1.75)-.403);
    var h=vec2f(-soft(-shell,side-.057,.009),21.);
    let liner=max(abs(radius-w+.027)-.0025,abs(rest.z-1.75)-.389);
    h=nearPart(h,max(liner,.056-side),23.);
    // Rectangular cuts in the nonorthogonal (radius, side, station)
    // chart have gradient norm at most sqrt(3+.714²) before the bow.
    // Keep their effective stride below one even on .76 shadow steps.
    let face=radius-w;
    let brace=vec3f(face,side-.062,rest.z-1.753);
    h=nearPart(h,.69*rect3(brace,vec3f(.009,.008,.382),.004),23.);
    let cheek=vec3f(face,side-.11,rest.z-1.613);
    h=nearPart(h,.69*rect3(cheek,vec3f(.009,.031,.097),.006),22.);
    // A copper return along both inner edges catches the light as the
    // cage opens. Leave the final taper bare where the two edges meet.
    let lip=vec3f(face+.027,side-.074,rest.z-1.732);
    h=nearPart(h,.69*rect3(lip,vec3f(.004,.009,.307),.003),24.);
    let belt=min(abs(rest.z-1.506),min(abs(rest.z-1.717),abs(rest.z-1.938)));
    h=nearPart(h,max(.066-side,max(abs(face)-.005,belt-.004)),22.);
    let ridge=vec3f(face,rest.y,rest.z-1.776);
    h=nearPart(h,max(.06-side,.69*rect3(ridge,vec3f(.007,.009,.319),.005)),22.);
    let cap=vec3f(face,rest.y,rest.z-1.594);
    h=nearPart(h,.69*rect3(cap,vec3f(.022,.027,.104),.008),22.);
    let slat=cap.z-.027*clamp(round((cap.z+.009)/.027),-2.,2.)+.009;
    h=nearPart(h,.59*rect3(vec3f(face-.026,rest.y,slat-.29*(face-.026)),vec3f(.008,.022,.005),.003),22.);
    // A pair of coolant returns share their support and travel with the
    // stave. Stop before the vent walls converge at the narrow end.
    let duct=vec3f(face-.006,abs(rest.y),rest.z-1.839);
    h=nearPart(h,.69*rect3(duct,vec3f(.006,.029,.095),.004),23.);
    h=nearPart(h,.69*rect3(duct-vec3f(.009,.013,0),vec3f(.008,.006,.087),.005),24.);
    let hoop=vec3f(rest.xy,rest.z-1.437);
    h=nearPart(h,max(.054-side,ring(hoop,.46,.023,.018)),23.);
    // Split the two feed loops at their seats. Their bronze outer half,
    // bracing and crossmembers travel with the panel, not the drum.
    let line=vec3f(.92387953*rest.x+.38268343*abs(rest.y),side,rest.z);
    h=nearPart(h,rail(line,vec3f(.49,.12,1.351),vec3f(.479,.099,1.488),.01,.009),24.);
    h=nearPart(h,rail(line,vec3f(.479,.099,1.488),vec3f(.457,.132,1.512),.009,.01),24.);
    let q=vec3f(rot(rest.xy,axis),-rest.z);
    let shoulder=rot(q.xy,-.947);
    let spine=rect3(vec3f(shoulder.x-.437+.24*sq(rest.z-1.63),shoulder.y,rest.z-1.875),vec3f(.035,.051,.33),.012);
    h=nearPart(h,max(max(.018-side,w-.023-radius),spine),22.);
    // The skids share the two lower hinge pins. Keep their roots rigid
    // on the collar and give the moving lengths a small overlapping cuff.
    h=nearPart(h,max(max(.94*skidPlate(q),1.353-rest.z),.012-side),21.);
    let support=rail(q,vec3f(.219,-.48,-1.74),vec3f(.18,-.36,-1.74),.044,.042);
    h=nearPart(h,max(.012-side,support),23.);

    // The inverse shear has |slope| <= .374 * pressure. Its largest
    // singular value sqrt(1+slope²/4)+|slope|/2 is <= 1+.205*pressure.
    // Shorten only warped distances, before merging the fixed hardware.
    h.x/=1.+.205*flyPressure;
    h=nearPart(h,max(skidPlate(p),t-1.354),1.);
    let a=rot(p.xy,-axis);
    let pin=vec3f(a.x-journal.x,abs(a.y),t-journal.y);
    h=nearPart(h,lathe(pin.xzy,.04,.117,.005),3.);
    h=nearPart(h,ring(pin.xzy-vec3f(0,0,.112),.034,.008,.012),4.);
    h=nearPart(h,lathe(pin.xzy,.021,.128,.004),2.);
    let seat=vec3f(.436,.068,1.32);
    let lug=journal+rot(vec2f(.399+staveBow(1.621),1.621)-journal,-.79*burn.y);
    let tip=vec3f(lug.x,.068,lug.y);
    let shaft=normalize(tip-seat);
    let at=vec3f(a.x,abs(a.y),t);
    h=nearPart(h,rail(at,seat,seat+.15*shaft,.016,.016),3.);
    h=nearPart(h,rail(at,seat+.145*shaft,seat+.159*shaft,.02,.02),4.);
    h=nearPart(h,rail(at,seat+.153*shaft,tip,.01,.01),2.);
    h=nearPart(h,length(at-tip)-.022,4.);
    let feed=vec3f(folded.x,abs(folded.y),t);
    h=nearPart(h,rail(feed,vec3f(.488,.126,1.234),vec3f(.49,.12,1.351),.01,.009),4.);

    // Long clear panes between five hoops. The raised copper bead and
    // dark glazing bars sit below the moving lining when the cage closes.
    h=nearPart(h,lathe(p+vec3f(0,0,1.74),width-.039,.467,.032),7.);
    let glass=r-width+.039;
    let flanges=min(abs(t-1.397)-.016,abs(t-2.112)-.0125);
    let bands=min(abs(t-1.81)-.006,min(abs(t-1.564),abs(t-2.005))-.0045);
    let rim=min(flanges,bands);
    h=nearPart(h,-soft(.006-abs(glass),-rim,.003),2.);
    h=nearPart(h,max(abs(glass)-.007,rim+.003),4.);
    let bar=max(abs(t-1.753)-.373,abs(glass)-.004);
    h=nearPart(h,max(bar,abs(a.y)-.011),3.);
    h=nearPart(h,max(max(abs(t-1.753)-.373,abs(glass)-.007),abs(a.y)-.004),4.);
    let inlet=vec3f(folded.x,abs(folded.y),t);
    h=nearPart(h,rail(inlet,vec3f(.433,.050,1.381),vec3f(.424,.026,1.466),.007,.007),4.);
    h=nearPart(h,rail(inlet,vec3f(.424,.026,1.466),vec3f(.403,.024,1.563),.007,.007),2.);
    let throat=.15-.51*clamp(t-2.122,0.,.074);
    h=nearPart(h,max(r-throat,abs(t-2.158)-.043),3.);
    let flute=rot(p.xy,-round(atan2(p.y,p.x)*3.8197186)*.26179939);
    h=nearPart(h,max(max(r-throat-.004,abs(t-2.155)-.033),abs(flute.y)-.010),2.);
    h=nearPart(h,ring(p+vec3f(0,0,2.133),.128,.012,.013),2.);
    h=nearPart(h,ring(p+vec3f(0,0,2.207),.107,.008,.012),3.);
    h=nearPart(h,lathe(p+vec3f(0,0,2.245),.081,.007,.004),7.);
    return h;
}
fn drive(p:vec3f)->vec2f {
    let t=-p.z;
    let r=length(p.xy);
    let a=atan2(p.y,p.x);
    let folded=rot(p.xy,-round(a/.78539816)*.78539816);
    let u=clamp((t-1.354)/.845,0.,1.);
    let width=.472-.075*u-.264*u*u;
    var h=vec2f(lathe(p+vec3f(0,0,1.017),.396,.407,.039),3.);
    h=nearPart(h,lathe(p+vec3f(0,0,.895),.544,.119,.032),1.);
    h=nearPart(h,ring(p+vec3f(0,0,.856),.533,.017,.016),4.);
    h=nearPart(h,ring(p+vec3f(0,0,1.264),.438,.026,.05),4.);
    h=nearPart(h,ring(p+vec3f(0,0,1.083),.404,.016,.021),2.);
    let flying=any(burn!=vec4f(0.));
    if flying {
        let cageShape=flyingCage(p,folded,width);
        h=nearPart(h,cageShape.x,cageShape.y);
    } else {
        h=nearPart(h,lathe(p+vec3f(0,0,1.74),width-.034,.467,.032),3.);
        let stave=max(max(r-width,abs(t-1.75)-.403),.057-abs(folded.y));
        h=nearPart(h,stave,1.);
        let vent=max(max(r-width+.027,abs(t-1.775)-.337),abs(folded.y)-.052);
        h=nearPart(h,vent,7.);
        h=nearPart(h,ring(p+vec3f(0,0,1.437),.46,.023,.018),3.);
    }
    h=nearPart(h,ring(p+vec3f(0,0,1.332),.459,.018,.021),2.);
    h=nearPart(h,lathe(p+vec3f(0,0,2.166),.109,.078,.019),4.);
    let cage=vec3f(folded.x-.437,abs(folded.y)-.116,t-1.15);
    h=nearPart(h,rect3(cage,vec3f(.019,.016,.145),.005),4.);
    let post=select(vec2f(1.484,.165),vec2f(1.3955,.0765),flying);
    h=nearPart(h,rect3(vec3f(folded.x-.474,folded.y,t-post.x),vec3f(.019,.013,post.y),.006),2.);
    let diagonal=abs(fract((t-1.)*8.)-.5);
    let truss=vec3f(folded.x-.414,abs(folded.y)-diagonal*.25,t-1.144);
    h=nearPart(h,rect3(truss,vec3f(.009,.008,.136),.003),2.);
    if !flying {
        let brace=vec3f(r-width,abs(folded.y)-.062,t-1.753);
        h=nearPart(h,rect3(brace,vec3f(.009,.008,.382),.004),3.);
        h=nearPart(h,rect3(vec3f(r-width,abs(folded.y)-.11,t-1.613),vec3f(.009,.031,.097),.005),2.);
    }
    // Radial trusses and feed loops cross beneath the worn red coupling.
    let socket=rot(p.xy,-round(a*5.092958)*.19634954);
    h=nearPart(h,rect3(vec3f(socket.x-.542,socket.y,t-.896),vec3f(.013,.029,.092),.004),1.);
    h=nearPart(h,rect3(vec3f(socket.x-.453,socket.y,t-1.112),vec3f(.031,.009,.099),.004),3.);
    h=nearPart(h,rect3(vec3f(socket.x-.491,socket.y,t-1.112),vec3f(.006,.006,.132),.003),2.);
    h=nearPart(h,ring(p+vec3f(0,0,1.224),.487,.011,.009),2.);
    h=nearPart(h,ring(p+vec3f(0,0,1.355),.478,.013,.012),1.);
    let band=vec3f(socket.x-.557,socket.y,t-.891);
    h=nearPart(h,rect3(band,vec3f(.004,.007,.014),.003),3.);
    let clampSeat=vec3f(folded.x-.554,folded.y,t-.896);
    h=nearPart(h,rect3(clampSeat,vec3f(.01,.022,.091),.004),3.);
    h=nearPart(h,rect3(clampSeat-vec3f(.014,0,0),vec3f(.006,.024,.014),.003),4.);
    h=nearPart(h,ring(vec3f(p.xy,abs(t-.896)-.101),.55,.008,.008),2.);
    if !flying {
        let line=vec3f(folded.x,abs(folded.y),t);
        h=nearPart(h,rail(line,vec3f(.488,.126,1.234),vec3f(.479,.099,1.488),.01,.009),4.);
        h=nearPart(h,rail(line,vec3f(.479,.099,1.488),vec3f(.457,.132,1.512),.009,.01),4.);
        h=nearPart(h,rect3(vec3f(folded.x-width+.011,folded.y,t-1.766-.065*clamp(round((t-1.766)/.065),-5.,5.)),vec3f(.011,.061,.008),.004),3.);
        let shoulder=rot(p.xy,-.91);
        let spine=rect3(vec3f(shoulder.x-.437+.24*sq(t-1.63),shoulder.y,t-1.875),vec3f(.035,.077,.33),.012);
        h=nearPart(h,spine,2.);
        let skid=vec3f(p.x-.218,p.y+.513-.235*sq(t-1.28),t-1.565);
        h=nearPart(h,rect3(skid,vec3f(.046,.034,.765),.019),1.);
        h=nearPart(h,rail(p,vec3f(.219,-.48, -1.74),vec3f(.18,-.26,-1.74),.044,.055),3.);
    }
    return h;
}
// The two shuttles are docked under the lip of the roof. The dark band above
// each wing is real space between the underside of the deck and the outrigger.
fn dock(s:vec3f)->vec2f {
    let q=vec3f(s.x-.494,s.y-.091,s.z+.14);
    var h=vec2f(oval(q,vec3f(.119,.113,.37)),2.);
    h=nearPart(h,oval(q-vec3f(.003,.043,.197),vec3f(.083,.099,.155)),1.);
    let cabinSide=vec3f(q.x-.073+.25*(q.z-.2)+.35*(q.y-.075),q.y-.068,q.z-.23);
    h=nearPart(h,rect3(cabinSide,vec3f(.008,.021,.051),.006),15.);
    h=nearPart(h,rect3(cabinSide-vec3f(.008,0,.015),vec3f(.004,.027,.004),.002),1.);
    let windshield=vec3f(q.x,q.y-.134+.186*(q.z-.196),q.z-.235);
    h=nearPart(h,rect3(windshield,vec3f(.058,.011,.054-.33*abs(q.x)),.008),15.);
    h=nearPart(h,rect3(vec3f(q.x,q.y-.144,q.z-.221),vec3f(.006,.014,.062),.004),1.);
    h=nearPart(h,rail(q,vec3f(.118,.014,-.309),vec3f(.115,.018,.148),.013,.008),3.);
    h=nearPart(h,rect3(q-vec3f(.073,-.045,-.099),vec3f(.077,.014,.153),.014),2.);
    h=nearPart(h,rect3(q-vec3f(.046,-.004,-.338),vec3f(.053,.044,.105),.029),2.);
    h=nearPart(h,rect3(q-vec3f(.044,-.004,-.437),vec3f(.034,.023,.009),.002),3.);
    h=nearPart(h,rect3(vec3f(q.x+.043,q.y-.061,q.z),vec3f(.032,.136,.348),.021),3.);
    return h;
}
fn deck(p:vec3f)->vec2f {
    let s=vec3f(abs(p.x),p.yz);
    let q=s-vec3f(0,.103,-.181);
    let lid=oval(q,vec3f(.578,.423,.697));
    var h=vec2f(max(lid,.251-s.y),1.);
    let c=vec3f(q.x,q.y-.403+.34*sq(q.z)+.414*sq(q.x),q.z);
    let top=octagon(c.xz,vec2f(.309,.407),.151);
    h=nearPart(h,max(top,abs(c.y)-.019),1.);
    let railY=abs(c.y+.011)-.012;
    h=nearPart(h,max(railY,abs(top-.003)-.006),3.);
    // One recessed service hatch and a raised octagonal airlock.
    let valve=vec3f(p.x-.169,c.y-.027,p.z+.371);
    let m=octagon(valve.xz,vec2f(.073),.043);
    h=nearPart(h,max(abs(valve.y)-.016,m),3.);
    h=nearPart(h,max(abs(valve.y-.011)-.009,abs(m+.009)-.006),4.);
    h=nearPart(h,lathe(valve.xzy,.049,.017,.005),2.);
    h=nearPart(h,rect3(vec3f(p.x+.227,c.y-.015,p.z+.265),vec3f(.04,.008,.069),.008),3.);
    let ridge=vec3f(p.x-.158,c.y-.019,p.z+.212);
    h=nearPart(h,rect3(ridge,vec3f(.056,.004,.052),.003),2.);
    h=nearPart(h,rect3(ridge-vec3f(-.044,.005,.017),vec3f(.009,.004,.014),.002),4.);
    let hatch=vec3f(p.x+.054,c.y-.021,p.z+.157);
    h=nearPart(h,rect3(hatch,vec3f(.103,.005,.137),.004),2.);
    h=nearPart(h,rect3(vec3f(hatch.x-.093,hatch.y-.008,abs(hatch.z)-.095),vec3f(.012,.006,.026),.003),4.);
    h=nearPart(h,rect3(hatch-vec3f(-.079,.007,.018),vec3f(.012,.006,.019),.002),3.);
    let clips=vec3f(p.x-.168,c.y-.022,p.z+.056);
    h=nearPart(h,rect3(clips,vec3f(.068,.004,.032),.003),1.);
    h=nearPart(h,rect3(vec3f(clips.x-.033,clips.y-.004,clips.z-.039),vec3f(.022,.006,.009),.002),2.);
    let glass=vec3f(c.x,c.y+.024,abs(q.z)-.479+.429*max(.0,c.x-.078));
    h=nearPart(h,rect3(glass,vec3f(.209,.022,.027),.012),3.);
    h=nearPart(h,rect3(glass-vec3f(0,.018,0),vec3f(.204,.008,.021),.004),15.);
    let ribX=s.x-.079*min(3.,round(s.x/.079));
    let rib=vec3f(ribX,c.y+.088,q.z-.597+.33*s.x*s.x);
    h=nearPart(h,rect3(rib,vec3f(.006,.041,.063),.004),2.);
    // Folded solar collectors on the angled facets.
    let edge=vec3f(rot(q.xy-vec2f(.465,.257),.838),q.z-.075);
    let frame=octagon(edge.xz,vec2f(.102,.246-.38*edge.x),.044);
    h=nearPart(h,max(frame,abs(edge.y)-.014),3.);
    h=nearPart(h,max(frame+.008,abs(edge.y-.015)-.004),5.);
    h=nearPart(h,rect3(vec3f(s.x-.424,s.y-.218,s.z+.488),vec3f(.086,.107,.11),.032),3.);
    // The row of cooling fins seats into the angled edge of a dark casing.
    let shutter=vec3f(q.x-.492,q.y-.178,q.z-.373);
    let conduit=vec3f(shutter.x+.36*shutter.z+.56*shutter.y,shutter.y,shutter.z);
    h=nearPart(h,rect3(conduit-vec3f(-.028,0,0),vec3f(.037,.037,.152),.008),3.);
    h=nearPart(h,rect3(vec3f(conduit.x,abs(conduit.y)-.037,conduit.z),vec3f(.018,.004,.151),.003),2.);
    let pitch=clamp(round(shutter.z/.042),-3.,3.);
    h=nearPart(h,rect3(conduit-vec3f(.009,0,.042*pitch),vec3f(.009,.041,.005),.003),2.);
    let side=dock(s);
    return nearPart(h,side.x,side.y);
}
fn field(p:vec3f)->vec2f {
    let s=vec3f(abs(p.x),p.y,p.z);
    let q=podLocal(s);
    var h=vec2f(10.,0.);
    let outer=length(max(vec2f(0),vec2f(length(q.xy)-.273,abs(q.z)-.562)));
    if outer<.08 {h=pod(q);} else {h.x=outer;}
    let wing=vec3f(s.x-.799,s.y+.055,s.z-.023);
    h=nearPart(h,rect3(wing,vec3f(.298,.038,.317-.16*wing.x),.012),2.);
    h=nearPart(h,rect3(vec3f(wing.x,wing.y,abs(wing.z)-.333+.175*wing.x),vec3f(.274,.033,.042),.008),1.);
    let axis=vec3f(wing.yz,wing.x-.13);
    h=nearPart(h,lathe(axis,.107,.176,.009),3.);
    h=nearPart(h,ring(axis,.11,.009,.016),4.);
    // Paired retaining rings on the outer pivot, above and below the spar.
    h=nearPart(h,ring(vec3f(axis.xy,abs(axis.z)-.045),.107,.006,.006),2.);
    h=nearPart(h,rect3(wing-vec3f(.034,.064,0),vec3f(.059,.043,.076),.019),2.);
    // Infinite guard planes cast sawtooth penumbrae even when they never
    // become primary hits. Keep each coarse distance finite in all axes.
    // The two lower aft runners sweep outside the static tail box.
    let wide=any(burn!=vec4f(0.));
    let tailLimit=select(vec3f(.576,.576,.884),vec3f(1.20,1.20,.98),wide);
    if s.x>.837 && !(wide && p.z< -.33 && s.x<1.23) {
        let cargo=rect3(s-vec3f(0,-.041,-.156),vec3f(.671,.596,.77),.0);
        let nose=rect3(s-vec3f(0,.333,1.231),vec3f(.489,.481,1.09),.0);
        let tail=rect3(s+vec3f(0,0,1.47),tailLimit,.0);
        return nearPart(h,min(cargo,min(nose,tail)),0.);
    }
    let r=.519+.05*sculpt().z;
    let trunk=vec3f(s.x,s.y+.089,s.z+.116);
    let shell=octagon(trunk.xy,vec2f(r-.157*max(.0,s.z-.22),.529),.218);
    let body=-soft(-shell,-abs(trunk.z)+.663-.364*abs(trunk.y),.074);
    let bayCut=rect3(s-vec3f(.574,.193,-.151),vec3f(.165,.22,.437),.031);
    h=nearPart(h,max(body,-bayCut),1.);
    let roofBound=rect3(s-vec3f(0,.229,-.181),vec3f(.668,.327,.75),.0);
    if roofBound<.096 {
        let d=deck(p);
        h=nearPart(h,d.x,d.y);
    } else {h=nearPart(h,roofBound,0.);}
    let wingPanel=vec3f(s.x-.754,p.y+.008,p.z-.014);
    h=nearPart(h,rect3(wingPanel,vec3f(.093,.009,.256),.007),1.);
    h=nearPart(h,rect3(wingPanel-vec3f(.01,.011,.183),vec3f(.056,.005,.039),.004),2.);
    h=nearPart(h,rect3(wingPanel-vec3f(-.046,.017,.137),vec3f(.021,.008,.009),.005),3.);
    // Recessed service pockets at the roots of the swept outriggers.
    let socket=vec3f(s.x-.715,p.y+.066,p.z-.273);
    h=nearPart(h,rect3(socket,vec3f(.084,.056,.023),.009),3.);
    h=nearPart(h,rail(s,vec3f(.571,-.125,.341),vec3f(.869,-.079,.306),.013,.009),4.);
    h=nearPart(h,rail(s,vec3f(.615,-.081,.379),vec3f(.935,-.076,.319),.009,.012),2.);
    let vent=vec3f(s.x-.495,s.y+.276,s.z+.211);
    let baffleZ=.041*clamp(round(vent.z/.041),-4.,4.);
    h=nearPart(h,rect3(vent-vec3f(.047,0,baffleZ),vec3f(.011,.07,.007),.004),2.);
    let box=vec3f(s.x,s.y+.384,s.z-.283-.487*trunk.y);
    h=nearPart(h,rect3(box,vec3f(.304,.219,.18),.036),3.);
    h=nearPart(h,rect3(box-vec3f(0,0,.168),vec3f(.271,.187,.023),.006),2.);
    h=nearPart(h,rect3(s-vec3f(.514,-.274,-.214),vec3f(.029,.08,.214),.015),3.);
    h=nearPart(h,rect3(s-vec3f(.45,-.177,.244),vec3f(.086,.094,.111),.025),2.);
    h=nearPart(h,rail(s,vec3f(.447,-.478,-.438),vec3f(.445,-.414,.302),.017,.022),2.);
    if p.z> -.016 {
        let m=prow(s);
        h=nearPart(h,m.x,m.y);
    } else {
        let nose=rect3(s-vec3f(0,.333,1.231),vec3f(.489,.481,1.09),.0);
        h=nearPart(h,nose,0.);
    }
    if p.z< -.33 {
        let d=drive(s);
        h=nearPart(h,d.x,d.y);
    } else {
        let tail=rect3(s+vec3f(0,0,1.47),tailLimit,.0);
        h=nearPart(h,tail,0.);
    }
    return h;
}
