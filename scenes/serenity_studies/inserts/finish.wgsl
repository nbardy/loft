// Inserts study fork of ../../orbital_burn/fitted-finish.wgsl: plateFinish() for
// the name plate in the sign shot; nothing else changes.
// One finish for a camera hit, a reflection or a raster fragment.
struct Finish { metal:Alloy, glaze:bool, strip:bool }
// The name plate (../../orbital_burn/registry.js), in its own thousandths:
// px along the word, py up, r from the disc's centre.
//   oxide disc (34): gloss enamel, fine crazing, chips to primer at the rim
//   lettering and inner ring (157): metallic gold paint, crinkled so a glint runs
//   bronze ring (154): polished brass
//   plinth and inset field (153): satin black with dust
//   frame, shade and fasteners (152): bare worn steel
fn plateFinish(a0:Alloy,rest:vec3f,restNormal:vec3f,color:vec3f,code:f32)->Alloy {
    var a=a0;
    let side=sign(rest.x);
    let px=-side*(rest.z-1.049)*1000.;
    let py=(rest.y-(.351*(rest.z-.19)/1.46-.07))*1000.;
    let r=length(vec2f(px,py));
    if code==34. {
        let craze=1.-smoothstep(.0,.035,abs(lsNoise(rest*2600.)-.5));
        let chip=step(.64,lsNoise(rest*650.+3.1))*smoothstep(42.,53.,r);
        a.base=mix(pow(color,vec3f(2.2))*1.15,vec3f(.30,.25,.23),chip);
        a.metal=0.;
        a.rough=mix(mix(.07,.3,craze),.62,chip);
        a.normal=restNormal;
    }else if code==157. {
        // Metallic gold paint, not bare leaf: a diffuse body so the word
        // reads under the skirt, a metallic sheen and a crinkled surface so
        // the lamp's glint breaks up and travels as the camera drifts.
        let n=vec3f(lsNoise(rest*700.),lsNoise(rest*700.+17.3),lsNoise(rest*700.+31.7))-.5;
        a.normal=normalize(restNormal+.3*(n-restNormal*dot(n,restNormal)));
        a.base=vec3f(.78,.60,.33);
        a.metal=.5;
        a.rough=.28;
        a.aniso=.15;
    }else if code==154. {
        a.base=vec3f(.80,.56,.27);
        a.metal=1.;
        a.rough=.17;
    }else if code==153. {
        // Satin black field with soft dust drifts.
        let dust=smoothstep(.55,.85,lsNoise(rest*70.));
        a.base=vec3f(.03,.034,.036)+vec3f(.05,.045,.04)*dust;
        a.metal=0.;
        a.rough=.48+.25*dust;
    }else if code==152. {
        a.base=vec3f(.56,.55,.52);
        a.metal=1.;
        a.rough=.22+.1*lsNoise(rest*400.);
        a.aniso=.3;
    }
    return a;
}
fn paintFitting(rest:vec3f,restNormal:vec3f,hinge:vec2f,chart:vec2f,paint:vec3f,
                code:f32,kind:f32,access:f32,foot:AlloyFootprint)->Finish {
    // The mesh palette belongs here. Other meshes can use the stock
    // without adopting the ship's paint IDs or transfer layout.
    var finish: i32 = MATTE;
    var color: vec3f = paint;
    if(code==59.){
        finish=ENAMEL;
        color*=vec3f(.69,.785,.936);
    }else if(code==56.) { finish=select(ENAMEL,BLUED,paint.r<1.18*paint.b); }
    else if(code==36. || code==93. || code==124.) { finish=BLACKENED; }
    else if(code==125. || code==24. || (code==22. && paint.r>paint.b)) { finish=LEATHER; }
    else if(code==126. || code==12. || code==22.) { finish=RUBBER; }
    else if(code==127.) { finish=NICKEL; }
    else if(code==119.) { finish=BRASS; }
    else if(code==115. && paint.r>1.25*paint.b) { finish=COPPER; }
    else if(code>=90. && code<=131.) { finish=MACHINED; }
    else if(code==34.) { finish=PRIMER; }
    else if(code==149. || code==150.) { finish=RUBBER; }
    else if(code==151. || code==156.) { finish=ENAMEL; }
    else if(code==152.) { finish=MACHINED; }
    else if(code==153.) { finish=BLACKENED; }
    else if(code==154.) { finish=COPPER; }
    else if(code==155.) { finish=GLAZE; }
    else if(code==160.) { finish=BLUED; }
    else if(code==161. || code==163.) { finish=ENAMEL; }
    else if(code==162.) { finish=PRIMER; }
    else if(code==146. || code==147. || code==148. || kind==1.) { finish=GLAZE; }
    // Preserve the manufactured finish across a hinge turn. Only its
    // shading frame follows the posed mesh into the lighting calculation.
    // Hinge meshes reuse the same local coordinates. Offset each blank
    // in material space so matching arms do not inherit identical dents.
    let stockPoint=rest+vec3f(hinge,.41*hinge.x-.62*hinge.y);
    let formed=code>=160. && code<=163.;
    let shell = code>=152. && code<=156. && code!=155.;
    var a = formedAlloyAt(stockPoint,restNormal,color,finish,chart,polished,access,formed || shell,foot);
    // The airframe is cool rolled steel, with a thinner film on the
    // renewed fairings. A tinted substrate survives along a worn bend.
    if(code==157.){
        // Thin raised cream lettering is enamel, not a light source.
        a.normal=restNormal;
        // A cap perpendicular to Z needs a different projection axis.
        let axis = select(vec3f(0.,0.,1.),vec3f(1.,0.,0.),abs(restNormal.z)>.99999);
        a.tangent=normalize(axis-restNormal*dot(axis,restNormal));
        a.rough=.38;
        a.occlusion=access;
    }
    let exterior = code==56. || code==59. || code==34. || code==36. || code==115. || code==131.;
    // A blued iron casting and a milled strap were both falling through
    // to bright stock. Keep the nickel piston and upset heads polished.
    if(code==115. && finish==MACHINED){
        let iron=(1.-smoothstep(.34,.57,color.g))*(1.-polished);
        a.base*=mix(vec3f(.85),vec3f(.31,.35,.37),iron);
        a.rough+=.078*iron;
    }
    if formed {
        // The lighter spares are painted. The darker oil-blued strips
        // retain coloured conductor reflectance between exposed burrs.
        let bare=code==160.;
        let replacement=code==161.;
        let patina=select(vec3f(.84,.79,.71),vec3f(.59,.646,.676),replacement);
        let scale=select(patina,vec3f(.64,.69,.715)*(.41+color.g),bare);
        a.base*=mix(scale,vec3f(1.),polished);
        let metal=select(select(.14,.38,replacement),.91,bare);
        a.metal=mix(a.metal,metal,.76*(1.-polished));
        a.rough=clamp(a.rough-select(.044,.070,bare)*(1.-polished),.138,.71);
    }
    if(shell || exterior){
        let dull = 1.-polished;
        if(code==156. || code==59.){
            a.base*=mix(vec3f(1.),select(vec3f(.65,.718,.756),vec3f(.281,.325,.359),code==156.),dull);
            // Lacquer over dark steel. Preserve the dull body between
            // worn beads instead of plating the entire panel in silver.
            a.metal=mix(a.metal,.68,.43*dull);
            a.rough=max(.17,a.rough-.028*dull);
        }else if(code==152.){
            a.base*=mix(vec3f(1.),vec3f(.45,.49,.51)*(.38+.91*color.g),dull);
            a.aniso=.45;
            a.rough+=.028*dull;
        }else if(code==154.){
            a.base*=vec3f(.66,.68,.61);
        }else if(code==153.){
            a.rough=max(.145,a.rough-.047);
        }
    }
    // At this scale the full gasket relief would corrugate a moulded
    // jaw. Keep the filtered pores, reduce the relief and preserve the
    // painted eye and belly pigments through the polished hull treatment.
    if(code==150.){
        a.normal=normalize(mix(restNormal,a.normal,.13));
        a.tangent=normalize(a.tangent-dot(a.tangent,a.normal)*a.normal);
        a.base=mix(pow(color,vec3f(2.2)),a.base,.19);
        a.rough=.32+.19*a.rough;
    }else if(code==151.){
        // Baked enamel on the desks stays blue on the broad faces.
        // Only the edges that have actually worn through carry nickel.
        a.base=mix(pow(color,vec3f(2.2)),a.base,.35);
        a.metal*=.64;
        a.rough=.19+.57*a.rough;
    }
    // The cheek and nozzle leaves carry their actual rolled profiles.
    // Preserve those slopes underneath the shallow hammer marks.
    if(code==123.){
        a.normal=normalize(mix(restNormal,a.normal,.32));
        a.tangent=normalize(a.tangent-dot(a.tangent,a.normal)*a.normal);
        a.base*=mix(vec3f(.428,.442,.434),vec3f(.94),polished);
        a.rough=mix(.245,.15,polished)+.42*(a.rough-.25);
        a.aniso=.22;
    }
    // Apply scoring to metal and painted stock. A rubber seat or the
    // glass facing the core should never inherit the blade scratches.
    let soft = finish==RUBBER || finish==LEATHER;
    // Only the local projected footprint determines the resolved slopes.
    var scored: f32 = select(1.,0.,finish==MATTE || finish==GLAZE || soft);
    if(finish==BLACKENED || finish==NICKEL) { scored*=.56; }
    var damage: f32 = select(0.,.36,exterior);
    if(shell) { damage=.43; }
    // Repeated handling wears the rim and catches. Keep the protected
    // middle quiet enough to reveal the bend in the reflected light.
    let rub=smoothstep(.41,.97,max(abs(chart.x),abs(chart.y)));
    if(formed) {
        damage=select(.36,.57,code==161. || code==162.)*(.68+.32*rub);
        scored*=.36+.30*rub;
    }
    if(code==56.) { damage=.66; }
    if(code==59.) { damage=.83; }
    if(code==156.) { damage=.49+.29*rub; }
    a=miniatureFinish(a,rest,restNormal,color,chart,code,foot);
    // Invoke the triplanar sampler before any fragment exits. The coating
    // is independent of the higher frequency knife marks and their mips.
    a=wearCoatAt(a,stockPoint,restNormal,chart,damage*(1.-.83*polished),foot);
    let cladding=formed || code==56. || code==59. || code==156. || code==152. || code==34.;
    let work=select(select(0.,select(.72,.91,code==59.),cladding),.39+.23*rub,formed);
    a=scourAlloyAt(a,stockPoint,restNormal,chart,color,work*(1.-.88*polished),foot);
    a=scoreAlloyAt(a,stockPoint,restNormal,color,chart,scored,polished,foot);
    if formed && (code==160. || code==161.) {
        // These sheared blanks came off the same length of stock. The
        // rolling direction stays on the blank when a vane articulates.
        let bare=code==160.;
        let axis=vec3f(0.,0.,1.);
        let phase=stockPoint+color.yzx*.063;
        let gain=select(.22,.46,bare)*(.76+.24*rub)*(1.-.79*polished);
        a=brushAlloyAt(a,phase,restNormal,axis,.257,8.2,gain,foot);
    }
    // Exhaust bakes the oxide on the aft half of each compressor sleeve.
    // The mating lips stay bright where the fit rubs through the deposit.
    let aft=1.-smoothstep(-.375,-.105,rest.z);
    if abs(rest.x)>.86 && (cladding || code==123. || code==115.) {
        let land=1.-smoothstep(.69,.95,max(abs(chart.x),abs(chart.y)));
        let temper=aft*land*(1.-polished);
        a.base*=mix(vec3f(1.),vec3f(.79,.65,.52),temper);
        a.rough+=.039*temper;
    }
    // Inserts study, sign shot only (Lens[11].x bit 1): the name plate's
    // parts get physically distinct finishes instead of one paint.
    if (u32(Lens[11].x)&1u)!=0u && abs(rest.z-1.049)<.16 && abs(abs(rest.x)-.35)<.09 && rest.y>.03 && rest.y<.26 {
        a=plateFinish(a,rest,restNormal,color,code);
    }
    a.normal=direction(a.normal,hinge,rest.z);
    if dot(hinge,hinge)>=.5 {
        // The hinge shear maps tangent vectors by its Jacobian. Only the
        // normal above uses the inverse transpose of that same shear.
        let axis = a.tangent+vec3f(a.tangent.z*bend(rest.z).y,0.,0.);
        a.tangent=raTangent(a.normal,swivel(axis,hinge));
    }
    return Finish(a,finish==GLAZE,shell || exterior || formed);
}
