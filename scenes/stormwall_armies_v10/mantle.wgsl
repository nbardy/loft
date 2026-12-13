// The shoulder edge sweeps upward toward the elbow. Its lining retreats
// inward above the lip to anchor the sheet against the moving girdle.
fn mantle(p:vec3f,strain:vec2f,core:f32)->f32 {
    let load=.64*strain.x+.36*strain.y;
    let drop=phase().z;
    let root=smoothstep(1.04,1.73,p.y);
    let q=roll(p-vec3f(-.686,1.316,.455),-.14);
    let returnArch=.127*groove(q.x-.188,.298);
    let hemY=.988+returnArch-.123*drop+.038*sin(6.*q.x+.4)+.018*cos(17.*q.x)-.038*load;
    let lower=1.-smoothstep(.96,1.55,p.y);
    let out=.096*(drop-.5)*lower;
    let shoulder=egg(q-vec3f(0,0,out),vec3f(.439,.762,.348+.055*load));
    let lining=.606+out-.76*q.x*q.x-.64*(p.y-hemY)-p.z;
    var shield=rolledApron(shoulder,hemY-p.y,lining,.104);
    if abs(shield)<.025 && p.z>.53 {
        shield-=bosses(p,smoothstep(.53,.75,p.z)*groove(q.x-.12,.425)*groove(p.y-1.12,.45));
    }
    var d=join(core,shield,.023+.193*root);

    // Broad brisket and a second shorter, oblique return under the jaw.
    let neck=roll(p-vec3f(-1.097,1.137,.263),-.075);
    let bib=egg(neck,vec3f(.199,.692,.383+.034*load));
    let curl=.706-.096*drop+.21*p.z*p.z+.024*sin(10.*p.z+.8*load);
    let breast=rolledApron(bib,curl-p.y,neck.x-.086-.7*(p.y-curl),.146);
    let front=roll(p-vec3f(-1.274,1.127,.163),-.12);
    let returnLip=hangingHem(egg(front,vec3f(.145,.535,.427)),curl+.077+.21*front.z-p.y,.103);
    d=join(d,join(breast,returnLip,.032),.029+.212*root);

    // Keep the lateral shield below the dorsal crest. The lower bank
    // turns inward over a narrower thigh, with a rising rear corner.
    let h=roll(p-vec3f(1.16,1.308,.432),-.23);
    let sweep=1.014-.132*drop+.046*sin(h.x*6.1+.37)
        +.19*h.x*h.x+.073*smoothstep(.18,.49,h.x)-.042*load;
    let seat=egg(h-vec3f(0,0,1.32*out),vec3f(.467,.687,.342+.037*load));
    let back=.615+out-.69*h.x*h.x-.78*(p.y-sweep)-p.z;
    var apron=rolledApron(seat,sweep-p.y,back,.092);
    if abs(apron)<.025 && p.z>.52 {
        apron-=bosses(p,smoothstep(.52,.71,p.z)*groove(h.x-.025,.46)*groove(p.y-1.2,.42));
    }
    d=join(d,apron,.021+.145*root);
    // Follow the underlying surface across the rib/hip junction. Each
    // positive bank has a long root and a short downhill return.
    let seam=hipSeam(p);
    let pressure=saturate(.46+.72*load);
    let facing=smoothstep(.35,.6,p.z);
    let main=groove(seam,select(.124,.094,seam>0.))*groove(p.y-1.31,.58);
    let branch=groove(seam+.123+.115*(p.y-1.29),.069)*groove(p.y-1.38,.38);
    return d-facing*((.036+.050*pressure)*main+(.009+.042*pressure)*branch);
}

fn hipSeam(p:vec3f)->f32 {
    let y=p.y-1.29;
    return p.x-.944-.135*y-.22*y*y+.018*sin(8.*y);
}
