// Closed shapes for the flight recorder, maintenance marks and service hatch.
// The derivative estimate fp is in model units, the same as the widths below.
fn ink(d:f32,fp:f32)->f32 {return 1.-smoothstep(-.56*fp,.56*fp,d);}
fn glyphBox(xy:vec2f,extent:vec2f,corner:f32)->f32 {
    let d=abs(xy)-extent+corner;
    return length(max(d,vec2f(0)))+min(0.,max(d.x,d.y))-corner;
}
// A cut stencil. Two cuts stop it reading as a pair of emissive windows.
fn fleetNumber(st:vec2f,fp:f32)->f32 {
    let uv=vec2f(st.x-.098*st.y,st.y);
    let left=abs(glyphBox(uv+vec2f(.025,0),vec2f(.016,.028),.009))-.0044;
    let q=uv-vec2f(.024,0);
    let right=max(abs(glyphBox(vec2f(q.x,abs(q.y)-.014),vec2f(.015,.014),.006))-.0044,-.009-q.x);
    return ink(min(left,right),fp);
}
// Thick double glazing. Project the light sources and dark mullions behind
// the outer surface so that the window detail slides with the eye in a crop.
fn cabin(p:vec3f,n:vec3f,v:vec3f,fp:f32)->Coat {
    let q=vec3f(p.x,p.y-.071*sculpt().x,p.z);
    let ray=refract(-v,n,.73);
    let glaze=vec3f(.009,.03,.053);
    var emission=vec3f(0.);
    var frame=0.;
    var tint=.35;
    if p.z>1.37 {
        let window=windowSection(q.z);
        let sill=window.x;
        let x=abs(q.x)/window.y;
        let joint=abs(q.z-1.871+.331*abs(q.x));
        let mullion=min(joint-.009,min(abs(q.z-2.118)-.007,abs(x-.81)*.21-.006));
        frame=ink(min(mullion,min(q.y-sill-.012,2.187-q.z)),fp);
        let floorT=clamp((q.y-.31)/max(-ray.y,.001),.0,.36);
        let console=q+ray*floorT;
        let lamp=abs(abs(console.x)-.102)+.18*abs(console.z-1.929);
        let back=q+ray*clamp((q.z-1.784)/max(-ray.z,.001),.024,.341);
        let bulkhead=abs(abs(back.x)-.123);
        let brace=1.-smoothstep(.012,.021,bulkhead);
        let panel=ink(glyphBox(vec2f(abs(console.x)-.094,console.z-1.935),vec2f(.049,.021),.005),fp);
        let strip=ink(abs(back.y-.43)-.004,fp)*ink(abs(back.x)-.218,fp);
        let mask=abs(fract(back.x*17.2)-.5);
        let far=exp(-128.*abs(back.y-.448-.032*abs(back.x)));
        let roof=exp(-93.*abs(q.z+.56*abs(q.x)-1.913));
        let dots=ink(abs(fract(console.x*38.)-.5)*.025-.005,fp)*exp(-114.*abs(console.z-1.843));
        let keys=ink(abs(fract(console.x*98.)-.5)*.0102-.003,fp);
        emission=vec3f(.061,.229,.316)*panel*(.26+.74*keys);
        emission+=vec3f(.419,.237,.096)*strip*mix(.73,.16,smoothstep(.14,.46,mask));
        emission+=vec3f(.061,.228,.331)*far+vec3f(.039,.083,.115)*roof+vec3f(.423,.217,.143)*dots;
        emission+=vec3f(.014,.031,.055)*exp(-9.*lamp);
        emission*=1.-.931*brace;
        tint=.382+.399*exp(-9.*abs(q.y-sill))+.171*brace;
    } else {
        let hem=.147+.135*p.z+.167*sq(p.z);
        let uv=vec2f(p.z+.196,p.y+.055-hem+.064);
        let bay=round(uv.x/.087);
        let cabin=uv+ray.zy*.039;
        frame=ink(abs(uv.x-bay*.087)-.004,fp);
        let line=ink(glyphBox(vec2f(cabin.x-bay*.087,cabin.y+.007),vec2f(.032,.006),.002),fp);
        let amber=vec3f(.618,.263,.083);
        emission=mix(amber,vec3f(.21,.333,.513),.5+.5*sin(bay*7.13))*line;
        emission*=smoothstep(-.53,.09,sin(3.117*bay+.54));
        tint=.55+.12*sin(bay*22.);
    }
    return Coat(mix(glaze*tint,vec3f(.031,.032,.036),frame),n,.146+.238*frame,.49+.23*frame,emission*(1.-frame));
}
// The vanes rotate but their etched seams and heat scores stay on the
// original shell. Lighting and reflected heat use the actual hit position.
fn vaneRest(p:vec3f)->vec3f {
    let stepA=6.28318531/8.;
    let angle=stepA*round(atan2(p.y,p.x)/stepA);
    let leaf=vaneSpace(rot(p.xy,-angle),-p.z);
    return vec3f(rot(leaf.xy,angle),-leaf.z);
}
fn reactorHue()->vec3f {
    let ion=smoothstep(.48,1.,drive.z+.36*drive.w);
    return mix(vec3f(1.,.263,.035),vec3f(.387,.784,1.),ion);
}
fn reactorLight(p:vec3f,n:vec3f,base:vec3f,metal:f32)->vec3f {
    // Closest facing point on the radiating drum. The front collar screens
    // the habitat, and the skids see a second source at the nozzle.
    let t=clamp(-p.z,1.175,1.97);
    let radius=bellProfile((t-1.131)/1.076)-.09;
    let point=vec3f(p.xy*radius/max(.001,length(p.xy)),-t);
    let toShell=point-p;
    let toFlame=vec3f(0,0,-2.31)-p;
    let size=dot(toShell,toShell);
    let cosine=saturate(.17+.83*dot(n,toShell)*inverseSqrt(size+.0004));
    let chamber=(.043+4.62*sq(drive.z))*cosine/(1.+17.*size);
    let plume=drive.w*saturate(dot(n,normalize(toFlame))+.08)/(1.+5.*dot(toFlame,toFlame));
    let response=mix(base,vec3f(.109,.119,.131),.53*metal);
    return response*reactorHue()*(chamber+8.*plume)*smoothstep(.916,1.2,-p.z);
}
fn pigment(worldPoint:vec3f,n:vec3f,v:vec3f,region:f32,fp:f32)->Coat {
    var p=worldPoint;
    var id=region;
    if region>10. {
        if drive.y>0. {p=vaneRest(worldPoint);}
        id=region-10.;
    }
    let s=vec3f(abs(p.x),p.yz);
    let q=podLocal(s);
    let side=s.x>.863+.108*sculpt().y;
    let hot=p.z< -.738;
    let weight=frameRig().w;
    let width=clamp(fp/max(.35,abs(dot(n,v))),.0002,.024);
    if id==5. {return cabin(p,n,v,width);}
    let resolved=1.-smoothstep(.0022,.0094,width);
    let flecks=1.-smoothstep(.00066,.0028,width);
    let low=grain3(p*6.);
    let med=grain3(p*27.);
    var grit=.5;
    var micro=vec3f(0.);
    if resolved>.001 {
        grit=mix(.5,grain3(p*86.),resolved);
        micro=vec3f(grit-.5,grain3(p*112.)-.5,grain3(p*99.+7.)-.5)*resolved;
        if flecks>.001 {
            micro+=flecks*(vec3f(grain3(p*367.),grain3(p*379.+.18),grain3(p*309.-.29))-.5);
        }
    }
    // Keep the ceramic faces quiet. Every high-contrast break follows a
    // hinge, an air brake, an access plate or a segment of the pressure hull.
    var edge=1.;
    var cut=1.;
    var warning=0.;
    var decals=0.;
    var charcoal=0.;
    var plating=0.;
    var grime=0.;
    let orange=vec3f(.581,.069,.013);
    var base=vec3f(.442,.441,.42);
    var rough=.375;
    var metal=.107;
    var glow=vec3f(0.);
    if side {
        let front=q.z-.068*q.y;
        let joint=q.z-.126*q.x;
        // Arclength through +X, absolute value gives a closed seam at -X.
        let arc=atan2(abs(q.y),q.x)*.25;

        let hatch=glyphBox(vec2f(q.z-.25,q.y-.008),vec2f(.099,.07),.023);
        edge=min(abs(joint-.013),abs(front-.433));
        edge=min(edge,min(abs(q.y+.174),abs(arc-.189)));
        if q.x>.094 {edge=min(edge,abs(hatch));}
        cut=min(abs(joint+.109)-.008,abs(front-.478)-.006);
        let stripe=front-.39-.163*q.x;
        warning=ink(abs(stripe)-.021,width)+ink(abs(stripe+.047)-.004,width);
        warning*=smoothstep(.009,.026,abs(q.x+.118));
        charcoal=ink(.491-front,width)*.96;
        if q.x>.131 {
            // Mirror the housing, then undo that reflection for the stencil.
            decals=fleetNumber(vec2f((.25-q.z)*sign(p.x),q.y-.007),width);
            let access=length(vec2f(q.z-.084,q.y+.045));
            edge=min(edge,abs(access-.076));
            let tick=abs(fract(166.*q.z)-.5);
            let bars=ink(glyphBox(vec2f(q.z-.246,q.y+.039),vec2f(.038,.005),.002),width);
            let alignment=ink(abs(arc-.122)-.013,width)*ink(abs(q.z-.113)-.061,width);
            let bar=ink(abs(fract((q.z-.086)*42.)-.5)*.024-.006,width);
            decals=max(decals,alignment*bar);
            decals=max(decals,bars*(.62+.38*ink(tick*.006-.002,width)));
        }
        grime=exp(-19.*abs(joint+.036))*.89+exp(-47.*abs(front-.502))*.31;
        plating=.21*step(q.y,-.161)+.27*step(front,.039);
    } else if s.x>.647 {
        // The exposed spars between the fuselage and pods are dedicated parts.
        edge=min(abs(s.x-.747),abs(s.x-.904));
        edge=min(edge,abs(s.z-.177));
        let witness=abs(s.x-.891);
        warning=ink(witness-.009,width)*ink(.111-s.z,width);
        plating=.283;
    } else if hot {
        let t=-p.z;
        let r=length(s.xy);
        let a=sector(s.xy,8.);
        let u=clamp((t-1.131)/1.076,0.,1.);
        let local=abs(a.y)+.097*u;
        edge=min(abs(t-1.394),abs(t-1.881));
        edge=min(edge,min(abs(local-.073),abs(t-.801)));
        warning=ink(abs(t-.832)-.017,width)*ink(.12-abs(a.y),width);
        let gap=abs(a.y);
        let breaks=ink(abs(gap-.047)-.006,width)*ink(abs(t-1.427)-.046,width);
        decals=max(decals,breaks);
        edge=min(edge,min(abs(t-1.259),abs(t-1.82+.83*gap)));
        charcoal=ink(2.046-t,width);
        plating=.44*step(.779,t)*step(t,.886);
        grime=.46*smoothstep(1.462,2.237,t);
        let heatBand=exp(-37.*abs(r-.395))*exp(-12.*abs(t-1.075));
        glow+=vec3f(.404,.102,.019)*heatBand;
    } else if p.z<.44 {
        let z=p.z;
        let crown=abs(s.x-.219+.274*max(.072+z,0.));
        let hatch=glyphBox(vec2f(s.x-.139,z+.031),vec2f(.062,.123),.023);
        edge=min(crown,min(abs(z+.529-.218*sq(s.x)),abs(z-.137+.24*s.x)));
        if s.y>.125 {edge=min(edge,abs(hatch));}
        let ring=length(vec2f(p.x,z+.341));
        if s.y>.28 {
            cut=min(cut,abs(ring-.163)-.0036);
            let south=step(z,-.388);
            warning=ink(abs(ring-.184)-.009,width)*south;
            let sideBar=ink(glyphBox(vec2f(s.x-.146,z+.027),vec2f(.038,.068),.011),width);
            charcoal=sideBar*.86;
            if p.x>.019 {
                decals=fleetNumber(vec2f(-z-.045,p.x-.07),width);
            }
            let hinge=ink(glyphBox(vec2f(s.x-.159,z+.035),vec2f(.018,.038),.004),width);
            warning=max(warning,hinge*.87);
        }
        if s.x>.36 {
            let band=s.y-.226-.167*z;
            edge=min(edge,abs(band));
            warning=max(warning,ink(abs(z+.52)-.013,width)*smoothstep(.186,.251,s.y));
        }
        if s.y< -.15 {
            let stencil=ink(glyphBox(vec2f(s.z+.082,s.y+.427),vec2f(.103,.017),.005),width);
            let mark=ink(abs(fract(47.*s.z+.13)-.5)*.021-.006,width);
            decals=stencil*mark;
            edge=min(edge,abs(s.y+.44));
        }
        plating=.45*step(.218,s.x);
        grime=.52*exp(-34.*abs(z+.624))+.33*exp(-22.*abs(ring-.125));
    } else {
        let z=p.z;
        let stride=s.x+.103*max(z-1.746,0.);
        let line=abs(z-.716-.26*s.x);
        edge=min(line,min(abs(z-1.362+.274*s.x),abs(stride-.14)));
        if z>1.54 {edge=min(edge,abs(z-1.698-.157*p.y));}
        cut=abs(z-1.488-.123*s.x)-.012;
        warning=ink(abs(z-1.552-.123*s.x)-.009,width);
        charcoal=ink(2.143-z,width);
        plating=.2*step(.122,stride);
        let tap=glyphBox(vec2f(s.x,z-1.062),vec2f(.054,.171),.027);
        edge=min(edge,abs(tap));
        let vent=ink(tap,width)*ink(abs(s.x)-.033,width)*ink(abs(z-1.089)-.092,width);
        decals=vent*(.75+.241*cos(z*219.));
        let flange=ink(abs(z-1.48)-.021,width);
        charcoal=max(charcoal,flange*.87);
        grime=.56*exp(-20.*abs(z-1.54));
    }
    let reveal=ink(edge-.0021,width);
    let rim=ink(edge-.0048,width)-reveal;
    let seam=max(ink(cut,width),reveal);
    if id==1. {
        base*=1.-plating*.41;
        base=mix(base,vec3f(.053,.059,.062),saturate(charcoal));
        base=mix(base,orange,saturate(warning));
        base=mix(base,vec3f(.019,.024,.028),decals);
        base*=1.-weight*.768*seam;
        rough+=weight*.119*seam;
    }
    if id==2. {
        base=vec3f(.174,.186,.198);
        if s.y< -.211 && s.z> -.444 && s.z<.481 {
            let lip=ink(abs(s.x-.091)-.027,width);
            let marker=ink(abs(s.y+.473)-.009,width);
            base=mix(base,orange,lip*marker);
        }
        rough=.317;metal=.859;
    }
    if id==3. {
        base=vec3f(.027,.033,.039);
        rough=.46;metal=.566;
    }
    if id==4. {
        base=vec3f(.468,.267,.104);
        rough=.263;metal=.932;
    }
    if id==6. {
        let t=-p.z;
        let coil=.74+.239*sin(68.*t);
        glow=vec3f(8.57,2.63,.339)*coil;
        if any(drive!=vec4f(0.)) {
            let pulse=.78+.22*cos(23.*t-7.2*drive.x);
            let endcap=smoothstep(2.12,2.2,t);
            // Preserve a dark trough at idle so the shoulder of the display
            // transform does not flatten every breath into a steady lamp.
            let flux=.085+18.*sq(drive.z)+drive.w*(8.+26.*endcap);
            let coilLight=coil*pulse+.58*endcap;
            let emitter=mix(1.,.36*drive.z+.19,step(10.,region));
            glow=reactorHue()*flux*coilLight*emitter;
        }
        base=vec3f(.044,.018,.004);
    }
    if id==7. {
        if side {
            glow=vec3f(.413,2.63,5.4);
            if q.y>.232 {glow=select(vec3f(4.8,.11,.013),vec3f(.045,4.16,1.28),p.x>0.);}
            if q.z< -.291 {glow*=.71+.29*cos(196.*length(q.xy));}
        } else {glow=vec3f(3.18,4.36,5.31);}
        base=vec3f(.021,.046,.093);
    }
    if id==8. {base=orange;rough=.38;metal=.156;}
    // Surface roughness rises just beyond the fairing joints, strongest at
    // receiver edges. Flecks are filtered in model units before sampling.
    let nearEdge=exp(-79.*edge);
    let scored=nearEdge*smoothstep(.383,.668,.54*grit+.46*med);
    let weather=(grime+.731*scored+.336*nearEdge)*(.44+.48*med+.39*grit);
    base*=1.-weight*(.357*weather+.14*(.5-low)+.17*(.5-med)+.14*(.5-grit));
    rough+=weight*(.154*weather+.094*(med-.5)+.123*(grit-.5));
    let tangent=select(vec3f(.081,.023,-.008),vec3f(.006,.013,.074),side);
    let sn=normalize(n+weight*(micro*.067+select(vec3f(0),tangent*rim,id==1.)));
    if hot && any(drive!=vec4f(0.)) {
        glow+=reactorLight(worldPoint,sn,base,metal);
    }
    return Coat(base,sn,clamp(rough,.135,.849),metal,glow);
}
