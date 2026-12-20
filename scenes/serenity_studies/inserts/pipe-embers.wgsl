// Inserts study: bouncing half-comet / half-smoldering-ember fireflies
// ricocheting through the exterior copper feed line's clear quartz sight glass
// toward the engine (from Lens[25] to Lens[26]).
// Each ember follows a closed-form circular billiard trajectory inside the
// quartz bore; its comet tail traces 6 true historical segments along that
// exact bouncing path (so tails bend around wall bounces and NEVER fly sideways).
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
// Incandescence ramp matching the engine's smolder-comet palette (red -> amber -> white-gold).
fn fireCol(x:f32)->vec3f {
    let k=max(0.,x);
    return vec3f(1.18*k,.56*k*k,.16*k*k*k);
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
// Exact closed-form circular-billiard bouncing position inside the cylindrical
// quartz bore at time `t`. Returns vec4f(pos.xyz, s).
// Every wall contact is a crisp elastic reflection on r = rWall with lively
// diagonal chords and subtle organic mid-chord firefly jink.
fn emberState(
    seed:f32, t:f32, a:vec3f, dir:vec3f, p1:vec3f, p2:vec3f,
    span:f32, radius:f32, speed:f32
)->vec4f {
    let v=speed*(.84+.72*hash1(seed+3.));
    // Strictly forward axial surge (ds/dt > 0 everywhere) with gentle pulsing gusts.
    let s=fract(hash1(seed)+(t*v+.0032*sin(t*2.7+seed*1.9))/span);
    // Inner bounce wall sits cleanly inside the R*0.82 inner quartz surface.
    let rWall=radius*mix(.56,.69,hash1(seed+31.));
    // Chord half-angle: mix of shallow grazing skimmers and bold cross-tube ricochets.
    let alpha=mix(.62,1.34,hash1(seed+5.));
    let sgn=select(-1.,1.,hash1(seed+7.)>.5);
    let phi0=6.2831853*hash1(seed+9.);
    let chordLen=max(2.*rWall*sin(alpha),.0025);
    // Lateral bounce speed comparable to axial surge so embers dart & ricochet visibly.
    let vLat=v*mix(.62,1.35,hash1(seed+15.));
    let bPhase=t*vLat/chordLen+hash1(seed+21.)*17.;
    let bIdx=floor(bPhase);
    let f=fract(bPhase);
    let th0=phi0+sgn*bIdx*(2.*alpha);
    let th1=th0+sgn*(2.*alpha);
    let q0=vec2f(cos(th0),sin(th0))*rWall;
    let q1=vec2f(cos(th1),sin(th1))*rWall;
    let chordV=q1-q0;
    let chordL=max(length(chordV),1.e-6);
    let chordPerp=vec2f(-chordV.y,chordV.x)/chordL;
    // Slight organic firefly bow mid-chord, vanishing at f=0,1 so wall bounces stay crisp.
    let bow=sin(3.14159265*f)*rWall*.14*sin(bIdx*2.9+seed*4.3);
    let q=mix(q0,q1,f)+chordPerp*bow;
    let pos=a+dir*(s*span)+p1*q.x+p2*q.y;
    return vec4f(pos,s);
}
// Returns [0..1] flash strength right as an ember kisses the inner quartz wall.
fn bounceFlash(seed:f32, t:f32, radius:f32, speed:f32)->f32 {
    let v=speed*(.84+.72*hash1(seed+3.));
    let rWall=radius*mix(.56,.69,hash1(seed+31.));
    let alpha=mix(.62,1.34,hash1(seed+5.));
    let chordLen=max(2.*rWall*sin(alpha),.0025);
    let vLat=v*mix(.62,1.35,hash1(seed+15.));
    let f=fract(t*vLat/chordLen+hash1(seed+21.)*17.);
    let edgeDist=min(f,1.-f);
    return exp(-edgeDist*30.);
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
    let pixel=2.*extent.y/dims.y;
    var colour=vec3f(0.);

    for(var k=0u;k<count;k++){
        let seed=f32(k);
        let e0=emberState(seed,clock,a,dir,p1,p2,span,radius,speed);
        let headP=e0.xyz;
        let s0=e0.w;
        let vis=inSpan(s0);
        if vis<=0. {continue;}

        // Classify each particle: hero smolder-comet vs deeper veined char ember vs needle spark.
        let kind=hash1(seed+11.);
        let flash=pow(max(0.,sin(clock*(2.8+2.2*hash1(seed+17.))+seed*2.7)),22.)*step(.4,kind);
        let wallKiss=bounceFlash(seed,clock,radius,speed);
        let sputter=.78+.22*sin(clock*(12.+9.*hash1(seed+23.))+seed*7.1);
        let heat=(.62+.46*hash1(seed+13.)+1.05*flash+.48*wallKiss)*sputter;

        // Craggy coal radius and historical tail duration (seconds along actual bouncing path).
        let headR=mix(.0011,.0024,pow(hash1(seed+29.),.85))*select(1.,.65,kind<.22);
        let tailDur=mix(.17,.31,hash1(seed+19.))*select(1.,.58,kind<.35)*(1.+.22*flash);
        let dt=tailDur/6.;

        // Soft warm reflection on the inner glass wall (brightens sharply on wall bounce kiss).
        if z<1. && surfWindow>0. {
            let qs=surface-headP;
            let d2s=dot(qs,qs);
            if d2s<.0010 {
                let win=1.-smoothstep(.0003,.0010,d2s);
                let kissBoost=1.+1.6*wallKiss;
                colour+=vis*surfWindow*heat*kissBoost*win*vec3f(1.,.36,.06)*.00000115/(d2s+.000042);
            }
        }

        let tHead=dot(headP-eye,rd);
        if tHead<=0. || tHead>=tScene {continue;}
        let foot=max(pixel*max(tHead,.02),.00018);

        // Quick bounding sphere cull around head + full curved tail reach before 6-seg evaluation.
        let maxReach=speed*2.3*tailDur+headR*5.;
        let rayToHead=length((eye+rd*tHead)-headP);
        if rayToHead>maxReach+.006 {continue;}

        // Sample 6 historical trajectory segments along the ember's TRUE bouncing path.
        var pts:array<vec3f,7>;
        var ss:array<f32,7>;
        pts[0]=headP; ss[0]=s0;
        for(var j=1;j<=6;j++){
            let ej=emberState(seed,clock-f32(j)*dt,a,dir,p1,p2,span,radius,speed);
            pts[j]=ej.xyz;
            ss[j]=ej.w;
        }

        // True instantaneous 3D velocity vector (matches diagonal bounces, zero sideways drift).
        let velRaw=pts[0]-pts[1];
        let velLen=length(velRaw);
        let velDir=select(dir,velRaw/velLen,velLen>1.e-6 && ss[1]<=ss[0]);

        // Closest point across the 6 curved/bouncing history segments.
        var bestDist=1.e9;
        var bestU=0.;
        var bestT=-1.;
        var bestS=s0;
        for(var j=0;j<6;j++){
            if ss[j+1]>ss[j] {break;} // stop cleanly at wrap seam
            let seg=raySeg(eye,rd,pts[j],pts[j+1]);
            if seg.x<bestDist {
                bestDist=seg.x;
                bestU=(f32(j)+seg.y)/6.;
                bestT=seg.z;
                bestS=mix(ss[j],ss[j+1],seg.y);
            }
        }
        if bestDist>max(headR*5.5,.0065) && rayToHead>headR*4.5 {continue;}

        // 1) Half-ember craggy tumbling coal head aligned with TRUE velocity vector `velDir`.
        let qHead=(eye+rd*tHead)-headP;
        let dHead=length(qHead);
        let rawUp=cross(rd,velDir);
        let upV=select(normalize(cross(rd,p1)),normalize(rawUp),dot(rawUp,rawUp)>1.e-6);
        let sideV=cross(upV,rd);
        let q2=vec2f(dot(qHead,sideV),dot(qHead,upV))/headR;
        let r2=length(q2);
        let phi=atan2(q2.y,q2.x);
        // 2-to-4 craggy irregular lobes rotating as the coal tumbles through bounces.
        let spin=clock*(1.8+2.2*hash1(seed+41.))+seed*6.28;
        let lobe=.22*sin(2.*phi+spin)+.14*sin(3.*phi-1.3*spin+seed*4.1)+.08*sin(5.*phi+seed*9.3);
        let rimR=1.+lobe;
        let edgePx=(rimR-r2)*headR/foot;
        let headCover=saturate(.5+edgePx);

        var headCol=vec3f(0.);
        if headCover>0. {
            let u=min(1.,r2/max(rimR,.1));
            let nLocal=vec3f(q2/max(rimR,.1),sqrt(max(0.,1.-u*u)));
            let cs=cos(spin*.7); let sn=sin(spin*.7);
            let p3=vec3f(nLocal.x*cs-nLocal.z*sn,nLocal.y,nLocal.x*sn+nLocal.z*cs)*2.4
                +vec3f(seed*3.7,seed*5.1,clock*.45);
            let warp=vec3f(n3(p3*.8),n3(p3*.8+vec3f(4.1,1.7,2.3)),n3(p3*.8+vec3f(1.3,6.2,5.1)))-.5;
            let f1=n3(p3+warp*1.3);
            let f2=n3(p3*2.1-warp*.9);
            let fuel=.65*f1+.35*f2;
            let ridge=1.-abs(2.*fuel-1.);
            let vein=pow(saturate(ridge),5.5);
            let th=mix(.58,.32,saturate(.7*heat+.4*flash));
            let g=fuel-th;
            let frontRim=exp(-g*g/.0085);
            let behindLit=smoothstep(-.02,.04,g)*(.28+.72*exp(-max(0.,g)/.18));
            // Leading nose edge aligned to TRUE 3D travel direction `velDir`.
            let noseBias=saturate(.45+.55*dot(qHead/max(dHead,1.e-6),velDir));
            let charBase=.07+.05*nLocal.z;
            let crackHeat=heat*(charBase + 1.15*frontRim + .85*vein*(1.+1.1*flash) + .45*behindLit*noseBias);
            // Hot white-gold ignition bead on the leading face (and bright flash on wall bounce).
            let hotPin=step(.44,kind)*exp(-dot(q2-vec2f(.20,.0),q2-vec2f(.20,.0))*5.5)*heat*(.85+1.1*flash+.9*wallKiss);
            headCol=(fireCol(crackHeat*1.25)+vec3f(1.,.92,.60)*hotPin*1.2)*headCover;
        }

        // 2) Curved sleek tapered comet tail strictly following the 6-segment bouncing path.
        var tailCol=vec3f(0.);
        if bestT>0. && bestT<tScene {
            let tailVis=inSpan(bestS);
            if tailVis>0. {
                let u=bestU; // 0 at head, 1 at tail tip
                let coreW=max(headR*(.54*(1.-.84*pow(u,.7))),foot*.65);
                let wakeW=max(headR*(.92*(1.-.58*pow(u,.8))),foot*1.05);
                let core=exp(-(bestDist*bestDist)/(coreW*coreW));
                let wake=exp(-(bestDist*bestDist)/(wakeW*wakeW));
                let wisp=.55+.65*n2(vec2f(u*9.-clock*6.+seed*4.3,bestDist*550.+seed*2.7));
                let fade=pow(1.-u,1.50)*smoothstep(0.,.05,u);
                let coreCol=mix(vec3f(1.,.84,.40),vec3f(1.,.36,.06),pow(u,.65));
                let wakeCol=mix(vec3f(1.,.46,.10),vec3f(.62,.08,.01),pow(u,.55));
                let behindHead=1.-headCover*.92;
                let tailGain=select(1.10,.58,kind<.35);
                tailCol=(coreCol*core*1.50 + wakeCol*wake*.34*wisp)*fade*heat*tailVis*behindHead*tailGain;
            }
        }

        // 3) Compact warm ember glow right around the coal (pops softly on glass wall bounce).
        let auraR=headR*3.4;
        let auraWin=1.-smoothstep(auraR*.5,auraR*1.4,dHead);
        let aura=exp(-dHead/(headR*1.35))*auraWin*heat*(.11+.14*wallKiss);

        // 4) Detached crisp trailing micro-sparks along the ember's TRUE past bouncing path.
        var sparkCol=vec3f(0.);
        if kind>.30 {
            for(var j=0;j<2;j++){
                let fj=f32(j);
                let spFrac=.28+.62*fract(seed*.41+fj*.47+clock*(.85+.35*fj));
                let spE=emberState(seed,clock-spFrac*tailDur,a,dir,p1,p2,span,radius,speed);
                if spE.w<=s0 {
                    let spAng=seed*5.3+fj*3.1+clock*(4.5-2.2*fj);
                    let spOff=(p1*cos(spAng)+p2*sin(spAng))*(headR*(.55+.50*fj));
                    let spP=spE.xyz+spOff;
                    let st=dot(spP-eye,rd);
                    if st>0. && st<tScene {
                        let sd=length(eye+rd*st-spP);
                        let spR=max(.00042,foot*.55);
                        let sp=exp(-(sd*sd)/(spR*spR))*inSpan(spE.w);
                        sparkCol+=vec3f(1.,.82,.40)*sp*heat*1.95;
                    }
                }
            }
        }

        colour+=vis*(headCol + tailCol + vec3f(1.,.36,.05)*aura + sparkCol);
    }
    return vec4f(colour,1.);
}
