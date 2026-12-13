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
fn pod(q:vec3f)->vec2f {
    let z=q.z;
    let r=length(q.xy);
    let rr=.239-.028*(z+.09)-.493*max(z-.326,0.);
    var h=vec2f(lathe(q-vec3f(0,0,.081),rr,.456,.023),2.);
    h.x=max(h.x,.118-r);
    h=nearPart(h,lathe(q+vec3f(0,0,.364),.193,.152,.012),3.);
    h=nearPart(h,lathe(q-vec3f(0,0,.304),.149,.114,.014),3.);
    h=nearPart(h,lathe(q+vec3f(0,0,.472),.183,.076,.007),3.);
    h=nearPart(h,ring(q-vec3f(0,0,.514),.119,.008,.016),5.);
    h=nearPart(h,ring(q-vec3f(0,0,.234),.238,.011,.016),4.);
    h=nearPart(h,ring(q+vec3f(0,0,.206),.249,.012,.019),4.);
    h=nearPart(h,ring(q+vec3f(0,0,.327),.244,.015,.028),3.);
    h=nearPart(h,ring(q+vec3f(0,0,.534),.167,.025,.034),4.);
    h=nearPart(h,lathe(q+vec3f(0,0,.552),.14,.008,.005),8.);
    h=nearPart(h,lathe(q-vec3f(0,0,.432),.043,.032,.022),4.);
    h=nearPart(h,ring(q-vec3f(0,0,.291),.229,.006,.008),3.);
    h=nearPart(h,ring(q+vec3f(0,0,.166),.242,.007,.009),3.);
    let a=atan2(q.y,q.x);
    let uv=rot(q.xy,-round(a*2.546479)*.3926991);
    h=nearPart(h,rect3(vec3f(uv.x-.197,uv.y,z+.448),vec3f(.019,.009,.077),.004),3.);
    let plate=vec3f(uv.x-.255,uv.y,z+.265);
    h=nearPart(h,rect3(plate,vec3f(.007,.026,.035),.004),3.);
    let blade=rot(q.xy,-round(a*4.456338)*.2243995);
    h=nearPart(h,rect3(vec3f(blade.x-.081,blade.y,z-.433-.35*blade.y),vec3f(.027,.004,.016),.002),3.);
    h=nearPart(h,rect3(vec3f(uv.x-rr,uv.y,z-.412),vec3f(.006,.007,.103),.004),2.);
    h=nearPart(h,rect3(vec3f(uv.x-.253,uv.y,z+.01),vec3f(.006,.007,.221),.003),2.);
    return h;
}
fn prow(p:vec3f)->vec2f {
    let z=p.z;
    let a=sculpt();
    let t=clamp((z-.19)/1.46,0.,1.);
    let y=.016+.361*t+.088*t*a.x;
    let neck=vec3f(p.x,p.y-y,z);
    let w=.21+.239*sq(1.-t)+.024*sin(t*11.);
    var h=vec2f(max(octagon(neck.xy,vec2f(w,.307-.122*t),.139),abs(z-.902)-.735),1.);
    h=nearPart(h,rect3(vec3f(p.x,neck.y+.211,z-1.10),vec3f(.148,.117,.479),.058),3.);
    let top=.215+.114*(1.-t);
    h=nearPart(h,rect3(vec3f(p.x,neck.y-top,z-1.06),vec3f(.104,.026,.613),.018),4.);
    let throat=vec3f(p.x-.172,neck.y+.024,z-1.154);
    let cheek=rect3(throat,vec3f(.101,.121,.311),.095);
    h=nearPart(h,cheek,4.);
    h=nearPart(h,rail(p,vec3f(.161,.371,.49),vec3f(.112,.591,1.581),.016,.011),3.);
    h=nearPart(h,rail(p,vec3f(.287,.261,.547),vec3f(.266,.429,1.56),.013,.017),2.);
    h=nearPart(h,oval(p-vec3f(.227,.139+.056*a.x,1.332),vec3f(.052,.079,.261)),5.);
    let fastener=vec3f(p.x-.142,neck.y-top+.019,z-1.091);
    let axis=fastener.z-.121*clamp(round(fastener.z/.121),-2.,2.);
    h=nearPart(h,rect3(vec3f(fastener.xy,axis),vec3f(.018,.016,.038),.007),2.);
    let collar=octagon(neck.xy,vec2f(w+.016,.327-.122*t),.142);
    h=nearPart(h,max(collar,abs(z-.731)-.033),3.);
    h=nearPart(h,max(collar,abs(z-1.44)-.023),2.);
    // Cockpit slopes into a narrow lower chin. Each plane has its own rake.
    let m=clamp((z-1.556)/.75,0.,1.);
    let cap=.657+.088*a.x-.47*max(1.813-z,0.)-.84*max(z-1.815,0.)-.44*max(z-2.178,0.);
    let lo=.143+.088*a.x+.47*max(z-2.046,0.)-.092*max(1.79-z,0.);
    let breadth=.322-.16*max(1.72-z,0.)-.46*max(z-1.854,0.)-.35*max(z-2.153,0.);
    let width=breadth-.43*max(p.y-.446-.088*a.x,0.)-.32*max(.26+.088*a.x-p.y,0.);
    let hull=max(-soft(width-p.x,min((cap-p.y)*.7,p.y-lo),.047),abs(z-1.909)-.403);
    h=nearPart(h,hull,2.);
    let glass=max(max(p.x-width-.009,max((p.y-cap)*.7-.009,.351+.088*a.x-p.y+.19*max(1.989-z,0.))),abs(z-1.969)-.126);
    h=nearPart(h,glass,6.);
    h=nearPart(h,rect3(vec3f(p.x-.007,p.y-cap-.013,z-1.963),vec3f(.009,.016,.211),.005),4.);
    h=nearPart(h,rect3(vec3f(p.x-.245+.28*m,p.y-lo+.02,z-1.94),vec3f(.032,.031,.236),.013),3.);
    let frame=vec3f(p.x-.194+.351*(z-1.82),p.y-cap-.006,z-1.972);
    h=nearPart(h,rect3(frame,vec3f(.009,.022,.144),.004),3.);
    h=nearPart(h,rect3(vec3f(p.x,p.y-cap-.013,z-2.097),vec3f(.119,.014,.011),.005),4.);
    h=nearPart(h,rect3(p-vec3f(.257,.34,1.691),vec3f(.087,.109,.169),.063),2.);
    h=nearPart(h,rail(p,vec3f(.319,.408,1.571),vec3f(.223,.332,2.051),.019,.026),3.);
    let visor=vec3f(p.x-.286+.49*(z-1.866),p.y-.367+.17*(z-1.866)-.088*a.x,z-1.97);
    h=nearPart(h,rect3(visor,vec3f(.032,.013,.185),.007),3.);
    let fin=vec3f(p.x-.302+.476*(z-1.866),p.y-.295+.15*(z-1.866)-.088*a.x,z-1.939);
    h=nearPart(h,rect3(fin,vec3f(.039,.045,.136),.013),3.);
    h=nearPart(h,rail(p,vec3f(.391,.26,1.802),vec3f(.208,.243,2.113),.014,.008),2.);
    h=nearPart(h,rail(p,vec3f(.26,.561,1.838),vec3f(.132,.364,2.124),.014,.01),3.);
    let ridge=vec3f(p.x-.111,p.y-cap-.004,z-1.77);
    h=nearPart(h,rect3(ridge,vec3f(.031,.024,.097),.008),2.);
    // Slatted shutters around the radiator, under the flight deck.
    let louver=vec3f(p.x-.298+.49*(z-1.911),p.y-.274,z-1.934);
    let slat=vec3f(louver.x,louver.y,louver.z-.031*clamp(round(louver.z/.031),-4.,4.));
    h=nearPart(h,rect3(slat,vec3f(.046,.048,.004),.003),2.);
    h=nearPart(h,rail(p,vec3f(.189,.164,2.038),vec3f(.065,.23,2.217),.013,.009),2.);
    // Roof fin and forward cheek runners.
    h=nearPart(h,rect3(vec3f(p.x,p.y-cap-.022,z-1.68),vec3f(.045,.019,.155),.012),3.);
    h=nearPart(h,rail(p,vec3f(.298,.272,1.856),vec3f(.139,.235,2.197),.033,.019),4.);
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
    h=nearPart(h,lathe(p+vec3f(0,0,1.74),width-.034,.467,.032),3.);
    let stave=max(max(r-width,abs(t-1.75)-.403),.057-abs(folded.y));
    h=nearPart(h,stave,1.);
    let vent=max(max(r-width+.027,abs(t-1.775)-.337),abs(folded.y)-.052);
    h=nearPart(h,vent,7.);
    h=nearPart(h,ring(p+vec3f(0,0,1.437),.46,.023,.018),3.);
    h=nearPart(h,ring(p+vec3f(0,0,1.332),.459,.018,.021),2.);
    h=nearPart(h,lathe(p+vec3f(0,0,2.166),.109,.078,.019),4.);
    let cage=vec3f(folded.x-.437,abs(folded.y)-.116,t-1.15);
    h=nearPart(h,rect3(cage,vec3f(.019,.016,.145),.005),4.);
    h=nearPart(h,rect3(vec3f(folded.x-.474,folded.y,t-1.484),vec3f(.019,.013,.165),.006),2.);
    let diagonal=abs(fract((t-1.)*8.)-.5);
    let truss=vec3f(folded.x-.414,abs(folded.y)-diagonal*.25,t-1.144);
    h=nearPart(h,rect3(truss,vec3f(.009,.008,.136),.003),2.);
    let brace=vec3f(r-width,abs(folded.y)-.062,t-1.753);
    h=nearPart(h,rect3(brace,vec3f(.009,.008,.382),.004),3.);
    h=nearPart(h,rect3(vec3f(r-width,abs(folded.y)-.11,t-1.613),vec3f(.009,.031,.097),.005),2.);
    let shoulder=rot(p.xy,-.91);
    let spine=rect3(vec3f(shoulder.x-.432+.28*sq(t-1.63),shoulder.y,t-1.875),vec3f(.049,.077,.33),.032);
    h=nearPart(h,spine,2.);
    let skid=vec3f(p.x-.218,p.y+.513-.235*sq(t-1.28),t-1.565);
    h=nearPart(h,rect3(skid,vec3f(.046,.034,.765),.019),1.);
    h=nearPart(h,rail(p,vec3f(.219,-.48, -1.74),vec3f(.18,-.26,-1.74),.044,.055),3.);
    return h;
}
fn field(p:vec3f)->vec2f {
    let s=vec3f(abs(p.x),p.y,p.z);
    let q=podLocal(s);
    var h=vec2f(10.,0.);
    let outer=max(length(q.xy)-.291,abs(q.z)-.586);
    if outer<.11 {h=pod(q);} else {h.x=outer;}
    // Two rigid stub wings with exposed front and rear lines and a swivel hub.
    let wing=vec3f(s.x-.798,s.y+.055,s.z-.023);
    h=nearPart(h,rect3(wing,vec3f(.269,.057,.319-.184*wing.x),.022),1.);
    h=nearPart(h,rect3(vec3f(wing.x,wing.y,abs(wing.z)-.347+.184*wing.x),vec3f(.264,.026,.023),.011),4.);
    h=nearPart(h,lathe(vec3f(wing.yz,wing.x-.109),.144,.158,.018),3.);
    if s.x>.74 {return nearPart(h,s.x-.675,0.);}
    let a=sculpt();
    let r=.538+.05*a.z;
    let trunk=vec3f(s.x,s.y+.089,s.z+.116);
    let shell=octagon(trunk.xy,vec2f(r-.194*max(.0,s.z-.22),.53),.258);
    let body=-soft(-shell,-abs(trunk.z)+.666-.46*abs(trunk.y),.14);
    h=nearPart(h,body,1.);
    h=nearPart(h,oval(s-vec3f(0,.182,-.181),vec3f(.567,.328,.761)),2.);
    h=nearPart(h,rect3(s-vec3f(.506,.137,-.19),vec3f(.101,.101,.368),.086),5.);
    h=nearPart(h,rect3(s-vec3f(0,.446,-.216),vec3f(.271,.064,.312),.062),1.);
    h=nearPart(h,lathe(vec3f(s.x,s.z+.386,s.y-.514),.105,.019,.006),4.);
    h=nearPart(h,ring(vec3f(s.x,s.z+.386,s.y-.534),.086,.007,.008),3.);
    h=nearPart(h,rail(s,vec3f(.417,.29,-.632),vec3f(.451,.244,.272),.019,.027),4.);
    h=nearPart(h,rect3(s-vec3f(.577,-.196,-.18),vec3f(.026,.089,.235),.016),3.);
    h=nearPart(h,rect3(s-vec3f(.26,-.31,.381),vec3f(.119,.186,.086),.038),2.);
    let flank=vec3f(s.x-.577,s.y-.016,s.z+.19);
    h=nearPart(h,rect3(flank,vec3f(.037,.021,.355),.012),2.);
    h=nearPart(h,rail(s,vec3f(.601,.102,.091),vec3f(.601,.102,-.462),.009,.009),3.);
    h=nearPart(h,rail(s,vec3f(.453,-.49,-.48),vec3f(.437,-.427,.314),.029,.024),2.);
    h=nearPart(h,rect3(vec3f(s.x-.364,s.y-.373,s.z+.221),vec3f(.046,.079,.22),.028),2.);
    h=nearPart(h,rect3(vec3f(s.x-.518,s.y+.294,s.z+.211),vec3f(.028,.059,.165),.016),4.);
    // Two rows of flush service hatches and a recessed-looking dorsal vent.
    let dorsal=vec3f(s.x-.143,s.y-.507,s.z+.122);
    h=nearPart(h,rect3(dorsal,vec3f(.092,.011,.126),.009),2.);
    let hinge=vec3f(s.x-.212,s.y-.509,s.z+.355);
    h=nearPart(h,rect3(hinge,vec3f(.042,.018,.051),.012),3.);
    let latch=vec3f(s.x-.519,s.y+.258,s.z+.211);
    let latchZ=latch.z-.047*clamp(round(latch.z/.047),-3.,3.);
    h=nearPart(h,rect3(vec3f(latch.xy,latchZ),vec3f(.04,.068,.009),.004),3.);
    let bay=vec3f(s.x,s.y+.394,s.z-.137-.49*trunk.y);
    h=nearPart(h,rect3(bay,vec3f(.295,.235,.28),.054),3.);
    if p.z> -.016 {
        let m=prow(s);
        h=nearPart(h,m.x,m.y);
    }
    if p.z< -.33 {
        let d=drive(s);
        h=nearPart(h,d.x,d.y);
    }
    return h;
}
