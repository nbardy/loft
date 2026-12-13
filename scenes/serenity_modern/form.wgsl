// Flight assigns seconds, hinge travel, heat and thrust before tracing.
// WGSL zero-initialization keeps the original static inspection rig closed.
var<private> drive:vec4f;

// +Z forward. One unit is 100 pixels on the side view in reference 072.
// Regions are ceramic, titanium, carbon, bronze, glazing, reactor, lamp, safety paint.
fn fillet(a:f32,b:f32,r:f32)->f32 {
    let d=vec2f(a,b)+r;
    return length(max(d,vec2f(0)))+min(max(d.x,d.y),0.)-r;
}
fn ovalSection(p:vec2f,r:vec2f)->f32 {
    let q=p/r;
    let k=length(q);
    return (k-1.)*k/max(.00001,length(q/r));
}
// A chamfered pressure hull transitions from a round belly to flat landing pads.
fn fairing(p:vec2f,w:f32,h:f32,chine:f32,r:f32)->f32 {
    let d=abs(p)-vec2f(w,h);
    let facet=.707107*(d.x+d.y+chine);
    return -soft(-max(d.x,d.y),-facet,r);
}
fn sleeve(r:f32,z:f32,radius:f32,width:f32,cap:f32,rounding:f32)->f32 {
    return fillet(abs(r-radius)-width,abs(z)-cap,rounding);
}
fn sector(xy:vec2f,count:f32)->vec2f {
    let stepA=6.28318531/count;
    return rot(xy,-stepA*round(atan2(xy.y,xy.x)/stepA));
}
fn podLocal(s:vec3f)->vec3f {
    return s-vec3f(1.214+sculpt().y*.108,-.041,.065);
}
// A bypass duct surrounds the propulsor. The housing splits along the motor
// joint so that the aft heat sink remains visible from above and from the side.
fn turbine(q:vec3f)->vec2f {
    let z=q.z;
    let r=length(q.xy);
    let uv=sector(q.xy,18.);
    let front=z-.068*q.y;
    let outer=.262-.121*sq(z-.017)-.115*max(z-.36,0.);
    let shell=max(r-outer,.169+.08*max(z-.45,0.)-r);
    let roof=fillet(shell,max(front-.577,-.151-z+.126*q.x),.024);
    var h=vec2f(roof,1.);
    h=nearPart(h,sleeve(r,front-.562,.186,.019,.031,.013),2.);
    h=nearPart(h,sleeve(r,front-.505,.17,.007,.044,.005),3.);
    h=nearPart(h,sleeve(r,front-.46,.165,.004,.007,.002),7.);
    h=nearPart(h,fillet(r-.207,abs(z-.084)-.244,.017),3.);
    h=nearPart(h,sleeve(r,z-.352,.126,.046,.015,.009),2.);
    // Blades have depth. Their pitch goes into the local plane only.
    let a=sector(q.xy,31.);
    h=nearPart(h,rect3(vec3f(a.x-.103,a.y+.23*(z-.385),z-.385),vec3f(.065,.004,.029),.002),3.);
    h=nearPart(h,oval(q-vec3f(0,0,.349),vec3f(.053,.053,.102)),4.);
    h=nearPart(h,sleeve(r,z+.207,.195,.032,.118,.019),3.);
    let fin=vec3f(uv.x-.222,uv.y,z+.232-.08*uv.x);
    h=nearPart(h,rect3(fin,vec3f(.023,.01,.093),.006),2.);
    h=nearPart(h,sleeve(r,z+.269,.232,.016,.014,.007),4.);
    // Heat-resistant petals taper around the recessed exhaust.
    let rr=.231-.159*(-z-.306);
    let petal=fillet(abs(r-rr)-.016,abs(z+.401)-.126+.7*abs(uv.y),.009);
    h=nearPart(h,max(petal,abs(uv.y)-.032),2.);
    h=nearPart(h,sleeve(r,z+.377,.17,.014,.102,.009),3.);
    h=nearPart(h,fillet(r-.177,abs(z+.313)-.051,.01),7.);
    h=nearPart(h,sleeve(r,z+.416,.121,.011,.065,.008),2.);
    h=nearPart(h,sleeve(r,z+.461,.148,.004,.005,.002),7.);
    // A dorsal spline locks the outer shell to the aft collar.
    let groove=vec3f(q.x-.012,q.y-outer,z-.063);
    h=nearPart(h,rect3(groove,vec3f(.043,.015,.302),.013),2.);
    h=nearPart(h,rect3(groove-vec3f(0,.017,.116),vec3f(.029,.006,.073),.005),8.);
    h=nearPart(h,rect3(groove-vec3f(0,.017,.224),vec3f(.024,.008,.02),.005),7.);
    // Slots cut through the hot end of the fairing reveal bypass vanes.
    let vent=vec3f(q.y-.036,q.x-.219,z+.054);
    let slot=rect3(vent,vec3f(.092,.107,.042),.02);
    h.x=max(h.x,-slot);
    let ventFin=vec3f(vent.x-.017*clamp(round(vent.x/.017),-4.,4.),vent.y,vent.z);
    h=nearPart(h,rect3(ventFin,vec3f(.003,.027,.046),.002),2.);
    h=nearPart(h,rect3(vent+vec3f(0,.019,0),vec3f(.105,.023,.046),.011),3.);
    h=nearPart(h,sleeve(r,front-.478,.174,.011,.005,.003),4.);
    h=nearPart(h,sleeve(r,front-.545,.192,.016,.004,.002),4.);
    // Trunnion on the outer face, with an index at 12 o'clock.
    let pivot=vec3f(q.z-.084,q.y+.045,q.x-.235);
    let rp=length(pivot.xy);
    h=nearPart(h,fillet(rp-.064,abs(pivot.z)-.025,.009),3.);
    h=nearPart(h,sleeve(rp,pivot.z-.024,.057,.005,.005,.003),4.);
    h=nearPart(h,fillet(rp-.047,abs(pivot.z-.021)-.006,.004),2.);
    h=nearPart(h,rect3(pivot-vec3f(0,.035,.03),vec3f(.007,.011,.004),.002),8.);
    return h;
}
// Separate spars allow a view through the mounting bracket at high elevation.
fn mounts(s:vec3f)->vec2f {
    let x=s.x;
    let span=.119*sculpt().y;
    let t=clamp((x-.493)/(.55+span),0.,1.);
    let u=x-.76-.5*span;
    let z=s.z-.043+.121*t;
    let y=s.y+.016+.039*t;
    let w=.347-.127*t;
    let upper=fairing(vec2f(z-w*.59,y),w*.48,.06+.013*t,.051,.075);
    let lower=ovalSection(vec2f(z+w*.68,y+.057),vec2f(w*.31,.045));
    var h=vec2f(fillet(upper,abs(u)-.35-.5*span,.01),1.);
    h=nearPart(h,fillet(lower,abs(u)-.344-.5*span,.009),2.);
    h=nearPart(h,rect3(vec3f(u,y+.022,z-w*.115),vec3f(.341+.5*span,.017,.031),.016),3.);
    h=nearPart(h,rail(s,vec3f(.47,-.272,-.197),vec3f(1.03+span,-.119,-.188),.061,.033),2.);
    let hub=s-vec3f(.988+span,-.038,-.006);
    let r=length(hub.yz);
    h=nearPart(h,fillet(r-.125,abs(hub.x)-.107,.017),3.);
    h=nearPart(h,sleeve(r,hub.x+.041,.124,.013,.019,.005),4.);
    let pipe=vec3f(u,y,z-.84*w);
    h=nearPart(h,rect3(pipe,vec3f(.287+.5*span,.047,.017),.014),2.);
    h=nearPart(h,rect3(pipe-vec3f(-.04,.04,0.),vec3f(.13,.013,.012),.006),8.);
    // Bridge two open spars at the swivel.
    h=nearPart(h,rail(s,vec3f(.587,-.125,-.187),vec3f(.884+span,-.042,.144),.023,.012),4.);
    let pad=vec3f(u-.039,y-.045,z-w*.571);
    h=nearPart(h,rect3(pad,vec3f(.166,.026,.062),.018),2.);
    h=nearPart(h,rect3(pad+vec3f(.047,-.016,0),vec3f(.074,.019,.043),.009),3.);
    let ring=vec3f(x-.959-span,hub.yz);
    h=nearPart(h,sleeve(r,ring.x,.129,.015,.007,.004),2.);
    return h;
}
// The back and the belly wrap around a separate, receding observation deck.
fn habitat(s:vec3f)->vec2f {
    let z=s.z;
    let w=.553+.052*sculpt().z-.18*sq(z+.196)-.19*max(z-.162,0.);
    let y=s.y+.055;
    let cowl=ovalSection(vec2f(s.x,y-.086),vec2f(w+.039,.443-.079*sq(z+.193)));
    let hem=.147+.135*z+.167*sq(z)-.16*max(.11-s.x,0.);
    let edge=max(hem-y,abs(z+.213)-.684+.147*s.x-.25*(y-.316));
    var h=vec2f(fillet(cowl,edge,.078),1.);
    let waist=fairing(vec2f(s.x,y),w-.023,.336,.19,.193);
    h=nearPart(h,fillet(waist,abs(z+.178)-.602+.21*abs(y),.071),3.);
    let pane=ovalSection(vec2f(s.x,y-.092),vec2f(w+.014,.395));
    let deck=max(abs(z+.196)-.44,abs(y-hem+.064)-.051);
    h=nearPart(h,fillet(pane,deck,.012),5.);
    let bay=fairing(vec2f(s.x,y+.205),w-.003,.33,.17,.087);
    h=nearPart(h,fillet(bay,abs(z+.137)-.61-.587*min(y,0.),.041),2.);
    let shield=max(abs(y+.329)-.147+.034*z,s.x-w-.011);
    h=nearPart(h,fillet(max(shield,bay-.025),abs(z+.141)-.431,.023),1.);
    let clampY=vec3f(s.x-.32,y+.455,z+.12);
    h=nearPart(h,rect3(clampY,vec3f(.051,.083,.333),.032),3.);
    h=nearPart(h,rect3(clampY-vec3f(.022,-.064,.079),vec3f(.034,.031,.147),.021),8.);
    // Raised transfer port, with a pair of coamings and dark seal.
    let lock=vec3f(s.x,s.z+.341,s.y-.44);
    let r=length(lock.xy);
    h=nearPart(h,fillet(r-.117,abs(lock.z)-.051,.016),2.);
    h=nearPart(h,sleeve(r,lock.z-.044,.118,.015,.024,.008),1.);
    h=nearPart(h,sleeve(r,lock.z-.055,.082,.011,.014,.005),4.);
    h=nearPart(h,fillet(r-.069,abs(lock.z-.054)-.009,.005),3.);
    let fan=sector(lock.xy,16.);
    h=nearPart(h,rect3(vec3f(fan.x-.102,fan.y,lock.z-.065),vec3f(.009,.008,.008),.004),2.);
    // Shields follow the crown curvature. The slot opens into a bank of
    // overlapping louvers on a continuous dark backing.
    let cx=s.x-.346+.068*sq(z+.18);
    let port=vec3f(cx,s.y-.39+.67*cx+.134*sq(z+.195),z+.198);
    let intake=rect3(port,vec3f(.079,.138,.272),.024);
    h.x=max(h.x,-intake);
    h=nearPart(h,rect3(port+vec3f(0,.086,0),vec3f(.091,.037,.273),.021),3.);
    let iz=clamp(round(port.z/.033),-7.,7.);
    let slat=vec3f(port.x,port.y+.038,port.z-.033*iz-.37*port.y);
    h=nearPart(h,rect3(slat,vec3f(.076,.032,.004),.003),2.);
    let comb=vec3f(abs(cx)-.079,port.y+.024,port.z);
    h=nearPart(h,rect3(comb,vec3f(.006,.029,.244),.004),4.);
    let flank=vec3f(s.x-w+.013,y+.255,z+.117);
    h=nearPart(h,rect3(flank,vec3f(.019,.038,.286),.013),3.);
    h=nearPart(h,rect3(flank-vec3f(.024,0,.167),vec3f(.012,.011,.082),.008),8.);
    let clampXZ=vec3f(s.x-.268,y+.518,z+.119);
    h=nearPart(h,rect3(clampXZ,vec3f(.037,.025,.269),.017),2.);
    // Segmented mooring rail gives the deck a forward-facing contour and
    // a highlight from below in the reverse three-quarter view.
    let tongue=vec3f(s.x-.254,y-.24,z-.271+.14*s.x);
    h=nearPart(h,rect3(tongue,vec3f(.087,.067,.12),.038),2.);
    let column=vec3f(s.x-.279,y+.358,z-.211-.651*y);
    h=nearPart(h,rect3(column,vec3f(.045,.089,.119),.023),2.);
    h=nearPart(h,rect3(column-vec3f(.024,-.022,.12),vec3f(.011,.04,.026),.007),3.);
    // The forward cargo door follows the sloping face of the belly. Its
    // guides, hinge and heat-tile edges must also read on an underside shot.
    let ramp=vec3f(s.x,y+.343,z-.471-.587*y);
    let hatch=rect3(ramp,vec3f(.252,.147,.04),.027);
    h=nearPart(h,hatch,3.);
    let door=ramp-vec3f(.113,0,.038);
    h=nearPart(h,rect3(door,vec3f(.108,.123,.012),.009),2.);
    let guide=door-vec3f(.089,.0,.012);
    h=nearPart(h,rect3(guide,vec3f(.008,.125,.009),.005),4.);
    let seam=vec3f(door.x-.003,door.y-.041*clamp(round(door.y/.041),-2.,2.),door.z-.012);
    h=nearPart(h,rect3(seam,vec3f(.077,.003,.003),.002),3.);
    h=nearPart(h,rect3(ramp-vec3f(.191,.132,.041),vec3f(.026,.006,.003),.002),7.);
    h=nearPart(h,rail(s,vec3f(.25,-.512,.135),vec3f(.405,-.177,.382),.031,.043),2.);
    let axle=vec3f(y+.483,z-.211,s.x-.152);
    h=nearPart(h,fillet(length(axle.xy)-.028,abs(axle.z)-.141,.011),2.);
    h=nearPart(h,sleeve(length(axle.xy),axle.z-.069,.03,.006,.029,.004),8.);
    let base=vec3f(s.x,y+.528,z+.137);
    h=nearPart(h,rect3(base,vec3f(.229,.029,.211),.017),3.);
    h=nearPart(h,rect3(base-vec3f(.117,-.031,0),vec3f(.101,.009,.193),.007),2.);
    let brace=vec3f(s.x-w-.009,y+.31,z+.115);
    let spacing=clamp(round(brace.z/.151),-2.,2.);
    h=nearPart(h,rect3(vec3f(brace.x,brace.y,brace.z-.151*spacing),vec3f(.012,.081,.011),.008),2.);
    return h;
}
fn neckRise(z:f32)->f32 {
    return .024+(.337+.071*sculpt().x)*smoothstep(-.351,1.767,z);
}
// Share the sill and front half-width with the frame projected onto the pane.
fn windowSection(z:f32)->vec2f {
    let k=max(z-1.748,0.);
    return vec2f(.405-.247*k-.123*max(z-2.013,0.),.333-.416*k-.37*max(z-2.027,0.));
}
fn flightDeck(s:vec3f)->vec2f {
    let z=s.z;
    let y=s.y-neckRise(z);
    let waist=.208+.213*sq(z-1.081);
    let neck=vec2f(s.x,y);
    let railY=y+.151-.062*sq(z-1.);
    let section=ovalSection(neck,vec2f(waist+.011,.191+.061*sq(z-1.077)));
    let cap=max(abs(z-.906)-.786,-y+.009+.079*sq(z-.934));
    var h=vec2f(fillet(section,cap,.022),1.);
    let throat=ovalSection(vec2f(s.x,y+.031),vec2f(waist-.024,.168));
    h=nearPart(h,fillet(throat,abs(z-.91)-.847,.027),3.);
    let lower=ovalSection(vec2f(s.x-.112,railY),vec2f(.092,.063));
    h=nearPart(h,fillet(lower,abs(z-1.009)-.728,.017),2.);
    let web=vec3f(s.x-waist+.006,y+.024,z-1.024);
    h=nearPart(h,rect3(web,vec3f(.016,.021,.351),.012),4.);
    let strip=vec3f(s.x-.111,y-.166+.027*sq(z-.793),z-.987);
    h=nearPart(h,rect3(strip,vec3f(.022,.019,.525),.013),2.);
    // Reverse-raked wraparound glazing, under a floating ceramic visor.
    let dy=s.y-.071*sculpt().x;
    let k=max(z-1.748,0.);
    let window=windowSection(z);
    let breadth=window.y-.201*max(1.713-z,0.);
    let ceiling=.687-.631*k-.62*max(z-2.029,0.)-.49*max(1.735-z,0.);
    let floorY=.131+.231*max(z-2.047,0.)+.062*max(1.799-z,0.);
    let flank=s.x-breadth+.274*max(dy-.421,0.)+.407*max(.296-dy,0.);
    let side=-soft(-flank,.796*(ceiling-dy),.134);
    let ends=abs(z-1.899)-.429;
    let skin=fillet(side,max(ends,floorY-dy),.06);
    h=nearPart(h,skin,3.);
    let sill=window.x;
    let pane=max(abs(z-1.885)-.319,sill-dy);
    h=nearPart(h,fillet(skin-.009,pane,.01),5.);
    let hood=max(z-1.836+.335*s.x,1.429-z);
    h=nearPart(h,fillet(skin-.027,max(hood,.393-dy),.024),1.);
    let chin=sill-.024-.064*smoothstep(1.865,2.138,z);
    let keel=max(abs(z-1.903)-.417,dy-chin);
    h=nearPart(h,fillet(skin-.018,keel,.021),1.);
    let trim=vec3f(flank-.018,dy-chin+.067,z-1.815);
    h=nearPart(h,rect3(trim,vec3f(.023,.031,.19),.021),2.);
    h=nearPart(h,rect3(trim-vec3f(.022,.0,.125),vec3f(.008,.012,.032),.006),7.);
    let railZ=clamp(z,1.774,2.142);
    let rib=vec3f(s.x-.193+.408*(railZ-1.774),dy-ceiling+.011,z-1.952);
    h=nearPart(h,rect3(rib,vec3f(.008,.018,.168),.007),2.);
    let forehead=vec3f(s.x,dy-ceiling-.013,z-1.815+.335*s.x);
    h=nearPart(h,rect3(forehead,vec3f(.197,.018,.026),.011),2.);
    let ridge=vec3f(s.x,dy-ceiling-.007,z-1.982);
    h=nearPart(h,rect3(ridge,vec3f(.006,.01,.165),.005),2.);
    // Fastened rail holds the reflective shield proud of the pressure vessel.
    let hinge=vec3f(s.x-.178,y+.134,z-.975);
    h=nearPart(h,rect3(hinge,vec3f(.013,.03,.306),.006),3.);
    let track=vec3f(s.x-.064,y+.164,z-.984);
    h=nearPart(h,rect3(track,vec3f(.023,.026,.47),.017),2.);
    let railT=vec3f(s.x-.197+.394*k,y+.071,z-1.03);
    let flange=vec3f(railT.xy,railT.z-.153*clamp(round(railT.z/.153),-2.,2.));
    h=nearPart(h,rect3(flange,vec3f(.026,.061,.012),.009),2.);
    // Thin edge metal around the lower part of the panoramic windshield.
    let seal=vec3f(flank-.009,dy-sill,z-1.906);
    h=nearPart(h,rect3(seal,vec3f(.012,.008,.243),.005),4.);
    let cheek=vec3f(flank-.014,dy-.244+.146*k,z-1.927);
    let panel=fillet(abs(cheek.x)-.008,abs(cheek.y)-.019,.005);
    h=nearPart(h,max(panel,abs(cheek.z)-.177),3.);
    let hoodRake=vec3f(s.x-.171+.257*k,dy-ceiling+.017,z-1.961);
    h=nearPart(h,rect3(hoodRake,vec3f(.009,.009,.126),.008),3.);
    return h;
}
// In each octant the hinge pin runs along the tangent. Inverse-rotate
// the distance query about its fixed axis, including the curved backer.
const hingeRT=vec2f(.49,1.16);
fn vaneSpace(a:vec2f,t:f32)->vec3f {
    let rt=rot(vec2f(a.x,t)-hingeRT,.69*drive.y)+hingeRT;
    return vec3f(rt.x,a.y,rt.y);
}
fn bellProfile(u:f32)->f32 {return .49-.133*u-.268*sq(u);}

// Split hinge bosses, twin telescoping links and the segmented induction drum.
// The upper link follows a hard point on the leaf. The barrel stays the same length.
fn inductionDrum(a:vec2f,t:f32,r:f32,radial:f32)->vec2f {
    let pin=vec3f(a.x-hingeRT.x,abs(a.y),t-hingeRT.y);
    var h=vec2f(fillet(length(pin.xz)-.043,pin.y-.132,.008),3.);
    h=nearPart(h,sleeve(length(pin.xz),pin.y-.113,.038,.012,.013,.006),4.);
    h=nearPart(h,fillet(length(pin.xz)-.023,pin.y-.138,.005),2.);
    let seat=vec3f(.435,.062,1.174);
    let socket=rot(vec2f(.38,1.519)-hingeRT,-.69*drive.y)+hingeRT;
    let end=vec3f(socket.x,.062,socket.y);
    let shaft=normalize(end-seat);
    let q=vec3f(a.x,pin.y,t);
    h=nearPart(h,rail(q,seat,seat+.172*shaft,.018,.018),3.);
    h=nearPart(h,rail(q,seat+.163*shaft,seat+.18*shaft,.02,.02),4.);
    h=nearPart(h,rail(q,seat+.167*shaft,end,.01,.01),2.);
    h=nearPart(h,length(q-end)-.023,4.);
    let index=clamp(round((t-1.575)/.081),-4.,4.);
    let strip=vec3f(r-radial+.076,a.y,t-1.575-.081*index);
    h=nearPart(h,rect3(strip,vec3f(.015,.047,.009),.005),2.);
    h=nearPart(h,rect3(strip-vec3f(.015,0,0),vec3f(.003,.02,.004),.001),6.);
    let lip=length(vec2f(r-.133,t-2.047));
    h=nearPart(h,lip-.018,2.);
    h=nearPart(h,sleeve(r,t-2.091,.116,.007,.012,.005),6.);
    return h;
}
// The pressure vessel stops short of the aft end. Eight separate vanes form
// the open outer cage and reveal a hot core between them from behind.
fn lantern(s:vec3f)->vec2f {
    let t=-s.z;
    let r=length(s.xy);
    let a=sector(s.xy,8.);
    let rib=sector(s.xy,32.);
    let u=clamp((t-1.131)/1.076,0.,1.);
    let radial=bellProfile(u);
    var h=vec2f(fillet(r-.391,abs(t-.86)-.34,.037),3.);
    h=nearPart(h,sleeve(r,t-.815,.439,.096,.115,.052),1.);
    h=nearPart(h,sleeve(r,t-.925,.458,.041,.032,.01),2.);
    h=nearPart(h,sleeve(r,t-1.094,.463,.043,.049,.014),4.);
    h=nearPart(h,sleeve(r,t-1.154,.471,.048,.037,.016),2.);
    h=nearPart(h,rect3(vec3f(rib.x-.435,rib.y,t-1.001),vec3f(.047,.012,.097),.009),2.);
    h=nearPart(h,sleeve(r,t-1.025,.399,.012,.047,.005),6.);
    let heat=fillet(r-radial+.079,abs(t-1.535)-.456,.068);
    h=nearPart(h,heat,6.);
    var leaf=vec3f(a,t);
    var radius=r;
    var profile=radial;
    var fraction=u;
    // Keep moving-surface IDs stable through zero hinge travel so the
    // emissive strip does not change intensity on the first open frame.
    let tag=select(0.,10.,any(drive!=vec4f(0.)));
    if drive.y>0. {
        leaf=vaneSpace(a,t);
        radius=length(leaf.xy);
        fraction=clamp((leaf.z-1.131)/1.076,0.,1.);
        profile=bellProfile(fraction);
    }
    // Inverse rotation can move a query behind the folded radial axis.
    // Cut that image away or it produces a false second cage down the bore.
    let gate=select(-10.,-leaf.x,drive.y>0.);
    let vane=abs(leaf.y)-(.115-.093*fraction);
    let arm=fillet(abs(radius-profile)-.037,max(vane,abs(leaf.z-1.64)-.527),.022);
    h=nearPart(h,max(gate,arm),1.+tag);
    let lining=fillet(abs(radius-profile+.063)-.017,max(vane-.011,abs(leaf.z-1.624)-.476),.011);
    h=nearPart(h,max(gate,lining),3.+tag);
    let spine=fillet(abs(radius-profile-.033)-.012,max(abs(leaf.y)-.023,abs(leaf.z-1.623)-.465),.008);
    h=nearPart(h,max(gate,spine),2.+tag);
    h=nearPart(h,sleeve(r,t-1.546,radial-.079,.011,.013,.006),4.);
    h=nearPart(h,sleeve(r,t-1.83,radial-.076,.012,.023,.007),3.);
    h=nearPart(h,fillet(r-.111,abs(t-2.114)-.103,.027),2.);
    h=nearPart(h,sleeve(r,t-2.206,.091,.012,.018,.007),4.);
    h=nearPart(h,fillet(r-.073,abs(t-2.219)-.011,.008),6.);
    // Swept skids remain outside the bell. Their tips are open to the sky.
    let strut=vec3f(s.x-.223+.071*u,s.y+.521-.127*sq(u),t-1.619);
    h=nearPart(h,rect3(strut,vec3f(.037,.028,.693),.021),1.);
    h=nearPart(h,rail(s,vec3f(.21,-.513,-1.493),vec3f(.193,-.356,-1.256),.032,.057),2.);
    let tip=vec3f(rib.x-.506,rib.y,t-.982);
    h=nearPart(h,rect3(tip,vec3f(.017,.017,.079),.009),2.);
    let hoop=vec3f(a.x-radial+.067,a.y,t-1.633);
    let ds=abs(fract(hoop.z/.084+.5)-.5)*.084-.006;
    h=nearPart(h,max(max(abs(hoop.x)-.007,ds),abs(hoop.z)-.376),3.);
    let plate=vec3f(radius-profile-.042,leaf.y,leaf.z-1.728);
    h=nearPart(h,max(gate,rect3(plate,vec3f(.011,.033,.198),.009)),2.+tag);
    h=nearPart(h,max(gate,rect3(plate-vec3f(.012,0,.035),vec3f(.004,.011,.086),.003)),6.+tag);
    if any(drive!=vec4f(0.)) {
        let drum=inductionDrum(a,t,r,radial);
        h=nearPart(h,drum.x,drum.y);
    }
    h=nearPart(h,rect3(strut-vec3f(0,.021,.226),vec3f(.014,.012,.399),.009),2.);
    return h;
}
fn field(p:vec3f)->vec2f {
    let s=vec3f(abs(p.x),p.y,p.z);
    let q=podLocal(s);
    let bound=max(length(q.xy)-.287,abs(q.z)-.632);
    var h=vec2f(bound,0.);
    if bound<.103 {h=turbine(q);}
    // A finite box must enclose each skipped part along all three axes.
    // Region zero advances a ray, but cannot shade or cast a penumbra.
    let bracket=rect3(s-vec3f(.82,-.113,.049),vec3f(.46,.274,.423),0.);
    if bracket<.104 {
        let wing=mounts(s);
        h=nearPart(h,wing.x,wing.y);
    } else {h=nearPart(h,bracket,0.);}
    let bulk=rect3(vec3f(s.x,s.y+.031,s.z+.154),vec3f(.683,.605,.839),0.);
    if bulk<.098 {
        let b=habitat(s);
        h=nearPart(h,b.x,b.y);
    } else {h=nearPart(h,bulk,0.);}
    let bridge=rect3(vec3f(s.x,s.y-.281,s.z-1.16),vec3f(.518,.539,1.206),0.);
    if bridge<.098 {
        let d=flightDeck(s);
        h=nearPart(h,d.x,d.y);
    } else {h=nearPart(h,bridge,0.);}
    // Include the entire swept silhouette in the step-only bound.
    let extent=select(vec2f(.56,.58),vec2f(.96),any(drive!=vec4f(0.)));
    let bell=rect3(vec3f(s.xy,s.z+1.409),vec3f(extent,.929),0.);
    if bell<.098 {
        let g=lantern(s);
        h=nearPart(h,g.x,g.y);
    } else {h=nearPart(h,bell,0.);}
    return h;
}
