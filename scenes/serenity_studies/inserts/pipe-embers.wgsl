// Inserts study: bouncing half-comet / half-smoldering-ember fireflies
// ricocheting through the exterior copper feed line's clear quartz sight glass
// toward the engine (from Lens[25] to Lens[26]).
// Each ember follows a closed-form C1-rounded circular billiard trajectory
// inside the quartz bore; its comet tail traces 12 true historical segments
// along that exact bouncing path (smooth parabolic micro-rounded wall kisses,
// zero razor Pong corners, ZERO sideways comets).
// Three-tier hierarchy: hero molten craggy coals, mid agile smolder-comets,
// and nimble darting golden needle-sparks. Wall kisses emit pinpoint spark
// bursts detaching from the fixed quartz contact point and subtle anisotropic
// warm refraction rings on the curved inner glass wall.
// Drawn additively after the hull and before the glass, occluded by depth and
// strictly bounded to sight-glass spans so dark collars never turn milky.
{{VIEW}}
@group(3) @binding(0) var {{Z}}:texture_depth_multisampled_2d;

fn hash1(n:f32)->f32 {return fract(sin(n*127.1+311.7)*43758.5453);}
fn hash3(p:vec3f)->f32 {return fract(sin(dot(p,vec3f(127.1,311.7,74.7)))*43758.5453);}
fn n2(p:vec2f)->f32 {
    let i=floor(p); let f=fract(p);
    let u=f*f*(3.-2.*f);
    let a=hash1(i.x+i.y*57.);
    let b=hash1(i.x+1.+i.y*57.);
    let c=hash1(i.x+(i.y+1.)*57.);
    let d=hash1(i.x+1.+(i.y+1.)*57.);
    return mix(mix(a,b,u.x),mix(c,d,u.x),u.y);
}
fn n3(p:vec3f)->f32 {
    let i=floor(p); let f=fract(p);
    let u=f*f*(3.-2.*f);
    let n000=hash3(i+vec3f(0.,0.,0.)); let n100=hash3(i+vec3f(1.,0.,0.));
    let n010=hash3(i+vec3f(0.,1.,0.)); let n110=hash3(i+vec3f(1.,1.,0.));
    let n001=hash3(i+vec3f(0.,0.,1.)); let n101=hash3(i+vec3f(1.,0.,1.));
    let n011=hash3(i+vec3f(0.,1.,1.)); let n111=hash3(i+vec3f(1.,1.,1.));
    let nx00=mix(n000,n100,u.x); let nx10=mix(n010,n110,u.x);
    let nx01=mix(n001,n101,u.x); let nx11=mix(n011,n111,u.x);
    return mix(mix(nx00,nx10,u.y),mix(nx01,nx11,u.y),u.z);
}
// Incandescence ramp matching the engine's smolder-comet blackbody palette
// (deep cherry -> molten amber -> white-gold).
fn fireCol(x:f32)->vec3f {
    let k=max(0.,x);
    return vec3f(1.20*k,.50*k*k,.13*k*k*k);
}
fn inSpan(s:f32)->f32 {
    let e=.012;
    let a=smoothstep(Lens[27].x,Lens[27].x+e,s)*(1.-smoothstep(Lens[27].y-e,Lens[27].y,s));
    let b=smoothstep(Lens[27].z,Lens[27].z+e,s)*(1.-smoothstep(Lens[27].w-e,Lens[27].w,s));
    let c=smoothstep(Lens[28].x,Lens[28].x+e,s)*(1.-smoothstep(Lens[28].y-e,Lens[28].y,s));
    return max(a,max(b,c));
}
// Exact closest distance, segment parameter u in [0,1], and ray depth tRay
// between ray (ro + t*rd, t>=0) and 3D segment (p0 -> p1).
fn raySeg(ro:vec3f,rd:vec3f,p0:vec3f,p1:vec3f)->vec3f {
    let ab=p1-p0;
    let ao=ro-p0;
    let ab2=max(dot(ab,ab),1.e-10);
    let d_ab=dot(rd,ab);
    let ao_ab=dot(ao,ab);
    let ao_d=dot(ao,rd);
    let denom=max(ab2-d_ab*d_ab,1.e-10);
    let u=clamp((ao_ab-d_ab*ao_d)/denom,0.,1.);
    let t=max(0.,u*d_ab-ao_d);
    let diff=(ro+rd*t)-(p0+ab*u);
    return vec3f(length(diff),u,t);
}
// Intersect ray (ro + t*rd) with cylinder of axis (a, dir) and radius R.
// Returns vec2f(tNear, tFar); negative values or tNear > tFar mean miss.
fn rayCyl(ro:vec3f,rd:vec3f,a:vec3f,dir:vec3f,R:f32)->vec2f {
    let oc=ro-a;
    let rdP=rd-dir*dot(rd,dir);
    let ocP=oc-dir*dot(oc,dir);
    let A=dot(rdP,rdP);
    if A<1.e-8 {return vec2f(-1.,-1.);}
    let B=dot(ocP,rdP);
    let C=dot(ocP,ocP)-R*R;
    let disc=B*B-A*C;
    if disc<0. {return vec2f(-1.,-1.);}
    let sq=sqrt(disc);
    return vec2f((-B-sq)/A,(-B+sq)/A);
}
// Per-ember physical parameters bundled so position, bounce events, and
// culling share identical constants.
struct EmberParams {
    kind:f32,      // [0..1] <0.38 needle-spark, <0.78 mid coal, >=0.78 hero coal
    v:f32,         // axial surge speed (strictly positive toward engine)
    rWall:f32,     // inner circular billiard radius (cleanly inside R*0.82)
    alpha:f32,     // chord half-angle
    sgn:f32,       // +1 or -1 orbital ricochet handedness
    phi0:f32,      // initial angle on inner bore
    chordLen:f32,  // straight chord length between consecutive wall vertices
    vLat:f32,      // lateral bounce speed along chord
    chordDur:f32,  // seconds per chord
    cornerC:f32,   // C1 quadratic Bezier corner-rounding fraction on each side of bounce
    phase0:f32,    // bounce phase offset
    sOff:f32,      // axial start phase
}
fn emberParams(seed:f32, radius:f32, speed:f32)->EmberParams {
    let kind=hash1(seed+11.);
    let isNeedle=kind<.38;
    let isHero=kind>=.78;
    // Speed hierarchy: heavy hero coals cruise, mid comets weave, needle sparks whip past.
    let tierSpd=select(select(.90+.30*hash1(seed+3.),.68+.22*hash1(seed+3.),isHero),1.20+.35*hash1(seed+3.),isNeedle);
    let v=speed*tierSpd;
    // Inner bounce circle sits cleanly inside the R*0.82 inner quartz wall so wall kisses feel real.
    let rWall=radius*select(mix(.55,.72,hash1(seed+31.)),mix(.59,.745,hash1(seed+31.)),isNeedle);
    // Mix of grazing skimmers and bold diagonal cross-tube ricochets.
    let alpha=mix(.60,1.32,hash1(seed+5.));
    let sgn=select(-1.,1.,hash1(seed+7.)>.5);
    let phi0=6.2831853*hash1(seed+9.);
    let chordLen=max(2.*rWall*sin(alpha),.0025);
    // Lateral bounce speed keeps bounces lively and diagonal.
    let latMul=select(select(.68+.62*hash1(seed+15.),.58+.46*hash1(seed+15.),isHero),.88+.64*hash1(seed+15.),isNeedle);
    let vLat=v*latMul;
    let chordDur=chordLen/max(vLat,1.e-6);
    // Physical corner rounding: heavier coals curve wider with inertia; nimble sparks still arc smoothly (zero Pong V-angles).
    let baseC=select(select(mix(.105,.16,hash1(seed+37.)),mix(.13,.19,hash1(seed+37.)),isHero),mix(.085,.13,hash1(seed+37.)),isNeedle);
    // Slightly tighten rounding on very steep chords so turns stay crisp without stalling.
    let cornerC=clamp(baseC*mix(1.06,.84,smoothstep(.8,1.32,alpha)),.075,.20);
    let phase0=hash1(seed+21.)*17.;
    let sOff=hash1(seed);
    return EmberParams(kind,v,rWall,alpha,sgn,phi0,chordLen,vLat,chordDur,cornerC,phase0,sOff);
}
fn chordVert(ep:EmberParams, idx:f32)->vec2f {
    let th=ep.phi0+ep.sgn*idx*(2.*ep.alpha);
    return vec2f(cos(th),sin(th))*ep.rWall;
}
fn axialS(ep:EmberParams, seed:f32, t:f32, span:f32)->f32 {
    return fract(ep.sOff+(t*ep.v+.0026*sin(t*2.7+seed*1.9))/span);
}
// Exact closed-form C1-smooth circular-billiard position inside the cylindrical
// quartz bore at time `t`. Quadratic Bezier fillets smoothly round every wall
// kiss (naturally decelerating as the ember skims the quartz and accelerating
// cleanly out along the exit chord), while a C1 mid-chord sin^2 bow gives
// organic pressurized-gas drift without breaking wall tangent continuity.
fn emberState(
    ep:EmberParams, seed:f32, t:f32, a:vec3f, dir:vec3f, p1:vec3f, p2:vec3f,
    span:f32
)->vec4f {
    let s=axialS(ep,seed,t,span);
    let bPhase=t/ep.chordDur+ep.phase0;
    let bIdx=floor(bPhase);
    let f=fract(bPhase);
    let c=ep.cornerC;
    let q0=chordVert(ep,bIdx);
    let q1=chordVert(ep,bIdx+1.);
    var q:vec2f;
    if f<c {
        // Exit half of quadratic Bezier fillet rounding vertex bIdx.
        let qPrev=chordVert(ep,bIdx-1.);
        let pA=mix(q0,qPrev,c);
        let pC=mix(q0,q1,c);
        let u=.5+.5*(f/c);
        let m=1.-u;
        q=m*m*pA+2.*m*u*q0+u*u*pC;
    } else if f>1.-c {
        // Entry half of quadratic Bezier fillet rounding vertex bIdx+1.
        let qNext=chordVert(ep,bIdx+2.);
        let pA=mix(q1,q0,c);
        let pC=mix(q1,qNext,c);
        let u=.5*((f-(1.-c))/c);
        let m=1.-u;
        q=m*m*pA+2.*m*u*q1+u*u*pC;
    } else {
        // Mid-chord glide with gentle C1 sin^2 pressurized-gas bow (zero slope at fillets).
        let fm=(f-c)/max(1.-2.*c,1.e-4);
        let chordV=q1-q0;
        let chordL=max(length(chordV),1.e-6);
        let chordPerp=vec2f(-chordV.y,chordV.x)/chordL;
        let sw=sin(3.14159265*fm);
        let bow=sw*sw*ep.rWall*.13*sin(bIdx*2.9+seed*4.3);
        q=mix(q0,q1,f)+chordPerp*bow;
    }
    let pos=a+dir*(s*span)+p1*q.x+p2*q.y;
    return vec4f(pos,s);
}
// Returns [0..1] flash strength right as an ember kisses the inner quartz wall.
fn bounceFlash(ep:EmberParams, t:f32)->f32 {
    let f=fract(t/ep.chordDur+ep.phase0);
    let edgeDist=min(f,1.-f);
    return exp(-edgeDist*26.);
}

@fragment fn embers(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let count=u32(Lens[28].z);
    if count==0u {discard;}
    camera();
    if channel!=0 {discard;}
    let rd=normalize(boreRay(pos.xy,{{SIGN}}));
    let z=textureLoad({{Z}},vec2i(pos.xy),0);
    let depth=depthAB.y/max(1.e-7,depthAB.x-z);
    let alongView=max(1.e-4,dot(rd,forwardAxis));
    let tScene=select(depth/alongView,1.e9,z>=1.);
    let surface=eye+rd*tScene;
    let a=Lens[25].xyz; let radius=Lens[25].w;
    let b=Lens[26].xyz; let clock=Lens[26].w; let speed=Lens[28].w;
    let span=length(b-a); let dir=(b-a)/span;
    let p1=normalize(cross(dir,vec3f(0.,1.,0.)));
    let p2=cross(dir,p1);
    let sSurf=dot(surface-a,dir)/span;
    let surfWindow=inSpan(sSurf);
    // Exact inner quartz cylinder hits (R*0.818) for anisotropic refraction rings & glass glints.
    let cylR=radius*.818;
    let cylT=rayCyl(eye,rd,a,dir,cylR);
    let hasNear=cylT.x>0. && cylT.x<tScene;
    let hasFar=cylT.y>0. && cylT.y<tScene;
    let nearP=eye+rd*max(cylT.x,0.);
    let farP=eye+rd*max(cylT.y,0.);
    let sNear=dot(nearP-a,dir)/span;
    let sFar=dot(farP-a,dir)/span;
    let nearWin=select(0.,inSpan(sNear),hasNear);
    let farWin=select(0.,inSpan(sFar),hasFar);
    let nearRel=nearP-(a+dir*(sNear*span));
    let farRel=farP-(a+dir*(sFar*span));
    let nearN=normalize(select(p1,nearRel,dot(nearRel,nearRel)>1.e-10));
    let farN=normalize(select(p1,farRel,dot(farRel,farRel)>1.e-10));
    let nearTan=cross(dir,nearN);
    let farTan=cross(dir,farN);
    let nearFres=.45+.85*pow(max(0.,1.-abs(dot(rd,nearN))),1.6);
    let farFres=.55+.75*pow(max(0.,1.-abs(dot(rd,farN))),1.4);
    let pixel=2.*extent.y/dims.y;
    var colour=vec3f(0.);

    for(var k=0u;k<count;k++){
        let seed=f32(k);
        let ep=emberParams(seed,radius,speed);
        let isNeedle=ep.kind<.38;
        let isHero=ep.kind>=.78;
        let e0=emberState(ep,seed,clock,a,dir,p1,p2,span);
        let headP=e0.xyz;
        let s0=e0.w;
        let vis=inSpan(s0);

        // Most recent wall bounce event (fixed contact point on inner quartz glass).
        let bPhaseNow=clock/ep.chordDur+ep.phase0;
        let bIdx=floor(bPhaseNow);
        let fNow=fract(bPhaseNow);
        let bAge=fNow*ep.chordDur;
        let tBounce=clock-bAge;
        let sBounce=axialS(ep,seed,tBounce,span);
        let bounceValid=bAge<.23 && sBounce<=s0+.002;
        let visBounce=select(0.,inSpan(sBounce),bounceValid);
        let thBounce=ep.phi0+ep.sgn*bIdx*(2.*ep.alpha);
        let nWall=p1*cos(thBounce)+p2*sin(thBounce);
        let tWall=cross(dir,nWall);
        // Fixed glass contact point on the actual inner quartz face (R*0.808).
        let pWall=a+dir*(sBounce*span)+nWall*(radius*.808);

        if vis<=0. && visBounce<=0. {continue;}

        let flash=pow(max(0.,sin(clock*(2.6+2.3*hash1(seed+17.))+seed*2.7)),24.)*select(1.,0.,isNeedle);
        let wallKiss=bounceFlash(ep,clock);
        let sputter=.80+.20*sin(clock*(13.+10.*hash1(seed+23.))+seed*7.1);
        let baseHeat=select(select(.62+.40*hash1(seed+13.),.70+.42*hash1(seed+13.),isHero),.88+.42*hash1(seed+13.),isNeedle);
        // Softly cap combined flare so hero coals keep molten vein texture even during a wall-kiss flash.
        let heatBoost=min(1.15,.90*flash+.52*wallKiss);
        let heat=(baseHeat+heatBoost)*sputter;

        // Clear 3-tier size & tail-duration hierarchy.
        let headR=select(
            select(mix(.00105,.00165,hash1(seed+29.)),mix(.00185,.00265,pow(hash1(seed+29.),.85)),isHero),
            mix(.00042,.00072,hash1(seed+29.)),
            isNeedle
        );
        let tailDur=select(
            select(mix(.19,.30,hash1(seed+19.)),mix(.25,.36,hash1(seed+19.)),isHero),
            mix(.14,.23,hash1(seed+19.)),
            isNeedle
        )*(1.+.18*flash);
        let dt=tailDur/12.;

        // A) Anisotropic warm quartz reflection & expanding refraction ring on the exact inner quartz cylinder.
        if nearWin>0. || farWin>0. {
            // Sliding warm glint cast onto far & near curved quartz faces by nearby flying ember.
            if vis>0. {
                let kissBoost=1.+1.6*wallKiss;
                let tierGlow=select(select(.95,1.40,isHero),.52,isNeedle);
                if farWin>0. {
                    let qs=farP-headP;
                    let d2s=dot(qs,qs);
                    if d2s<.00090 {
                        let axD=dot(qs,dir);
                        let circD=dot(qs,farTan);
                        let radD=dot(qs,farN);
                        let aniso2=axD*axD*1.65+circD*circD*.48+radD*radD*1.15;
                        let win=1.-smoothstep(.00025,.00090,d2s);
                        colour+=vis*farWin*farFres*heat*kissBoost*tierGlow*win
                            *vec3f(1.,.38,.07)*.00000072/(aniso2+.000040);
                    }
                }
                if nearWin>0. {
                    let qs=nearP-headP;
                    let d2s=dot(qs,qs);
                    if d2s<.00055 {
                        let axD=dot(qs,dir);
                        let circD=dot(qs,nearTan);
                        let radD=dot(qs,nearN);
                        let aniso2=axD*axD*1.85+circD*circD*.45+radD*radD*1.25;
                        let win=1.-smoothstep(.00014,.00055,d2s);
                        colour+=vis*nearWin*nearFres*heat*kissBoost*tierGlow*win
                            *vec3f(1.,.42,.08)*.00000038/(aniso2+.000044);
                    }
                }
            }
            // Whisper-subtle anisotropic refraction ring on the SAME curved quartz wall the ember kissed.
            // Same-wall normal gate (dot(cylN, nWall) > 0.35) prevents ghost rings projecting onto opposite glass.
            if visBounce>0. && !isNeedle {
                let ringTarget=.16+bAge*4.4;
                let ringDecay=exp(-bAge*13.5);
                let spotDecay=exp(-bAge*24.);
                let ringGain=select(.85,1.25,isHero);
                let ringCol=mix(vec3f(1.,.66,.24),vec3f(1.,.26,.03),saturate(bAge*7.));
                let farSame=smoothstep(.30,.72,dot(farN,nWall));
                if farWin>0. && farSame>0. {
                    let dw=farP-pWall;
                    let d2w=dot(dw,dw);
                    if d2w<.00032 {
                        let axW=dot(dw,dir)/.0034;
                        let circW=dot(dw,tWall)/.0098;
                        let radW=dot(dw,nWall)/.0032;
                        let ellR=sqrt(axW*axW+circW*circW+radW*radW);
                        let dr=(ellR-ringTarget)/.14;
                        let ring=exp(-dr*dr)*ringDecay;
                        let coreSpot=exp(-ellR*ellR*24.)*spotDecay;
                        let gFres=.35+.95*pow(max(0.,1.-abs(dot(rd,farN))),1.8);
                        colour+=visBounce*farWin*farSame*gFres*ringGain*(ring*.13+coreSpot*.22)*ringCol;
                    }
                }
                let nearSame=smoothstep(.35,.78,dot(nearN,nWall));
                if nearWin>0. && nearSame>0. {
                    let dw=nearP-pWall;
                    let d2w=dot(dw,dw);
                    if d2w<.00028 {
                        let axW=dot(dw,dir)/.0032;
                        let circW=dot(dw,tWall)/.0092;
                        let radW=dot(dw,nWall)/.0030;
                        let ellR=sqrt(axW*axW+circW*circW+radW*radW);
                        let dr=(ellR-ringTarget)/.14;
                        let ring=exp(-dr*dr)*ringDecay;
                        let coreSpot=exp(-ellR*ellR*26.)*spotDecay;
                        let gFres=.25+.85*pow(max(0.,1.-abs(dot(rd,nearN))),2.0);
                        colour+=visBounce*nearWin*nearSame*gFres*ringGain*(ring*.08+coreSpot*.14)*ringCol;
                    }
                }
            }
        }

        // B) Wall-impact pinpoint hot spark burst detaching off the fixed quartz contact point.
        if visBounce>0. {
            let tPin=dot(pWall-eye,rd);
            let dPin2=dot((eye+rd*max(tPin,0.))-pWall,(eye+rd*max(tPin,0.))-pWall);
            if tPin>0. && dPin2<.00038 {
                let bSeed=seed*13.7+bIdx*3.1;
                let impactTier=select(select(1.0,1.35,isHero),.72,isNeedle);
                // Tiny white-hot flash bead pinned directly at the glass impact site.
                if tPin<tScene {
                    let dPin=sqrt(dPin2);
                    let pinFoot=max(pixel*max(tPin,.02),.00018);
                    let pinR=max(.00046,pinFoot*.70)*(1.-.32*saturate(bAge*8.));
                    let pin=exp(-(dPin*dPin)/(pinR*pinR))*exp(-bAge*22.);
                    let halo=exp(-dPin/max(pinR*3.2,.0015))*exp(-bAge*15.)*.20;
                    colour+=visBounce*impactTier*(vec3f(1.,.93,.72)*pin*2.8+vec3f(1.,.42,.08)*halo);
                }
                // 3 crisp micro-sparks spraying inward & downstream off the fixed wall contact point.
                let burstN=select(select(2,3,isHero),1,isNeedle);
                for(var j=0;j<3;j++){
                    if j>=burstN {break;}
                    let fj=f32(j);
                    let hA=hash1(bSeed+fj*1.7+5.3);
                    let hB=hash1(bSeed+fj*2.9+11.1);
                    let hC=hash1(bSeed+fj*4.1+17.7);
                    let spLife=.10+.12*hA;
                    if bAge<spLife {
                        let lifeU=bAge/spLife;
                        // Drag-damped spray off the quartz wall, biased downstream with gas surge.
                        let drag=(1.-exp(-bAge*8.5))/8.5;
                        let vSp=dir*(ep.v*(.45+.95*hB))
                            -nWall*(.018+.040*hA)
                            +tWall*((hC-.5)*.065);
                        let spP=pWall+vSp*drag;
                        let st=dot(spP-eye,rd);
                        if st>0. && st<tScene {
                            let sFoot=max(pixel*max(st,.02),.00018);
                            // Tiny motion-stretched sparklet along its spray vector.
                            let spPrev=pWall+vSp*max(0.,(1.-exp(-max(0.,bAge-.018)*8.5))/8.5);
                            let spSeg=raySeg(eye,rd,spP,spPrev);
                            let spR=max(.00032,sFoot*.52);
                            let spCore=exp(-(spSeg.x*spSeg.x)/(spR*spR));
                            let spCool=mix(vec3f(1.,.92,.62),vec3f(1.,.34,.05),pow(max(0.,lifeU),.65));
                            let spFade=(1.-lifeU)*(1.-lifeU);
                            colour+=visBounce*impactTier*spCool*spCore*spFade*2.9;
                        }
                    }
                }
            }
        }

        if vis<=0. {continue;}

        let tHead=dot(headP-eye,rd);
        if tHead<=0. || tHead>=tScene {continue;}
        let foot=max(pixel*max(tHead,.02),.00018);

        // Quick bounding sphere cull around head + full curved tail reach before 12-seg evaluation.
        let maxReach=(ep.v+ep.vLat)*1.35*tailDur+headR*5.;
        let rayToHead=length((eye+rd*tHead)-headP);
        if rayToHead>maxReach+.006 {continue;}

        // Sample 12 historical trajectory segments along the ember's TRUE C1-rounded bouncing path.
        var pts:array<vec3f,13>;
        var ss:array<f32,13>;
        pts[0]=headP; ss[0]=s0;
        for(var j=1;j<=12;j++){
            let ej=emberState(ep,seed,clock-f32(j)*dt,a,dir,p1,p2,span);
            pts[j]=ej.xyz;
            ss[j]=ej.w;
        }

        // True instantaneous 3D velocity vector (short lookback prevents snapping across bends).
        let eVel=emberState(ep,seed,clock-.003,a,dir,p1,p2,span);
        let velRaw=pts[0]-eVel.xyz;
        let velLen=length(velRaw);
        let velDir=select(dir,velRaw/velLen,velLen>1.e-6 && eVel.w<=ss[0]);

        // Closest point across the 12 smooth C1-rounded history segments.
        var bestDist=1.e9;
        var bestU=0.;
        var bestT=-1.;
        var bestS=s0;
        for(var j=0;j<12;j++){
            if ss[j+1]>ss[j] {break;} // stop cleanly at wrap seam
            let seg=raySeg(eye,rd,pts[j],pts[j+1]);
            if seg.x<bestDist {
                bestDist=seg.x;
                bestU=(f32(j)+seg.y)/12.;
                bestT=seg.z;
                bestS=mix(ss[j],ss[j+1],seg.y);
            }
        }
        if bestDist>max(headR*5.5,.0065) && rayToHead>headR*4.5 {continue;}

        // Screen-space tangent frame aligned with TRUE instantaneous 3D travel direction `velDir`.
        let qHead=(eye+rd*tHead)-headP;
        let dHead=length(qHead);
        let rawUp=cross(rd,velDir);
        let upV=select(normalize(cross(rd,p1)),normalize(rawUp),dot(rawUp,rawUp)>1.e-6);
        let sideV=cross(upV,rd);
        let q2=vec2f(dot(qHead,sideV),dot(qHead,upV))/headR;
        let r2=length(q2);

        // 1) Head: sleek blazing needle-tip for sparks vs craggy dark-charred molten coal for hero/mid embers.
        var headCol=vec3f(0.);
        if isNeedle {
            // Elongated blazing golden needle aligned strictly with velocity.
            let nq=vec2f(q2.x*.46,q2.y*1.28);
            let nr=length(nq);
            let tip=exp(-nr*nr*2.2);
            let needlePin=exp(-dot(q2-vec2f(.22,0.),q2-vec2f(.22,0.))*4.8);
            headCol=(vec3f(1.,.86,.48)*tip*1.45+vec3f(1.,.96,.78)*needlePin*(1.15+.95*wallKiss))*heat;
        } else {
            let phi=atan2(q2.y,q2.x);
            let spin=clock*(select(2.2,1.5,isHero)+1.9*hash1(seed+41.))+seed*6.28;
            // Mineral/faceted angular coal silhouette (sharp asymmetry, less uniform popcorn).
            let lobe=.24*sin(2.*phi+spin)+.16*sin(3.*phi-1.2*spin+seed*4.1)
                +.09*sin(5.*phi+.6*spin+seed*9.3)+.05*cos(4.*phi-spin+seed*2.2);
            let rimR=1.+lobe;
            let edgePx=(rimR-r2)*headR/foot;
            let headCover=saturate(.5+edgePx);
            if headCover>0. {
                let u=min(1.,r2/max(rimR,.1));
                let nLocal=vec3f(q2/max(rimR,.1),sqrt(max(0.,1.-u*u)));
                let cs=cos(spin*.7); let sn=sin(spin*.7);
                let p3=vec3f(nLocal.x*cs-nLocal.z*sn,nLocal.y,nLocal.x*sn+nLocal.z*cs)*2.6
                    +vec3f(seed*3.7,seed*5.1,clock*.42);
                let warp=vec3f(n3(p3*.8),n3(p3*.8+vec3f(4.1,1.7,2.3)),n3(p3*.8+vec3f(1.3,6.2,5.1)))-.5;
                let f1=n3(p3+warp*1.35);
                let f2=n3(p3*2.2-warp*.9);
                let fuel=.64*f1+.36*f2;
                let ridge=1.-abs(2.*fuel-1.);
                // Sharper incandescent magma veins contrasting against truly dark charred soot faces.
                let vein=pow(saturate(ridge),select(6.2,7.6,isHero));
                let th=mix(.60,.36,saturate(.65*heat+.35*flash));
                let g=fuel-th;
                let frontRim=exp(-g*g/.0068);
                let behindLit=smoothstep(-.02,.045,g)*(.20+.80*exp(-max(0.,g)/.15));
                let noseBias=saturate(.32+.68*dot(qHead/max(dHead,1.e-6),velDir));
                let charBase=select(.045,.030,isHero)+.035*nLocal.z;
                let crackHeat=heat*(charBase + 1.18*frontRim*(.45+.55*noseBias) + .98*vein*(1.+1.2*flash) + .42*behindLit*noseBias);
                // Crisp molten white-gold ignition bead on leading nose face (flares on wall kiss).
                let hotPin=exp(-dot(q2-vec2f(.26,.0),q2-vec2f(.26,.0))*7.2)*heat*(.75+.95*flash+.85*wallKiss);
                let rimGlow=pow(u,4.0)*noseBias*heat*.46;
                let rawHead=fireCol(crackHeat*1.26)+vec3f(1.,.86,.48)*hotPin*1.05+vec3f(1.,.36,.05)*rimGlow;
                // Gentle internal highlight compression preserves dark-soot & magma-vein contrast.
                headCol=(rawHead/(vec3f(1.)+rawHead*.18))*headCover;
            }
        }

        // 2) Sleek blackbody-cooling curved comet tail strictly following the 12-seg C1 path.
        var tailCol=vec3f(0.);
        if bestT>0. && bestT<tScene {
            let tailVis=inSpan(bestS);
            if tailVis>0. {
                let u=clamp(bestU,0.,1.); // 0 at head, 1 at tail tip
                // Subtle lateral gas-wake flutter on the wispy wake only (pinned to 0 at head).
                let wakeDrift=u*u*.00085*sin(u*14.-clock*11.+seed*5.7);
                let wakeDist=max(0.,bestDist+wakeDrift);
                // Slimmer razor-sleek core (kills "thick neon toothpick" look).
                let coreScale=select(select(.36,.42,isHero),.26,isNeedle);
                let wakeScale=select(select(.82,.98,isHero),.48,isNeedle);
                let coreW=max(headR*(coreScale*(1.-.88*pow(u,.62))),foot*select(.50,.38,isNeedle));
                let wakeW=max(headR*(wakeScale*(1.-.54*pow(u,.78))),foot*.92);
                let core=exp(-(bestDist*bestDist)/(coreW*coreW));
                let wake=exp(-(wakeDist*wakeDist)/(wakeW*wakeW));
                let wispA=n2(vec2f(u*11.-clock*7.5+seed*4.3,bestDist*620.+seed*2.7));
                let wispB=n2(vec2f(u*22.-clock*13.+seed*8.1,bestDist*1150.-seed*3.3));
                let wisp=.42+.78*(.68*wispA+.32*wispB);
                // Smooth exponential tail taper so ends dissolve gracefully into ruby heat.
                let fadeCore=pow(max(0.,1.-u),select(1.95,1.55,isNeedle))*smoothstep(0.,.045,u);
                let fadeWake=pow(max(0.,1.-u),1.40)*smoothstep(0.,.06,u);
                // True blackbody cooling gradient: white-gold -> molten amber -> ruby-crimson ember wake.
                let coreCol=mix(
                    mix(vec3f(1.,.88,.48),vec3f(1.,.44,.07),smoothstep(0.,.32,u)),
                    vec3f(.72,.09,.010),
                    smoothstep(.26,.88,u)
                );
                let wakeCol=mix(vec3f(1.,.38,.05),vec3f(.52,.045,.006),pow(u,.55));
                let behindHead=select(1.-saturate(1.-r2*.92)*.90,1.-exp(-r2*r2*2.0)*.75,isNeedle);
                let tailGain=select(select(1.06,1.28,isHero),.96,isNeedle);
                let wakeGain=select(select(.44,.52,isHero),.28,isNeedle);
                tailCol=(coreCol*core*fadeCore*1.62 + wakeCol*wake*fadeWake*wakeGain*wisp)*heat*tailVis*behindHead*tailGain;
            }
        }

        // 3) Compact warm ember aura around the coal (tighter so deep quartz glass stays rich & dark).
        let auraR=headR*select(3.0,2.2,isNeedle);
        let auraWin=1.-smoothstep(auraR*.45,auraR*1.35,dHead);
        let auraGain=select(select(.09,.12,isHero),.06,isNeedle);
        let aura=exp(-dHead/(headR*1.25))*auraWin*heat*(auraGain+.13*wallKiss);

        // 4) Detached crisp trailing micro-sparks along the ember's TRUE past C1 bouncing path.
        var sparkCol=vec3f(0.);
        if !isNeedle {
            let spN=select(2,3,isHero);
            for(var j=0;j<3;j++){
                if j>=spN {break;}
                let fj=f32(j);
                let spFrac=.24+.68*fract(seed*.41+fj*.37+clock*(.82+.32*fj));
                let spE=emberState(ep,seed,clock-spFrac*tailDur,a,dir,p1,p2,span);
                if spE.w<=s0 {
                    let spAng=seed*5.3+fj*3.1+clock*(4.2-1.8*fj);
                    let spOff=(p1*cos(spAng)+p2*sin(spAng))*(headR*(.48+.46*fj)*(1.+.6*spFrac));
                    let spP=spE.xyz+spOff;
                    let st=dot(spP-eye,rd);
                    if st>0. && st<tScene {
                        let sFoot=max(pixel*max(st,.02),.00018);
                        let sd=length(eye+rd*st-spP);
                        let spR=max(.00034,sFoot*.48);
                        let sp=exp(-(sd*sd)/(spR*spR))*inSpan(spE.w);
                        let spCool=mix(vec3f(1.,.82,.40),vec3f(1.,.32,.04),spFrac);
                        sparkCol+=spCool*sp*heat*1.90*(1.-.65*spFrac);
                    }
                }
            }
        }

        colour+=vis*(headCol + tailCol + vec3f(1.,.34,.04)*aura + sparkCol);
    }
    return vec4f(colour,1.);
}
