// WebGL 2 fragment material. All stock layers store signed RG slopes,
// signed B pigment residual and perceptual A roughness at each mip.
uniform highp sampler2DArray sheets;

const int MATTE=0, ENAMEL=1, BLUED=2, MACHINED=3, COPPER=4, BRASS=5, PRIMER=6, GLAZE=7;
const int BLACKENED=8, NICKEL=9, LEATHER=10, RUBBER=11;
struct Alloy {
    vec3 base;
    vec3 normal;
    vec3 tangent;
    float metal;
    float rough;
    float aniso;
    float occlusion;
};

// The tool runs along U. Carry signed gradients in object space across
// bends, then project onto the actual tangent plane once after blending.
vec3 raStock(vec3 raP, vec3 raW, float raLayer, out vec2 raFinish) {
    vec4 raX = texture(sheets,vec3(raP.zy,raLayer));
    vec4 raY = texture(sheets,vec3(raP.zx,raLayer));
    vec4 raZ = texture(sheets,vec3(raP.xy,raLayer));
    raFinish = raX.ba*raW.x + raY.ba*raW.y + raZ.ba*raW.z - vec2(128./255.,0.);
    vec3 raSlope = raW.x*vec3(0.,raX.g,raX.r) + raW.y*vec3(raY.g,0.,raY.r)
                 + raW.z*vec3(raZ.r,raZ.g,0.);
    return (255.*raSlope - 128.*(1.-raW))/480.;
}

// p and gn share a frame. base is linear, rough is perceptual, and the
// longitudinal/transverse GGX widths are rough^2 divided/multiplied by
// (1 + aniso). occlusion includes baked access. Call before divergent flow.
// pigment is sRGB. Map each manufactured blank to [-1,1] in each
// dimension, using zero for a continuous or uncharted direction.
Alloy rolledAlloy(vec3 p, vec3 gn, vec3 pigment, int finish, vec2 uv, float polished, float access) {
    bool raPanel = finish==ENAMEL || finish==BLUED;
    bool raCopper = finish==COPPER || finish==BRASS;
    bool raTool = finish==MACHINED || raCopper || finish==BLACKENED || finish==NICKEL;
    bool raSoft = finish==LEATHER || finish==RUBBER;
    bool raPrimer = finish==PRIMER;
    bool raGlaze = finish==GLAZE;
    float raPolish = (raPanel || raTool) && !raCopper ? polished : 0.;

    // Signed normal change per unit length distinguishes a rubbed outside
    // radius from a sheltered fillet without using the eye or light vector.
    vec3 raDx = dFdx(p), raDy = dFdy(p), raNx = dFdx(gn), raNy = dFdy(gn);
    float raX2 = max(1.e-12,dot(raDx,raDx)), raY2 = max(1.e-12,dot(raDy,raDy));
    // Contract against the inverse surface metric. A screen-axis maximum
    // would make the chip coverage change when the camera rolls.
    float raXY = dot(raDx,raDy);
    float raArea2 = max(raX2*raY2-raXY*raXY,1.e-6*raX2*raY2);
    float raCurve = (raY2*dot(raNx,raDx)+raX2*dot(raNy,raDy)
                   - raXY*(dot(raNx,raDy)+dot(raNy,raDx)))/raArea2;
    float raRim = smoothstep(6.,44.,raCurve);
    // Dual chart basis, in object units. Taking the screen-space
    // gradient length instead would make bevels widen at grazing angles.
    vec3 raU = (raY2*raDx-raXY*raDy)/raArea2;
    vec3 raV = (raX2*raDy-raXY*raDx)/raArea2;
    vec2 raDu=dFdx(uv), raDv=dFdy(uv);
    vec3 raI = raU*raDu.x+raV*raDv.x, raJ = raU*raDu.y+raV*raDv.y;
    vec2 raSpan = 1./max(vec2(1.e-3),vec2(length(raI),length(raJ)));
    raI *= raSpan.x*sign(uv.x);
    raJ *= raSpan.y*sign(uv.y);
    vec2 raDistance = max(vec2(0.),1.-abs(uv))*raSpan;
    float raSmall = min(raSpan.x,raSpan.y);
    float raRadius = clamp(.12*raSmall,.001,.007);
    float raPixel = clamp(sqrt(sqrt(raArea2)),.00015,.012);
    vec2 raRound = (1.-smoothstep(vec2(0.),vec2(raRadius+.45*raPixel),raDistance))
                 *min(1.,1.6*raRadius/raPixel);
    float raEdge = min(raDistance.x,raDistance.y);
    float raMargin = 1.-smoothstep(.002,.026,raEdge);
    vec3 raRoll = raI*raRound.x+raJ*raRound.y;
    float raSeam = (1.-smoothstep(0.,.002+raPixel,raEdge))*smoothstep(.009,.035,raSmall);

    // A line of recessed fasteners on the long sides of broad blanks.
    // Keep the pitch fixed on the blank as the camera moves.
    vec2 raAlong = raSpan*uv;
    vec2 raJointAt = vec2(mod(raAlong.x+.038,.076)-.038,raDistance.y-.014);
    vec3 raSocketDir = -raI*sign(uv.x)*raJointAt.x+raJ*raJointAt.y;
    if(raSpan.x<raSpan.y){
        raJointAt = vec2(mod(raAlong.y+.038,.076)-.038,raDistance.x-.014);
        raSocketDir = -raJ*sign(uv.y)*raJointAt.x+raI*raJointAt.y;
    }
    float raSocket = length(raJointAt);
    float raRow = raPanel && raSmall>.049 && max(raSpan.x,raSpan.y)<2.
        ? smoothstep(.017,.036,max(raDistance.x,raDistance.y)) : 0.;
    float raScrew = raRow*(1.-smoothstep(.003,.006+raPixel*.45,raSocket));
    float raHole = raScrew*smoothstep(.001,.004,raSocket);
    raRoll -= raSocketDir*(135.*raHole);

    vec3 raW = gn*gn;
    raW = raW*raW*raW;
    raW /= max(1.e-8,raW.x+raW.y+raW.z);

    // Large patches of oil follow the rolling direction. Sample the turned
    // sheet above its nick scale so individual cuts cannot seed dark dots.
    vec3 raBath = .49*p + vec3(.37,.72,.19);
    float raMip = max(3.5,log2(125.*sqrt(max(raX2,raY2))));
    float raFilm = dot(raW,vec3(textureLod(sheets,vec3(raBath.zy,1.),raMip).b,
                               textureLod(sheets,vec3(raBath.zx,1.),raMip).b,
                               textureLod(sheets,vec3(raBath.xy,1.),raMip).b)) - 128./255.;
    float raOil = (1.-smoothstep(-.022,.004,raFilm))*(1.-raRim);
    vec2 raPlate, raGrain;
    // Stock tint is constant on each plate. It shifts neighbouring blanks
    // along the roll without putting an artificial grid over the assembly.
    vec3 raPhase = pigment.g*vec3(1.37,.69,2.31);
    float raScale = raSoft ? (finish==LEATHER ? 18. : 38.) : raTool ? 2.67 : 1.23;
    vec3 raStamp = raStock(p*raScale+raPhase,raW,raSoft ? 2. : raTool ? 1. : 0.,raPlate);
    vec3 raBrush = raStock(6.13*p-raPhase.yzx,raW,1.,raGrain);
    float raCut = smoothstep(.073,.24,-raPlate.x);
    float raJoint = raPanel ? raCut : 0.;
    // The enamel donor has a raised, low-roughness margin on its scored
    // joints. Expose the steel there and at abraded bends, never in the bed.
    float raLip = smoothstep(.036,.103,raPlate.x)*(1.-smoothstep(.26,.346,raPlate.y));
    float raWear = clamp(raLip + (.24+.76*raRim)*smoothstep(.024,.14,-raPlate.x)
                       + raRim*smoothstep(-.028,.025,raGrain.x),0.,1.)*(1.-raJoint);
    float raScuff = raMargin*smoothstep(-.037,.044,raGrain.x-.42*raPlate.x)*(.25+.75*raOil);
    float raChip = raPanel || raPrimer ? clamp(raWear+.85*raScuff+raScrew,0.,1.) : 0.;
    float raRelief = raPanel || raTool ? 1. : raPrimer ? .55 : 0.;

    vec3 raBase = mix(pigment/12.92,pow((pigment+.055)/1.055,vec3(2.4)),
                      step(vec3(.04045),pigment));
    float raMetal = 0.;
    float raRough = raGlaze ? .105 : .49;
    vec3 raIron = vec3(.526,.553,.577);
    if (raPanel) {
        // Warm enamel over cold steel. The greyer sheet is blued stock,
        // so an exposed edge changes its finish more than its hue.
        bool raEnamel = finish==ENAMEL;
        vec3 raSteel = vec3(.312,.352,.391)*clamp(1.79*pigment.g,.53,1.12);
        raBase = raEnamel ? raBase : raSteel;
        raBase = mix(raBase,vec3(.585,.606,.626),raPolish);
        raMetal = mix(raEnamel ? .34 : .81,.98,raPolish);
        raRough = raPlate.y + (raEnamel ? .015 : -.019);
    } else if (raTool) {
        vec3 raBright = mix(raIron,vec3(.735,.763,.781),smoothstep(.44,.68,pigment.g));
        vec3 raWarm = finish==BRASS ? vec3(.873,.567,.239) : vec3(.814,.391,.221);
        raBase = raCopper ? raWarm : raBright;
        raMetal = .976;
        raRough = raPlate.y + (raCopper ? .067 : .012);
        if(finish==BLACKENED){
            // Conversion coating survives in the valleys. A high edge
            // polishes through to the substrate before the flat does.
            float rub = clamp(.27*raWear+.2*raScuff+.36*raPolish,0.,1.);
            vec3 dark = vec3(.045,.055,.064)+.31*pigment*pigment;
            raBase = mix(dark,raIron,rub);
            raMetal = mix(.79,.98,rub);
            raRough += .127-.125*rub;
            raRelief = .52;
        }else if(finish==NICKEL){
            raBase = vec3(.668,.626,.535);
            raRough -= .031;
            raRelief = .36;
        }
    } else if (raSoft) {
        float raHide = finish==LEATHER ? 1. : 0.;
        // Smooth raised leather at the welt and keep its crease matte.
        float rub = raHide*max(raRim,raMargin)*smoothstep(-.06,.015,raPlate.x);
        raBase *= clamp(1.+4.1*raPlate.x+raGrain.x+.18*rub,.36,1.4);
        raRough = raPlate.y+.072*(1.-raHide)-.115*rub;
        raRelief = mix(.42,.94,raHide)-.26*rub;
    } else if (raPrimer) {
        raBase = mix(raBase,vec3(.135,.036,.018),.48);
    }
    raBase = mix(raBase,raIron,raChip);
    raMetal = mix(raMetal,.97,raChip);
    if(!raSoft)raBase *= 1.+raRelief*clamp(3.3*raPlate.x+1.3*raGrain.x-.19*raOil-.29*raMargin,-.68,.21);
    raBase *= 1.-.56*raHole;
    raRough = mix(raRough,.207,raChip);
    if(!raSoft)raRough += raRelief*(.78*(raGrain.y-.24)-.065*raOil-.031*raRim)+.115*raJoint;
    raRough = clamp(raRough*(1.-.4*raPolish),.105,.68);

    vec3 raSlope = raRelief*(1.-.42*raPolish)*(1.46*raStamp+.65*raBrush)-.68*raRoll;
    vec3 raN = normalize(gn-(raSlope-gn*dot(gn,raSlope)));
    // The sheet mips account for lost stock slopes. Integrate the
    // analytic bevel separately or a subpixel roll will flash like a mirror.
    vec2 raGrad = sqrt(raDu*raDu+raDv*raDv)*raSpan;
    vec2 raBevel = min(vec2(1.),raGrad/raRadius)*min(vec2(1.),4.*raRound);
    float raVar = min(.044,.0833*(dot(raNx,raNx)+dot(raNy,raNy))
                           +.029*dot(raBevel,raBevel)+.018*raScrew);
    raRough = sqrt(sqrt(raRough*raRough*raRough*raRough + raVar));
    vec3 raAxis = abs(raN.z)<.95 ? vec3(0,0,1) : vec3(1,0,0);
    vec3 raT = normalize(raAxis-raN*dot(raN,raAxis));
    float raAniso = raTool ? .69 : raPanel ? .42 : 0.;
    raAniso *= (1.-smoothstep(.77,.94,abs(raN.z)))*(1.-.58*raPolish);
    return Alloy(raBase,raN,raT,raMetal,raRough,raAniso,access*(1.-.54*raJoint)*(1.-.54*raSeam)*(1.-.62*raHole));
}
