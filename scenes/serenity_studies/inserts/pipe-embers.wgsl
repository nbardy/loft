// Inserts study: half-comet / half-smoldering-ember fireflies streaming along
// the exterior copper feed line inside its clear quartz sight glasses toward
// the engine (from Lens[25] to Lens[26]).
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
// Exact closest distance squared and segment parameter u in [0,1] between
// ray (ro + t*rd, t>=0) and 3D segment (p0 -> p1). Returns vec3f(dist, u, tRay).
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
        // Natural uneven stream spacing and subtle helical drift inside the quartz bore.
        let v=speed*(.72+.68*hash1(seed+3.));
        let s=fract(hash1(seed)+clock*v/span+.018*sin(clock*1.7+seed*1.9));
        let vis=inSpan(s);
        if vis<=0. {continue;}
        let ang=6.2832*hash1(seed+5.)+clock*(1.1+1.6*hash1(seed+9.));
        let rad=radius*.56*sqrt(hash1(seed+7.));
        let headP=a+dir*s*span+(p1*cos(ang)+p2*sin(ang))*rad;

        // Classify each particle: hero smolder-comet vs deeper veined char ember vs needle spark.
        let kind=hash1(seed+11.);
        let flash=pow(max(0.,sin(clock*(2.8+2.2*hash1(seed+17.))+seed*2.7)),22.)*step(.4,kind);
        let sputter=.78+.22*sin(clock*(12.+9.*hash1(seed+23.))+seed*7.1);
        let heat=(.62+.46*hash1(seed+13.)+1.05*flash)*sputter;

        // Craggy coal radius and sleek tapered comet tail length in hull units.
        let headR=mix(.0011,.0025,pow(hash1(seed+29.),.85))*select(1.,.65,kind<.22);
        let tailLen=(.013+.017*hash1(seed+19.)+.007*flash)*select(1.,.55,kind<.35);
        let tailEnd=headP-dir*tailLen;

        // Exact 3D ray-to-tail-segment check (smooth generous cull, zero rectangular box edges).
        let seg=raySeg(eye,rd,headP,tailEnd);
        let tHead=dot(headP-eye,rd);
        let foot=max(pixel*max(tHead,.02),.00018);

        // Soft warm reflection on the inner glass wall (smooth radial decay, never clipped).
        if z<1. && surfWindow>0. {
            let qs=surface-headP;
            let d2s=dot(qs,qs);
            if d2s<.0009 {
                let win=1.-smoothstep(.0003,.0009,d2s);
                colour+=vis*surfWindow*heat*win*vec3f(1.,.34,.05)*.0000011/(d2s+.000045);
            }
        }

        if tHead<=0. || tHead>=tScene {continue;}
        if seg.x>max(headR*5.5,.0065) {continue;}

        // 1) Half-ember craggy tumbling coal head: irregular silhouette + dark char crust
        //    laced with razor-sharp molten burn-front veins (inspired by smolder-comet).
        let qHead=(eye+rd*tHead)-headP;
        let dHead=length(qHead);
        let upV=normalize(cross(rd,dir));
        let sideV=cross(rd,upV);
        let q2=vec2f(dot(qHead,sideV),dot(qHead,upV))/headR;
        let r2=length(q2);
        let phi=atan2(q2.y,q2.x);
        // 2-to-4 craggy irregular lobes rotating slowly as the coal tumbles.
        let spin=clock*(1.4+1.8*hash1(seed+41.))+seed*6.28;
        let lobe=.22*sin(2.*phi+spin)+.14*sin(3.*phi-1.3*spin+seed*4.1)+.08*sin(5.*phi+seed*9.3);
        let rimR=1.+lobe;
        let edgePx=(rimR-r2)*headR/foot;
        let headCover=saturate(.5+edgePx);

        var headCol=vec3f(0.);
        if headCover>0. {
            let u=min(1.,r2/max(rimR,.1));
            let nLocal=vec3f(q2/max(rimR,.1),sqrt(max(0.,1.-u*u)));
            // Tumble 3D surface coordinates so lava veins crawl & turn naturally.
            let cs=cos(spin*.7); let sn=sin(spin*.7);
            let p3=vec3f(nLocal.x*cs-nLocal.z*sn,nLocal.y,nLocal.x*sn+nLocal.z*cs)*2.4
                +vec3f(seed*3.7,seed*5.1,clock*.45);
            let warp=vec3f(n3(p3*.8),n3(p3*.8+vec3f(4.1,1.7,2.3)),n3(p3*.8+vec3f(1.3,6.2,5.1)))-.5;
            let f1=n3(p3+warp*1.3);
            let f2=n3(p3*2.1-warp*.9);
            let fuel=.65*f1+.35*f2;
            // Sharp ridged molten cracks + burn-front rim separating dark crust from glowing core.
            let ridge=1.-abs(2.*fuel-1.);
            let vein=pow(saturate(ridge),5.5);
            let th=mix(.58,.32,saturate(.7*heat+.4*flash));
            let g=fuel-th;
            let frontRim=exp(-g*g/.0085);
            let behindLit=smoothstep(-.02,.04,g)*(.28+.72*exp(-max(0.,g)/.18));
            // Leading nose edge catches hotter combustion air as it streams toward the engine.
            let noseBias=saturate(.45+.55*dot(qHead/max(dHead,1.e-6),dir));
            let charBase=.07+.05*nLocal.z;
            let crackHeat=heat*(charBase + 1.15*frontRim + .85*vein*(1.+1.1*flash) + .45*behindLit*noseBias);
            // Hot white-gold ignition bead on the bright half-comet heads.
            let hotPin=step(.48,kind)*exp(-dot(q2-vec2f(.22,.05),q2-vec2f(.22,.05))*5.5)*heat*(.85+1.1*flash);
            headCol=(fireCol(crackHeat*1.25)+vec3f(1.,.90,.56)*hotPin*1.15)*headCover;
        }

        // 2) Crisp sleek tapered comet tail emerging cleanly behind the craggy head.
        var tailCol=vec3f(0.);
        if seg.z>0. && seg.z<tScene {
            let u=seg.y; // 0 at head, 1 at tail tip
            let sTail=s-u*tailLen/span;
            let tailVis=inSpan(sTail);
            if tailVis>0. {
                // Razor-slender tapered core + wispy mottled ember wake.
                let coreW=max(headR*(.56*(1.-.82*pow(u,.7))),foot*.65);
                let wakeW=max(headR*(.95*(1.-.55*pow(u,.8))),foot*1.1);
                let core=exp(-(seg.x*seg.x)/(coreW*coreW));
                let wake=exp(-(seg.x*seg.x)/(wakeW*wakeW));
                let wisp=.55+.65*n2(vec2f(u*9.-clock*6.+seed*4.3,seg.x*550.+seed*2.7));
                let fade=pow(1.-u,1.55)*smoothstep(0.,.06,u);
                let coreCol=mix(vec3f(1.,.82,.38),vec3f(1.,.36,.06),pow(u,.65));
                let wakeCol=mix(vec3f(1.,.46,.10),vec3f(.62,.08,.01),pow(u,.55));
                // Hide tail directly underneath the opaque-looking craggy coal head.
                let behindHead=1.-headCover*.92;
                let tailGain=select(1.05,.55,kind<.35);
                tailCol=(coreCol*core*1.45 + wakeCol*wake*.34*wisp)*fade*heat*tailVis*behindHead*tailGain;
            }
        }

        // 3) Subtle compact ember glow right around the coal (zero hard box cutoff).
        let auraR=headR*3.4;
        let auraWin=1.-smoothstep(auraR*.5,auraR*1.4,dHead);
        let aura=exp(-dHead/(headR*1.35))*auraWin*heat*.11;

        // 4) Detached crisp trailing micro-sparks flickering in the comet wake.
        var sparkCol=vec3f(0.);
        if kind>.32 {
            for(var j=0;j<2;j++){
                let fj=f32(j);
                let spBack=tailLen*(.32+.58*fract(seed*.41+fj*.47+clock*(.75+.3*fj)));
                let spAng=seed*5.3+fj*3.1+clock*(4.2-2.1*fj);
                let spOff=(p1*cos(spAng)+p2*sin(spAng))*(headR*(.65+.55*fj));
                let spP=headP-dir*spBack+spOff;
                let st=dot(spP-eye,rd);
                if st>0. && st<tScene {
                    let sd=length(eye+rd*st-spP);
                    let spR=max(.00042,foot*.55);
                    let sp=exp(-(sd*sd)/(spR*spR))*inSpan(s-spBack/span);
                    sparkCol+=vec3f(1.,.80,.38)*sp*heat*1.9;
                }
            }
        }

        colour+=vis*(headCol + tailCol + vec3f(1.,.36,.05)*aura + sparkCol);
    }
    return vec4f(colour,1.);
}
