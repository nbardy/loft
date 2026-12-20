// Opening v4 (Pass 2) fork of ../camera/bore-light.wgsl.
// Tuned for Baseline v3's snappy owner-snap fireflies (5/20/47/155 ms):
//   1. Strongly localized near-field + inverse-square obsidian irradiance so
//      every brief owner-snap flash carves a vivid warm amber-copper contact
//      pool right across nearby ribs, while quiet walls drop cleanly back to
//      velvety dark obsidian (preserving 60%+ quiet dark chiaroscuro).
//   2. Dual-lobe anodized-obsidian Fresnel glossy reflections (crisp rib-crest
//      glint + broader curved satin streak) driven by active sparks & strikes.
//   3. Restrained warm breathing central-shaft cathedral depth confined to the
//      recessed turbine vanes and whispered outer-rib grazing edges so chamber
//      architecture reads dramatically between pulses without uniform washout.
{{VIEW}}
@group(1) @binding(3) var<storage,read_write> Chamber:array<u32>;

// Dispatch 16 x 8 workgroups. The first 2048 x 512 words contain the
// manufactured finish. Only the trailing 128 x 64 light grid changes.
@compute @workgroup_size(8,8)
fn illuminate(@builtin(global_invocation_id) id:vec3u) {
    camera();
    if !flying || instant>=gates().w {return;}

    // Polar angles refer to the seat's fixed design eye even when the
    // lens has left the bore. Only the glossy response follows the lens.
    let a=f32(id.x)*6.28318530718/128.;
    let theta=f32(id.y)*8.*.00336;
    let radial=vec2f(cos(a),sin(a));
    var p=vec3f(.835*tan(theta)*radial,-1.355);
    var n=vec3f(0.,0.,-1.);
    if theta>atan(.434/.835) {
        p=vec3f(.434*radial,-2.19+.434/tan(theta));
        n=vec3f(-radial,0.);
    }
    let view=normalize(eye-p);
    let nv=saturate(dot(n,view));
    let reflection=2.*nv*n-view;
    // Anodized dark obsidian-carbon metallic grazing Fresnel.
    let fresnel=.10+.90*pow(1.-nv,4.);

    var sumDiff=0.;
    var sumNear=0.;
    var sumSpec=0.;
    let count=Vessel[0].draw.y;
    for(var j=0u;j<count;j++){
        let coal=Sprites[j].posGlow;
        let esc=Sprites[j].velocityEscape.w;
        let intensity=coal.w*(1.-esc);
        if intensity>0. {
            let delta=coal.xyz-p;
            let d2=dot(delta,delta);
            let l=delta*inverseSqrt(max(1.e-9,d2));
            let ndl=dot(n,l);
            // Machined rib chamfers catch a modest slice of grazing light
            // alongside true cosine diffuse.
            let bevel=max(0.,ndl+.20)/1.20;
            let facing=mix(max(0.,ndl),bevel,.26);
            sumDiff+=intensity*facing/(d2+.0018);
            // Localized near-field pool: 1/(d^2 + r0^2)^2 falls off rapidly
            // across the bore so each spark lights its own rib neighborhood
            // vividly while opposite walls stay velvety dark obsidian.
            let nearDen=d2+.0135;
            sumNear+=intensity*facing/(nearDen*nearDen);

            // Dual-lobe anodized-obsidian glossy streak: tight specular crest
            // + broader curved satin reflection sweeping across the ribs.
            let rMiss=max(0.,1.-dot(reflection,l));
            let lobeTight=1.+26.*rMiss;
            let lobeBroad=1.+6.2*rMiss;
            let specKernel=1./(lobeTight*lobeTight)+.34/(lobeBroad*lobeBroad);
            let specInc=intensity*bevel/(d2+.0032);
            sumSpec+=specInc*specKernel;
        }
        // Active glass/wall strike adds a crisp localized molten contact pool.
        let s=Sprites[j].strike;
        if s.w>=0. && s.w<.48 {
            let sFade=1.-s.w/.48;
            let sInt=.58*sFade*sFade;
            let sd=s.xyz-p;
            let sd2=dot(sd,sd);
            let sl=sd*inverseSqrt(max(1.e-9,sd2));
            let sndl=max(0.,dot(n,sl)+.20)/1.20;
            let sNear=sd2+.011;
            sumDiff+=sInt*sndl/(sd2+.0015);
            sumNear+=sInt*sndl/(sNear*sNear)*.85;
            let sMiss=max(0.,1.-dot(reflection,sl));
            let sLobe=1.+8.5*sMiss;
            sumSpec+=(sInt*sndl/(sd2+.0025))*(.62/(sLobe*sLobe));
        }
    }

    // Strongly localized flash pools (~3.5-4x compensated effective irradiance
    // right under active sparks) + sweeping anodized-obsidian Fresnel streaks.
    var power=vec2f(
        sumDiff*.00038+sumNear*.000105,
        sumSpec*.0225*fresnel
    );

    // Subtle warm breathing central-shaft cathedral depth: deeply restrained
    // (~12-15x lower power than uniform wash) so the dark turbine heart and
    // inner swept vanes breathe softly in dramatic chiaroscuro while the outer
    // obsidian walls stay velvety dark until an owner-snap flash illuminates them.
    let breath=.84+.16*sin(instant*2.15+.35*sin(instant*.85));
    let activity=saturate(Vessel[0].drive.y*1.2+Vessel[0].stats.w*.03);
    let wake=mix(.76,1.16,activity)*breath;
    let rSeat=tan(min(1.32,theta));
    let coreMask=smoothstep(.028,.072,rSeat);
    let innerVault=coreMask*exp(-rSeat*5.2);
    let ribGraze=coreMask*exp(-max(0.,theta-.38)*1.85)*(.22+.78*fresnel);
    power.x+=.00145*wake*innerVault+.00022*wake*ribGraze;
    power.y+=.00210*wake*innerVault*(.45+.55*fresnel)+.00058*wake*ribGraze;

    Chamber[1048576u+id.y*128u+id.x]=pack2x16unorm(sqrt(power/(1.+power)));
}
