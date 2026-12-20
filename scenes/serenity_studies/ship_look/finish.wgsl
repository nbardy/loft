// Ship look study fork of ../../orbital_burn/fitted-finish.wgsl.
// Reads Lens[15].xyz = (clutter_scale, brush_scale, rough_bias) for the
// simple-new-light finish isolation; baseline=(1, 1, 0) is identical to stock.
struct Finish { metal:Alloy, glaze:bool, strip:bool }
fn paintFitting(rest:vec3f,restNormal:vec3f,hinge:vec2f,chart:vec2f,paint:vec3f,
                code:f32,kind:f32,access:f32,foot:AlloyFootprint)->Finish {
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
    let stockPoint=rest+vec3f(hinge,.41*hinge.x-.62*hinge.y);
    let formed=code>=160. && code<=163.;
    let shell = code>=152. && code<=156. && code!=155.;
    var a = formedAlloyAt(stockPoint,restNormal,color,finish,chart,polished,access,formed || shell,foot);
    if(code==157.){
        a.normal=restNormal;
        let axis = select(vec3f(0.,0.,1.),vec3f(1.,0.,0.),abs(restNormal.z)>.99999);
        a.tangent=normalize(axis-restNormal*dot(axis,restNormal));
        a.rough=.38;
        a.occlusion=access;
    }
    let exterior = code==56. || code==59. || code==34. || code==36. || code==115. || code==131.;
    if(code==115. && finish==MACHINED){
        let iron=(1.-smoothstep(.34,.57,color.g))*(1.-polished);
        a.base*=mix(vec3f(.85),vec3f(.31,.35,.37),iron);
        a.rough+=.078*iron;
    }
    if formed {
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
    if(code==150.){
        a.normal=normalize(mix(restNormal,a.normal,.13));
        a.tangent=normalize(a.tangent-dot(a.tangent,a.normal)*a.normal);
        a.base=mix(pow(color,vec3f(2.2)),a.base,.19);
        a.rough=.32+.19*a.rough;
    }else if(code==151.){
        a.base=mix(pow(color,vec3f(2.2)),a.base,.35);
        a.metal*=.64;
        a.rough=.19+.57*a.rough;
    }
    if(code==123.){
        a.normal=normalize(mix(restNormal,a.normal,.32));
        a.tangent=normalize(a.tangent-dot(a.tangent,a.normal)*a.normal);
        a.base*=mix(vec3f(.428,.442,.434),vec3f(.94),polished);
        a.rough=mix(.245,.15,polished)+.42*(a.rough-.25);
        a.aniso=.22;
    }
    let soft = finish==RUBBER || finish==LEATHER;
    let clutterScale = Lens[15].x;
    let brushScale = Lens[15].y;
    let roughBias = Lens[15].z;
    var scored: f32 = select(1.,0.,finish==MATTE || finish==GLAZE || soft);
    if(finish==BLACKENED || finish==NICKEL) { scored*=.56; }
    var damage: f32 = select(0.,.36,exterior);
    if(shell) { damage=.43; }
    let rub=smoothstep(.41,.97,max(abs(chart.x),abs(chart.y)));
    if(formed) {
        damage=select(.36,.57,code==161. || code==162.)*(.68+.32*rub);
        scored*=.36+.30*rub;
    }
    if(code==56.) { damage=.66; }
    if(code==59.) { damage=.83; }
    if(code==156.) { damage=.49+.29*rub; }
    a=miniatureFinish(a,rest,restNormal,color,chart,code,foot);
    a=wearCoatAt(a,stockPoint,restNormal,chart,damage*clutterScale*(1.-.83*polished),foot);
    let cladding=formed || code==56. || code==59. || code==156. || code==152. || code==34.;
    let work=select(select(0.,select(.72,.91,code==59.),cladding),.39+.23*rub,formed);
    a=scourAlloyAt(a,stockPoint,restNormal,chart,color,work*clutterScale*(1.-.88*polished),foot);
    a=scoreAlloyAt(a,stockPoint,restNormal,color,chart,scored*clutterScale,polished,foot);
    if formed && (code==160. || code==161.) {
        let bare=code==160.;
        let axis=vec3f(0.,0.,1.);
        let phase=stockPoint+color.yzx*.063;
        let gain=select(.22,.46,bare)*(.76+.24*rub)*(1.-.79*polished)*brushScale;
        a=brushAlloyAt(a,phase,restNormal,axis,.257,8.2,gain,foot);
    }
    if (formed || cladding) && roughBias!=0. {
        a.rough=clamp(a.rough+roughBias*(1.-polished),.12,.78);
    }
    let aft=1.-smoothstep(-.375,-.105,rest.z);
    if abs(rest.x)>.86 && (cladding || code==123. || code==115.) {
        let land=1.-smoothstep(.69,.95,max(abs(chart.x),abs(chart.y)));
        let temper=aft*land*(1.-polished);
        a.base*=mix(vec3f(1.),vec3f(.79,.65,.52),temper);
        a.rough+=.039*temper;
    }
    a.normal=direction(a.normal,hinge,rest.z);
    if dot(hinge,hinge)>=.5 {
        let axis = a.tangent+vec3f(a.tangent.z*bend(rest.z).y,0.,0.);
        a.tangent=raTangent(a.normal,swivel(axis,hinge));
    }
    return Finish(a,finish==GLAZE,shell || exterior || formed);
}
